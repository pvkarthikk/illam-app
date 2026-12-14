import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/cycle_repo.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/features/cycle/cycle_screen.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/features/today/sections/cycle_summary_section.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<({
  NestDatabase db,
  DevicePrefs prefs,
  ChangeWriter changes,
  CycleRepo repo,
  FixedClock clock,
})> _seedCycleEnv() async {
  final db = NestDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final prefs = await DevicePrefs.inMemory();
  await prefs.setCurrentHomeId('NM-CYC1');
  await prefs.setMemberId('mem-1');
  final clock = FixedClock(DateTime(2026, 12, 14, 10, 0));
  final changes = ChangeWriter(
    db,
    CollectionRegistry.build(db),
    HlcClock(clock, prefs),
    prefs,
  );
  await changes.write('Seed home', (c) {
    c.create('homes', {'name': 'Illam'}, id: 'NM-CYC1');
    c.create('members', {
      'full_name': 'Priya',
      'first_name': 'Priya',
      'role': 'admin',
      'status': 'active',
      'color': '#23503A',
    }, id: 'mem-1');
  }, homeId: 'NM-CYC1');

  final repo = CycleRepo(db, changes, prefs);
  return (db: db, prefs: prefs, changes: changes, repo: repo, clock: clock);
}

Widget _host({
  required NestDatabase db,
  required DevicePrefs prefs,
  required ChangeWriter changes,
  required CycleRepo repo,
  required FixedClock clock,
  required Widget child,
}) => ProviderScope(
  overrides: [
    dbProvider.overrideWithValue(db),
    prefsProvider.overrideWithValue(prefs),
    changesProvider.overrideWithValue(changes),
    cycleRepoProvider.overrideWithValue(repo),
    clockProvider.overrideWithValue(clock),
    todayDateProvider.overrideWithValue('2026-12-14'),
    myMemberIdProvider.overrideWithValue('mem-1'),
  ],
  child: MaterialApp(
    theme: NestTheme.light(),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: child,
  ),
);

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('en');
  });

  testWidgets(
    'Cycle tracker is disabled by default, hides Today card, and logs dates + parameters once enabled',
    (tester) async {
      final env = await _seedCycleEnv();
      expect(env.prefs.cycleTrackerEnabled, isFalse);

      // Today summary card renders nothing while disabled.
      await tester.pumpWidget(
        _host(
          db: env.db,
          prefs: env.prefs,
          changes: env.changes,
          repo: env.repo,
          clock: env.clock,
          child: const Scaffold(body: CycleSummarySection()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cycle tracker'), findsNothing);

      // Mount CycleScreen: disabled state shown initially.
      await tester.pumpWidget(
        _host(
          db: env.db,
          prefs: env.prefs,
          changes: env.changes,
          repo: env.repo,
          clock: env.clock,
          child: const CycleScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cycle tracker is off'), findsOneWidget);
      expect(find.text('Log period'), findsNothing);

      // Enable cycle tracker toggle.
      await tester.tap(find.text('Enable cycle tracker'));
      await tester.pumpAndSettle();
      expect(env.prefs.cycleTrackerEnabled, isTrue);
      expect(find.text('Cycle tracker is off'), findsNothing);
      expect(find.text('Log period'), findsOneWidget);

      // Open Log period sheet and record flow, pain, mood, symptom, temperature, and notes.
      await tester.tap(find.text('Log period'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Heavy'));
      await tester.tap(find.text('Moderate'));
      await tester.tap(find.text('Tired'));
      await tester.ensureVisible(find.text('Cramps'));
      await tester.tap(find.text('Cramps'));
      await tester.ensureVisible(find.text('Basal temperature (°C, optional)'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Basal temperature (°C, optional)'),
        '36.6',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Notes (optional)'),
        'Warm compress helped',
      );
      await tester.ensureVisible(find.text('Save log'));
      await tester.tap(find.text('Save log'));
      await tester.pumpAndSettle();

      // Persisted in Drift cycle_logs table with all parameters.
      final rows = await env.db.select(env.db.cycleLogs).get();
      expect(rows.length, 1);
      final saved = rows.single;
      expect(saved.startDate, '2026-12-14');
      expect(saved.endDate, isNull);
      expect(saved.flow, 'heavy');
      expect(saved.painLevel, 2);
      expect(saved.mood, 'tired');
      expect(saved.symptoms, 'cramps');
      expect(saved.temperatureC, 36.6);
      expect(saved.notes, 'Warm compress helped');

      // Summary card shows active Period day 1 and quick End period today button.
      expect(find.text('Period · day 1'), findsOneWidget);
      expect(find.text('End period today'), findsOneWidget);

      // Mark period ended today.
      await tester.tap(find.text('End period today'));
      await tester.pumpAndSettle();

      // Scroll to logged cycle history card to verify parameters and notes.
      await tester.scrollUntilVisible(
        find.text('Warm compress helped'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('36.6 °C'), findsOneWidget);
      expect(find.text('Warm compress helped'), findsOneWidget);

      final updated = await (env.db.select(
        env.db.cycleLogs,
      )..where((c) => c.id.equals(saved.id))).getSingle();
      expect(updated.endDate, '2026-12-14');

      // Today summary card is now visible while enabled.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('today-enabled'),
          child: _host(
            db: env.db,
            prefs: env.prefs,
            changes: env.changes,
            repo: env.repo,
            clock: env.clock,
            child: const Scaffold(body: CycleSummarySection()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CYCLE TRACKER'), findsOneWidget);
      expect(find.text('Period · day 1'), findsOneWidget);
    },
  );
}
