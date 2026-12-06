import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/tasks_repo.dart';
import 'package:nm_flat/core/domain/reminder_rules.dart';
import 'package:nm_flat/core/notify/background_tasks.dart';
import 'package:nm_flat/core/notify/notifications.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class _FakeScheduler implements ReminderScheduler {
  final scheduled = <PlannedReminder>[];
  final shown = <PlannedReminder>[];
  final cancelledKeys = <String>[];
  final cancelledIds = <int>[];
  var legacyWorkCancelled = 0;
  var active = <ActiveNotification>[];

  @override
  Future<void> schedule(PlannedReminder r, AppLocalizations l10n) async {
    scheduled.add(r);
  }

  @override
  Future<void> showNow(PlannedReminder r, AppLocalizations l10n) async {
    shown.add(r);
  }

  @override
  Future<void> cancelKey(String key) async {
    cancelledKeys.add(key);
  }

  @override
  Future<void> cancelLegacyWork() async {
    legacyWorkCancelled++;
  }

  @override
  Future<List<ActiveNotification>> activeNotifications() async => active;

  @override
  Future<void> cancelId(int id) async {
    cancelledIds.add(id);
  }
}

class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;

  void setNow(DateTime dt) => _now = dt;

  @override
  DateTime now() => _now;

  @override
  int get nowMs => _now.millisecondsSinceEpoch;
}

Future<({
  NestDatabase db,
  DevicePrefs prefs,
  ChangeWriter changes,
  TasksRepo tasksRepo,
  _MutableClock clock,
  ProviderContainer container,
})> _seedEnv(DateTime initialNow) async {
  final db = NestDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final prefs = await DevicePrefs.inMemory();
  await prefs.setCurrentHomeId('NM-NOTIF1');
  await prefs.setMemberId('mem-1');
  final clock = _MutableClock(initialNow);
  final changes = ChangeWriter(
    db,
    CollectionRegistry.build(db),
    HlcClock(clock, prefs),
    prefs,
  );
  await changes.write('Seed home & todo', (c) {
    c.create('homes', {'name': 'Illam'}, id: 'NM-NOTIF1');
    c.create('members', {
      'full_name': 'Karthik',
      'first_name': 'Karthik',
      'role': 'admin',
      'status': 'active',
      'color': '#23503A',
    }, id: 'mem-1');
    c.create('todos', {
      'title': 'Pay water can',
      'due': '2026-12-06',
      'assignee_type': 'member',
      'assignee': 'mem-1',
      'done': false,
    }, id: 'todo-1');
  }, homeId: 'NM-NOTIF1');

  final tasksRepo = TasksRepo(db, changes, prefs, clock);
  final container = ProviderContainer(
    overrides: [
      dbProvider.overrideWithValue(db),
      prefsProvider.overrideWithValue(prefs),
      changesProvider.overrideWithValue(changes),
      tasksRepoProvider.overrideWithValue(tasksRepo),
      clockProvider.overrideWithValue(clock),
      myMemberIdProvider.overrideWithValue('mem-1'),
    ],
  );
  addTearDown(container.dispose);
  return (
    db: db,
    prefs: prefs,
    changes: changes,
    tasksRepo: tasksRepo,
    clock: clock,
    container: container,
  );
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('en');
  });

  test(
    'planAndEnqueue schedules today + tomorrow alarms and cancels when completed',
    () async {
      // 10:00 AM on 2026-12-06 -> 6 AM already passed (>30 min), so today's
      // 4 PM & 9 PM plus tomorrow's 6 AM, 4 PM & 9 PM should be armed in AlarmManager.
      final env = await _seedEnv(DateTime(2026, 12, 6, 10, 0));
      final scheduler = _FakeScheduler();

      await planAndEnqueue(env.container.read, scheduler: scheduler);

      expect(scheduler.legacyWorkCancelled, 1);
      expect(scheduler.shown, isEmpty);
      expect(
        scheduler.scheduled.map((r) => r.key).toList(),
        [
          'tasks_afternoon:2026-12-06',
          'tasks_night:2026-12-06',
          'digest:2026-12-07',
          'tasks_afternoon:2026-12-07',
          'tasks_night:2026-12-07',
        ],
      );
      expect(
        env.prefs.scheduledNotifKeys,
        [
          'tasks_afternoon:2026-12-06',
          'tasks_night:2026-12-06',
          'digest:2026-12-07',
          'tasks_afternoon:2026-12-07',
          'tasks_night:2026-12-07',
        ],
      );

      // Complete the only task -> all 5 scheduled task alarms must be cancelled.
      await env.tasksRepo.setTodoDone('todo-1', true);
      final scheduler2 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: scheduler2);

      expect(scheduler2.scheduled, isEmpty);
      expect(
        scheduler2.cancelledKeys,
        containsAll([
          'tasks_afternoon:2026-12-06',
          'tasks_night:2026-12-06',
          'digest:2026-12-07',
          'tasks_afternoon:2026-12-07',
          'tasks_night:2026-12-07',
        ]),
      );
      expect(env.prefs.scheduledNotifKeys, isEmpty);
    },
  );

  test(
    'snoozing task to tomorrow cancels today 4 PM/9 PM and keeps tomorrow 6 AM',
    () async {
      final env = await _seedEnv(DateTime(2026, 12, 6, 10, 0));
      final scheduler1 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: scheduler1);

      await env.tasksRepo.snoozeTodoNextDay('todo-1', '2026-12-07');
      final scheduler2 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: scheduler2);

      expect(
        scheduler2.scheduled.map((r) => r.key).toList(),
        [
          'digest:2026-12-07',
          'tasks_afternoon:2026-12-07',
          'tasks_night:2026-12-07',
        ],
      );
      expect(
        scheduler2.cancelledKeys,
        containsAll([
          'tasks_afternoon:2026-12-06',
          'tasks_night:2026-12-06',
        ]),
      );
    },
  );

  test(
    'catch-up delivery fires once when missed within 30 min, and never duplicates an already-armed alarm',
    () async {
      // Scenario A: app opened at 06:10 with nothing previously armed -> catch-up fires once.
      final env = await _seedEnv(DateTime(2026, 12, 6, 6, 10));
      final s1 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: s1);
      expect(s1.shown.map((r) => r.key).toList(), ['digest:2026-12-06']);
      expect(env.prefs.wasNotifShown('digest:2026-12-06'), isTrue);

      // Re-running at 06:15 does not duplicate.
      env.clock.setNow(DateTime(2026, 12, 6, 6, 15));
      final s2 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: s2);
      expect(s2.shown, isEmpty);

      // Scenario B: 16:00 WAS already armed at 06:10; at 16:05 AlarmManager already
      // fired it, so planAndEnqueue must NOT fire a duplicate catch-up nor cancel it.
      env.clock.setNow(DateTime(2026, 12, 6, 16, 5));
      final s3 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: s3);
      expect(s3.shown, isEmpty);
      expect(
        s3.cancelledKeys,
        isNot(contains('tasks_afternoon:2026-12-06')),
      );
      expect(env.prefs.wasNotifShown('tasks_afternoon:2026-12-06'), isTrue);
    },
  );

  test(
    'turning off notifDigest cancels all scheduled task alarms immediately',
    () async {
      final env = await _seedEnv(DateTime(2026, 12, 6, 10, 0));
      final s1 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: s1);
      expect(s1.scheduled, isNotEmpty);

      await env.prefs.setNotif('notifDigest', false);
      final s2 = _FakeScheduler();
      await planAndEnqueue(env.container.read, scheduler: s2);
      expect(s2.scheduled, isEmpty);
      expect(s2.cancelledKeys.length, 5);
    },
  );
}
