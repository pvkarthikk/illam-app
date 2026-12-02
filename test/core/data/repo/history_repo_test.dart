import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/history_repo.dart';
import 'package:nm_flat/core/data/repo/lists_repo.dart';
import 'package:nm_flat/core/data/repo/tasks_repo.dart';
import 'package:nm_flat/core/domain/history_retention.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';

class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;

  void set(DateTime dt) => _now = dt;

  @override
  DateTime now() => _now;

  @override
  int get nowMs => _now.millisecondsSinceEpoch;
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<({
    NestDatabase db,
    DevicePrefs prefs,
    _MutableClock clock,
    ChangeWriter changes,
    TasksRepo tasks,
    ListsRepo lists,
    HistoryRepo history,
  })> setup() async {
    final db = NestDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final prefs = await DevicePrefs.inMemory();
    await prefs.setCurrentHomeId('home-1');
    await prefs.setMemberId('mem-1');
    final clock = _MutableClock(DateTime(2026, 12, 2, 10, 0));
    final changes = ChangeWriter(
      db,
      CollectionRegistry.build(db),
      HlcClock(clock, prefs),
      prefs,
    );
    return (
      db: db,
      prefs: prefs,
      clock: clock,
      changes: changes,
      tasks: TasksRepo(db, changes, prefs, clock),
      lists: ListsRepo(db, changes, prefs, clock),
      history: HistoryRepo(db, changes, prefs, clock),
    );
  }

  test('DevicePrefs historyRetentionDays defaults to 30 and clamps writes', () async {
    final prefs = await DevicePrefs.inMemory();
    expect(prefs.historyRetentionDays, kDefaultHistoryRetentionDays);
    await prefs.setHistoryRetentionDays(14);
    expect(prefs.historyRetentionDays, 14);
    await prefs.setHistoryRetentionDays(0);
    expect(prefs.historyRetentionDays, kMinHistoryRetentionDays);
    await prefs.setHistoryRetentionDays(999);
    expect(prefs.historyRetentionDays, kMaxHistoryRetentionDays);
  });

  test('markRoutineDone records multiple completion logs and undo reverts', () async {
    final env = await setup();
    await env.tasks.createRoutine(
      name: 'Mop living room',
      room: 'Living room',
      everyDays: 3,
      assigneeType: 'member',
      assignee: 'mem-1',
      today: '2026-11-20',
    );
    final routine = (await env.db.select(env.db.routines).get()).single;

    env.clock.set(DateTime(2026, 11, 28, 9, 30));
    await env.tasks.markRoutineDone(routine.id, '2026-11-28');

    env.clock.set(DateTime(2026, 12, 2, 11, 15));
    final second = await env.tasks.markRoutineDone(routine.id, '2026-12-02');

    var logs = await (env.db.select(
      env.db.completionLogs,
    )..where((l) => l.deleted.equals(false))).get();
    expect(logs.length, 2);
    expect(logs.map((l) => l.doneDate).toSet(), {'2026-11-28', '2026-12-02'});
    expect(logs.every((l) => l.kind == 'routine' && l.title == 'Mop living room'), isTrue);

    // Undo reverts the second routine completion and removes its log entry.
    await second.undo!.run();
    logs = await (env.db.select(
      env.db.completionLogs,
    )..where((l) => l.deleted.equals(false))).get();
    expect(logs.length, 1);
    expect(logs.single.doneDate, '2026-11-28');
  });

  test('clearChannel records repeated shopping buys in completion_logs and undo reverts', () async {
    final env = await setup();

    // Buy Milk on Nov 29
    env.clock.set(DateTime(2026, 11, 29, 8, 15));
    await env.lists.addItem(
      homeId: 'home-1',
      list: 'grocery',
      text: 'Milk 1 L',
      pickedChannel: 'zepto',
    );
    var milk = (await env.db.select(env.db.items).get()).single;
    await env.lists.tickGroup([milk.id], true);
    await env.lists.clearChannel('grocery', 'zepto');

    // Buy Milk again on Dec 2
    env.clock.set(DateTime(2026, 12, 2, 18, 45));
    await env.lists.addItem(
      homeId: 'home-1',
      list: 'grocery',
      text: 'Milk 2 L',
      pickedChannel: 'zepto',
    );
    milk = (await (env.db.select(
      env.db.items,
    )..where((i) => i.deleted.equals(false))).get()).single;
    await env.lists.tickGroup([milk.id], true);
    final (clearRes, count) = await env.lists.clearChannel('grocery', 'zepto');
    expect(count, 1);

    var logs = await (env.db.select(
      env.db.completionLogs,
    )..where((l) => l.deleted.equals(false))).get();
    expect(logs.length, 2);
    expect(logs.map((l) => '${l.doneDate}:${l.detail}').toSet(), {
      '2026-11-29:1 L',
      '2026-12-02:2 L',
    });
    expect(logs.every((l) => l.kind == 'shopping' && l.bucket == 'zepto'), isTrue);

    // Undo restores the Dec 2 item and removes its completion log.
    await clearRes.undo!.run();
    logs = await (env.db.select(
      env.db.completionLogs,
    )..where((l) => l.deleted.equals(false))).get();
    expect(logs.length, 1);
    expect(logs.single.doneDate, '2026-11-29');
  });

  test('pruneOlderThan deletes expired logs and done todos while preserving open todos, routines, and item_history', () async {
    final env = await setup();

    // Seed old routine completion (20 days ago) & recent routine completion (2 days ago).
    await env.tasks.createRoutine(
      name: 'Clean fridge',
      room: 'Kitchen',
      everyDays: 14,
      assigneeType: 'member',
      assignee: 'mem-1',
      today: '2026-11-01',
    );
    final routine = (await env.db.select(env.db.routines).get()).single;
    env.clock.set(DateTime(2026, 11, 10, 9, 0));
    await env.tasks.markRoutineDone(routine.id, '2026-11-10');
    env.clock.set(DateTime(2026, 11, 30, 9, 0));
    await env.tasks.markRoutineDone(routine.id, '2026-11-30');

    // Seed old done todo, recent done todo, and open todo.
    await env.tasks.createTodo(
      title: 'Old errand',
      due: '2026-11-05',
      assigneeType: 'member',
      assignee: 'mem-1',
    );
    await env.tasks.createTodo(
      title: 'Recent errand',
      due: '2026-11-30',
      assigneeType: 'member',
      assignee: 'mem-1',
    );
    await env.tasks.createTodo(
      title: 'Still open',
      due: '2026-12-05',
      assigneeType: 'member',
      assignee: 'mem-1',
    );
    final allTodos = await env.db.select(env.db.todos).get();
    final oldTodo = allTodos.firstWhere((t) => t.title == 'Old errand');
    final recentTodo = allTodos.firstWhere((t) => t.title == 'Recent errand');

    env.clock.set(DateTime(2026, 11, 10, 12, 0));
    await env.tasks.setTodoDone(oldTodo.id, true);
    env.clock.set(DateTime(2026, 12, 1, 12, 0));
    await env.tasks.setTodoDone(recentTodo.id, true);

    // Seed old bought & cleared shopping item (also writes item_history).
    env.clock.set(DateTime(2026, 11, 10, 15, 0));
    await env.lists.addItem(
      homeId: 'home-1',
      list: 'grocery',
      text: 'Curd 500 g',
      pickedChannel: 'zepto',
    );
    final curd = (await env.db.select(env.db.items).get()).single;
    await env.lists.tickGroup([curd.id], true);
    await env.lists.clearChannel('grocery', 'zepto');

    // Prune with 7-day retention on Dec 2 -> cutoff is Nov 26 00:00.
    env.clock.set(DateTime(2026, 12, 2, 10, 0));
    final cutoff = historyCutoffMs(env.clock.now(), 7);
    final pruned = await env.history.pruneOlderThan('home-1', cutoff);
    expect(pruned, 3); // old routine log + old shopping log + old done todo

    final remainingLogs = await (env.db.select(
      env.db.completionLogs,
    )..where((l) => l.deleted.equals(false))).get();
    expect(remainingLogs.length, 1);
    expect(remainingLogs.single.doneDate, '2026-11-30');

    final remainingTodos = await (env.db.select(
      env.db.todos,
    )..where((t) => t.deleted.equals(false))).get();
    expect(remainingTodos.map((t) => t.title).toSet(), {
      'Recent errand',
      'Still open',
    });

    // Routine definition and item_history remain intact!
    final routines = await (env.db.select(
      env.db.routines,
    )..where((r) => r.deleted.equals(false))).get();
    expect(routines.length, 1);

    final itemHist = await (env.db.select(
      env.db.itemHistory,
    )..where((h) => h.deleted.equals(false))).get();
    expect(itemHist.length, 1);
    expect(itemHist.single.name, 'Curd');
  });
}
