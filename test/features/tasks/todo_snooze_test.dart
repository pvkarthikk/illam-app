import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/tasks_repo.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/features/tasks/todos_view.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<({
  NestDatabase db,
  DevicePrefs prefs,
  ChangeWriter changes,
  TasksRepo tasksRepo,
  FixedClock clock,
})> _seedTasksEnv() async {
  final db = NestDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final prefs = await DevicePrefs.inMemory();
  await prefs.setCurrentHomeId('NM-SNZ1');
  await prefs.setMemberId('mem-1');
  // Friday 2026-11-20 (ISO week Monday = 2026-11-16)
  final clock = FixedClock(DateTime(2026, 11, 20, 9, 0));
  final changes = ChangeWriter(
    db,
    CollectionRegistry.build(db),
    HlcClock(clock, prefs),
    prefs,
  );
  await changes.write('Seed home & todo', (c) {
    c.create('homes', {'name': 'Illam'}, id: 'NM-SNZ1');
    c.create('members', {
      'full_name': 'Karthik',
      'first_name': 'Karthik',
      'role': 'admin',
      'status': 'active',
      'color': '#23503A',
    }, id: 'mem-1');
    c.create('todos', {
      'title': 'Fix kitchen tap',
      'due': '2026-11-20',
      'assignee_type': 'member',
      'assignee': 'mem-1',
      'done': false,
    }, id: 'todo-1');
  }, homeId: 'NM-SNZ1');

  final tasksRepo = TasksRepo(db, changes, prefs, clock);
  return (
    db: db,
    prefs: prefs,
    changes: changes,
    tasksRepo: tasksRepo,
    clock: clock,
  );
}

Widget _buildHost({
  required NestDatabase db,
  required DevicePrefs prefs,
  required ChangeWriter changes,
  required TasksRepo tasksRepo,
  required FixedClock clock,
}) => ProviderScope(
  overrides: [
    dbProvider.overrideWithValue(db),
    prefsProvider.overrideWithValue(prefs),
    changesProvider.overrideWithValue(changes),
    tasksRepoProvider.overrideWithValue(tasksRepo),
    clockProvider.overrideWithValue(clock),
    todayDateProvider.overrideWithValue('2026-11-20'),
    myMemberIdProvider.overrideWithValue('mem-1'),
    taskPeopleProvider.overrideWithValue(
      const AsyncData([
        TaskPerson(
          id: 'mem-1',
          type: 'member',
          firstName: 'Karthik',
          color: Color(0xFF23503A),
          isMe: true,
        ),
      ]),
    ),
  ],
  child: MaterialApp(
    theme: NestTheme.light(),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: const Scaffold(
      body: CustomScrollView(slivers: [TodosView()]),
    ),
  ),
);

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets(
    'progressive snooze: 1st next day, 2nd this week, 3rd reject',
    (tester) async {
      final env = await _seedTasksEnv();
      await tester.pumpWidget(
        _buildHost(
          db: env.db,
          prefs: env.prefs,
          changes: env.changes,
          tasksRepo: env.tasksRepo,
          clock: env.clock,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('Fix kitchen tap'), findsOneWidget);

      // 1st snooze -> moves to tomorrow (2026-11-21) with snoozeCount = 1.
      await tester.tap(find.byTooltip('Snooze Fix kitchen tap'));
      await tester.pumpAndSettle();

      var row = await (env.db.select(
        env.db.todos,
      )..where((t) => t.id.equals('todo-1'))).getSingle();
      expect(row.due, '2026-11-21');
      expect(row.dueWeek, '');
      expect(row.snoozeCount, 1);
      expect(find.text('TOMORROW'), findsOneWidget);
      expect(find.textContaining('Snoozed 1×'), findsOneWidget);

      // 2nd snooze -> moves to that week (Monday 2026-11-16), due cleared.
      await tester.tap(find.byTooltip('Snooze Fix kitchen tap'));
      await tester.pumpAndSettle();

      row = await (env.db.select(
        env.db.todos,
      )..where((t) => t.id.equals('todo-1'))).getSingle();
      expect(row.due, '');
      expect(row.dueWeek, '2026-11-16');
      expect(row.snoozeCount, 2);
      expect(find.text('THIS WEEK'), findsOneWidget);
      expect(find.textContaining('Snoozed 2×'), findsOneWidget);

      // 3rd snooze -> opens "Keep this task?" sheet; choosing Reject deletes it.
      await tester.tap(find.byTooltip('Snooze Fix kitchen tap'));
      await tester.pumpAndSettle();

      expect(find.text('Keep this task?'), findsOneWidget);
      expect(find.text('Pick a new date'), findsOneWidget);
      expect(find.text('Reject task'), findsOneWidget);

      await tester.tap(find.text('Reject task'));
      await tester.pumpAndSettle();

      row = await (env.db.select(
        env.db.todos,
      )..where((t) => t.id.equals('todo-1'))).getSingle();
      expect(row.deleted, isTrue);
      expect(find.text('Fix kitchen tap'), findsNothing);
    },
  );

  testWidgets(
    '3rd snooze "Pick a new date" reschedules and resets snoozeCount',
    (tester) async {
      final env = await _seedTasksEnv();
      await env.tasksRepo.snoozeTodoToWeek('todo-1', '2026-11-16');

      await tester.pumpWidget(
        _buildHost(
          db: env.db,
          prefs: env.prefs,
          changes: env.changes,
          tasksRepo: env.tasksRepo,
          clock: env.clock,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('THIS WEEK'), findsOneWidget);

      await tester.tap(find.byTooltip('Snooze Fix kitchen tap'));
      await tester.pumpAndSettle();

      expect(find.text('Keep this task?'), findsOneWidget);
      await tester.tap(find.text('Pick a new date'));
      await tester.pumpAndSettle();

      // Pick November 25 in the Material date picker and tap OK.
      await tester.tap(find.text('25'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final row = await (env.db.select(
        env.db.todos,
      )..where((t) => t.id.equals('todo-1'))).getSingle();
      expect(row.deleted, isFalse);
      expect(row.due, '2026-11-25');
      expect(row.dueWeek, '');
      expect(row.snoozeCount, 0);
      expect(find.text('LATER'), findsOneWidget);
    },
  );
}
