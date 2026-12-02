import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/lists_repo.dart';
import 'package:nm_flat/core/data/repo/tasks_repo.dart';
import 'package:nm_flat/core/data/secure/secure_store.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/features/history/history_screen.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class _TestClock implements Clock {
  _TestClock(this._now);
  DateTime _now;

  void set(DateTime dt) => _now = dt;

  @override
  DateTime now() => _now;

  @override
  int get nowMs => _now.millisecondsSinceEpoch;
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets(
    'HistoryScreen traces done tasks & shopping items and lets user configure retention days',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final db = NestDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final prefs = await DevicePrefs.inMemory();
      await prefs.setCurrentHomeId('NM-HIST1');
      await prefs.setMemberId('mem-1');
      final clock = _TestClock(DateTime(2026, 12, 2, 14, 0));
      final changes = ChangeWriter(
        db,
        CollectionRegistry.build(db),
        HlcClock(clock, prefs),
        prefs,
      );
      await changes.write('Seed home', (c) {
        c.create('homes', {'name': 'Illam'}, id: 'NM-HIST1');
        c.create('members', {
          'full_name': 'Karthik',
          'first_name': 'Karthik',
          'role': 'admin',
          'status': 'active',
          'color': '#23503A',
        }, id: 'mem-1');
      }, homeId: 'NM-HIST1');

      final tasks = TasksRepo(db, changes, prefs, clock);
      final lists = ListsRepo(db, changes, prefs, clock);

      // Seed an older done to-do (15 days ago — within 30d default, outside 7d).
      await tasks.createTodo(
        title: 'Service AC',
        due: '2026-11-17',
        assigneeType: 'member',
        assignee: 'mem-1',
      );
      final acTodo = (await db.select(db.todos).get()).single;
      clock.set(DateTime(2026, 11, 17, 10, 30));
      await tasks.setTodoDone(acTodo.id, true);

      // Seed a recent routine done today.
      await tasks.createRoutine(
        name: 'Clean kitchen',
        room: 'Kitchen',
        everyDays: 7,
        assigneeType: 'member',
        assignee: 'mem-1',
        today: '2026-11-25',
      );
      final routine = (await db.select(db.routines).get()).single;
      clock.set(DateTime(2026, 12, 2, 9, 15));
      await tasks.markRoutineDone(routine.id, '2026-12-02');

      // Seed a cleared shopping item from yesterday.
      clock.set(DateTime(2026, 12, 1, 18, 20));
      await lists.addItem(
        homeId: 'NM-HIST1',
        list: 'grocery',
        text: 'Milk 2 L',
        pickedChannel: 'zepto',
      );
      final milk = (await db.select(db.items).get()).single;
      await lists.tickGroup([milk.id], true);
      await lists.clearChannel('grocery', 'zepto');

      // Seed a ticked (not yet cleared) shopping item from today.
      clock.set(DateTime(2026, 12, 2, 13, 45));
      await lists.addItem(
        homeId: 'NM-HIST1',
        list: 'grocery',
        text: 'Bread',
        pickedChannel: 'blinkit',
      );
      final bread = (await (db.select(
        db.items,
      )..where((i) => i.deleted.equals(false))).get()).single;
      await lists.tickGroup([bread.id], true);

      clock.set(DateTime(2026, 12, 2, 14, 0));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(db),
            prefsProvider.overrideWithValue(prefs),
            secureStoreProvider.overrideWithValue(MemorySecureStore()),
            changesProvider.overrideWithValue(changes),
            clockProvider.overrideWithValue(clock),
            todayDateProvider.overrideWithValue('2026-12-02'),
          ],
          child: MaterialApp(
            theme: NestTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const HistoryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default 30 days shows all 4 items across Today, Yesterday, and Nov 17.
      expect(find.text('Last 30 days'), findsOneWidget);
      expect(find.text('Tracking last 30 days'), findsOneWidget);
      expect(find.text('Clean kitchen'), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('2 L'), findsOneWidget);
      expect(find.text('On list'), findsOneWidget);
      expect(find.text('Service AC'), findsOneWidget);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('YESTERDAY'), findsOneWidget);

      // Switch to Shopping tab -> only Milk & Bread show.
      await tester.tap(find.text('Shopping'));
      await tester.pumpAndSettle();
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      expect(find.text('Clean kitchen'), findsNothing);
      expect(find.text('Service AC'), findsNothing);

      // Switch to Tasks tab -> Clean kitchen & Service AC show.
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Clean kitchen'), findsOneWidget);
      expect(find.text('Service AC'), findsOneWidget);
      expect(find.text('Milk'), findsNothing);

      // Open retention config sheet via "Change".
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.text('History to keep'), findsOneWidget);

      // Invalid value shows error.
      final field = find.byType(TextField).last;
      await tester.enterText(field, '0');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a number between 1 and 365.'), findsOneWidget);

      // Pick "7 days" preset and save -> prunes 15-day-old "Service AC".
      await tester.tap(find.text('7 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(prefs.historyRetentionDays, 7);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Tracking last 7 days'), findsOneWidget);
      expect(find.text('Clean kitchen'), findsOneWidget);
      expect(find.text('Service AC'), findsNothing);
    },
  );
}
