import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/expenses_repo.dart';
import 'package:nm_flat/core/data/repo/salary_repo.dart';
import 'package:nm_flat/core/data/secure/secure_store.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/payroll.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/features/money/spend_sheet.dart';
import 'package:nm_flat/features/salary/salary_actions.dart';
import 'package:nm_flat/features/salary/salary_parts.dart';
import 'package:nm_flat/features/salary/salary_providers.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

PayrollResult _samplePayroll() => computePayroll(
  const PayrollInput(
    month: '2026-11',
    today: '2026-12-02',
    startDate: '2026-01-01',
    rules: [
      PayRulesData(
        effectiveMonth: '2026-01',
        workDays: [1, 2, 3, 4, 5, 6],
        type: PayType.monthly,
        amountPerMonthPaise: 600000,
        paidLeavesPerMonth: 2,
      ),
    ],
    visits: [],
    leaveDates: {},
    adjustments: [],
  ),
);

Future<({
  NestDatabase db,
  DevicePrefs prefs,
  ChangeWriter changes,
  SalaryRepo salaryRepo,
  FixedClock clock,
})> _seedSalaryEnv({String role = 'admin'}) async {
  final db = NestDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final prefs = await DevicePrefs.inMemory();
  await prefs.setCurrentHomeId('NM-SAL1');
  await prefs.setMemberId('mem-1');
  final clock = FixedClock(DateTime(2026, 12, 2, 18, 45));
  final changes = ChangeWriter(
    db,
    CollectionRegistry.build(db),
    HlcClock(clock, prefs),
    prefs,
  );
  await changes.write('Seed home & staff', (c) {
    c.create('homes', {'name': 'Illam'}, id: 'NM-SAL1');
    c.create('members', {
      'full_name': 'Karthik',
      'first_name': 'Karthik',
      'role': role,
      'status': 'active',
      'color': '#23503A',
    }, id: 'mem-1');
    c.create('staff', {
      'name': 'Lakshmi',
      'role': 'Maid',
      'work_days': '1,2,3,4,5,6',
      'expected_times': '09:00',
      'start_date': '2026-01-01',
      'active': true,
    }, id: 'st-1');
    c.create('pay_rules', {
      'staff_id': 'st-1',
      'effective_month': '2026-01',
      'work_days': '1,2,3,4,5,6',
      'pay_type': 'monthly',
      'amount_per_month_paise': 600000,
      'paid_leaves_per_month': 2,
    }, id: 'pr-1');
  }, homeId: 'NM-SAL1');

  final expensesRepo = ExpensesRepo(db, prefs);
  final salaryRepo = SalaryRepo(db, changes, expensesRepo, prefs);
  return (
    db: db,
    prefs: prefs,
    changes: changes,
    salaryRepo: salaryRepo,
    clock: clock,
  );
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('SalaryRepo.markPaid records paidAt, comments, and default expense; updatePaymentDetails updates both', () async {
    final env = await _seedSalaryEnv();
    final paidAtMs = DateTime(2026, 12, 1, 19, 30).millisecondsSinceEpoch;

    await env.salaryRepo.markPaid(
      staffId: 'st-1',
      month: '2026-11',
      r: _samplePayroll(),
      method: 'cash',
      merchantText: 'Lakshmi — November salary',
      today: '2026-12-02',
      date: '2026-12-01',
      paidAt: paidAtMs,
      note: 'Paid cash in evening',
    );

    final attempt = (await env.db.select(env.db.settlementAttempts).get()).single;
    expect(attempt.paidAt, paidAtMs);
    expect(attempt.note, 'Paid cash in evening');
    expect(attempt.method, 'cash');
    expect(attempt.expenseId, isNotNull);

    final exp = (await env.db.select(env.db.expenses).get()).single;
    expect(exp.id, attempt.expenseId);
    expect(exp.source, 'salary');
    expect(exp.category, 'Staff');
    expect(exp.date, '2026-12-01');
    expect(exp.method, 'cash');
    expect(exp.note, 'Paid cash in evening');

    // Update payment details -> updates both attempt and linked expense.
    final updatedAtMs = DateTime(2026, 12, 2, 10, 15).millisecondsSinceEpoch;
    await env.salaryRepo.updatePaymentDetails(
      attemptId: attempt.id,
      method: 'upi',
      paidAt: updatedAtMs,
      note: 'Updated GPay ref #42',
      expenseId: attempt.expenseId,
    );

    final updatedAttempt =
        (await env.db.select(env.db.settlementAttempts).get()).single;
    expect(updatedAttempt.paidAt, updatedAtMs);
    expect(updatedAttempt.method, 'upi');
    expect(updatedAttempt.note, 'Updated GPay ref #42');

    final updatedExp = (await env.db.select(env.db.expenses).get()).single;
    expect(updatedExp.date, '2026-12-02');
    expect(updatedExp.method, 'upi');
    expect(updatedExp.note, 'Updated GPay ref #42');
  });

  test('SalaryRepo.markPaid with addToExpense false skips creating an expense', () async {
    final env = await _seedSalaryEnv();
    final paidAtMs = DateTime(2026, 12, 2, 18, 45).millisecondsSinceEpoch;

    await env.salaryRepo.markPaid(
      staffId: 'st-1',
      month: '2026-11',
      r: _samplePayroll(),
      method: 'upi',
      merchantText: 'Lakshmi — November salary',
      today: '2026-12-02',
      date: '2026-12-02',
      paidAt: paidAtMs,
      note: 'Tracked outside expenses',
      addToExpense: false,
    );

    final attempt = (await env.db.select(env.db.settlementAttempts).get()).single;
    expect(attempt.paidAt, paidAtMs);
    expect(attempt.note, 'Tracked outside expenses');
    expect(attempt.expenseId, isNull);
    expect(await env.db.select(env.db.expenses).get(), isEmpty);
  });

  testWidgets(
    'MarkPaidSheet records date/time + comments + expense by default, and admin can edit/delete the expense in Money',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final env = await _seedSalaryEnv();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(env.db),
            prefsProvider.overrideWithValue(env.prefs),
            secureStoreProvider.overrideWithValue(MemorySecureStore()),
            changesProvider.overrideWithValue(env.changes),
            clockProvider.overrideWithValue(env.clock),
            todayDateProvider.overrideWithValue('2026-12-02'),
          ],
          child: MaterialApp(
            theme: NestTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final viewAsync = ref.watch(
                    salaryViewProvider(('st-1', '2026-11')),
                  );
                  return viewAsync.when(
                    loading: () => const CircularProgressIndicator(),
                    error: (e, _) => Text('$e'),
                    data: (view) => SingleChildScrollView(
                      child: SalaryActions(view: view, month: '2026-11'),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Mark paid button.
      await tester.tap(find.textContaining('Mark ₹'));
      await tester.pumpAndSettle();

      // Date/time chips, comments input, and default-checked Add to expenses are visible.
      expect(find.text('Paid on'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('6:45 PM'), findsOneWidget);
      expect(find.text('Add to expenses'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).last,
        'Paid via GPay with Diwali bonus',
      );
      await tester.tap(find.text('Mark paid'));
      await tester.pumpAndSettle();

      // Paid date/time, comments, and View or edit in Money appear on SalaryActions.
      expect(find.textContaining('Paid on 2 Dec 2026'), findsOneWidget);
      expect(find.textContaining('6:45 PM'), findsOneWidget);
      expect(find.text('Paid via GPay with Diwali bonus'), findsOneWidget);
      expect(find.text('View or edit in Money'), findsOneWidget);

      // Tap View or edit in Money -> opens full editable SpendSheet (not locked!).
      await tester.tap(find.text('View or edit in Money'));
      await tester.pumpAndSettle();
      expect(find.text('Edit spend'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SpendSheet),
          matching: find.text('Paid via GPay with Diwali bonus'),
        ),
        findsOneWidget,
      );
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      // Delete the expense directly from SpendSheet.
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      final activeExpenses = await (env.db.select(
        env.db.expenses,
      )..where((e) => e.deleted.equals(false))).get();
      expect(activeExpenses, isEmpty);

      // Salary screen still keeps exact paid date/time & comments!
      expect(find.textContaining('Paid on 2 Dec 2026'), findsOneWidget);
      expect(find.text('Paid via GPay with Diwali bonus'), findsOneWidget);
      expect(find.text('View or edit in Money'), findsNothing);
    },
  );

  testWidgets(
    'User can override auto-calculated salary amount while paying and when editing payment details',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final env = await _seedSalaryEnv();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(env.db),
            prefsProvider.overrideWithValue(env.prefs),
            secureStoreProvider.overrideWithValue(MemorySecureStore()),
            changesProvider.overrideWithValue(env.changes),
            clockProvider.overrideWithValue(env.clock),
            todayDateProvider.overrideWithValue('2026-12-02'),
          ],
          child: MaterialApp(
            theme: NestTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final viewAsync = ref.watch(
                    salaryViewProvider(('st-1', '2026-11')),
                  );
                  return viewAsync.when(
                    loading: () => const CircularProgressIndicator(),
                    error: (e, _) => Text('$e'),
                    data: (view) => SingleChildScrollView(
                      child: Column(
                        children: [
                          ReceiptCard(view: view, month: '2026-11'),
                          SalaryActions(view: view, month: '2026-11'),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Mark ₹'));
      await tester.pumpAndSettle();

      final amountField = find.byType(TextField).first;
      expect(find.text('Auto-calculated: ₹480'), findsOneWidget);

      // Invalid amount shows validation error.
      await tester.enterText(amountField, '0');
      await tester.tap(find.text('Mark paid'));
      await tester.pumpAndSettle();
      expect(find.text('Check the amount'), findsOneWidget);

      // Override ₹480 to ₹6,500 -> Reset appears and header updates.
      await tester.enterText(amountField, '6500');
      await tester.pumpAndSettle();
      expect(find.text('Reset'), findsOneWidget);
      expect(find.text('Mark ₹6,500 as paid?'), findsOneWidget);

      await tester.tap(find.text('Mark paid'));
      await tester.pumpAndSettle();

      // Both settlement attempt and linked expense record ₹6,500 while netPaise stays ₹480.
      final attempt =
          (await env.db.select(env.db.settlementAttempts).get()).single;
      expect(attempt.amountPaise, 650000);
      expect(attempt.netPaise, 48000);

      final exp = (await env.db.select(env.db.expenses).get()).single;
      expect(exp.amountPaise, 650000);

      // ReceiptCard & SalaryActions show the overridden amount and auto-calculated note.
      expect(find.text('₹6,500'), findsOneWidget);
      expect(find.text('Auto-calculated was ₹480'), findsOneWidget);
      expect(find.textContaining('Paid ₹6,500'), findsOneWidget);

      // Edit payment details -> update overridden amount to ₹6,200.
      await tester.tap(find.byTooltip('Edit payment details'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '6200');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final updatedAttempt =
          (await env.db.select(env.db.settlementAttempts).get()).single;
      expect(updatedAttempt.amountPaise, 620000);
      final updatedExp = (await env.db.select(env.db.expenses).get()).single;
      expect(updatedExp.amountPaise, 620000);
      expect(find.text('₹6,200'), findsOneWidget);
    },
  );

  testWidgets('Non-admin member sees read-only sheet for salary expense', (
    tester,
  ) async {
    final env = await _seedSalaryEnv(role: 'member');
    await env.salaryRepo.markPaid(
      staffId: 'st-1',
      month: '2026-11',
      r: _samplePayroll(),
      method: 'upi',
      merchantText: 'Lakshmi — November salary',
      today: '2026-12-02',
      paidAt: env.clock.nowMs,
    );
    final exp = (await env.db.select(env.db.expenses).get()).single;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(env.db),
          prefsProvider.overrideWithValue(env.prefs),
          secureStoreProvider.overrideWithValue(MemorySecureStore()),
          changesProvider.overrideWithValue(env.changes),
          clockProvider.overrideWithValue(env.clock),
          todayDateProvider.overrideWithValue('2026-12-02'),
        ],
        child: MaterialApp(
          theme: NestTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => showSpendSheet(context, ref, existing: exp),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Edit spend'), findsNothing);
    expect(find.text('Open salary'), findsOneWidget);
  });
}
