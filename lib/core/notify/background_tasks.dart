import 'dart:convert';
import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import 'package:nm_flat/core/backup/backup_schedule.dart';
import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/db/db_key.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/secure/secure_store.dart';
import 'package:nm_flat/core/domain/bills.dart';
import 'package:nm_flat/core/domain/duplicate_hint.dart';
import 'package:nm_flat/core/domain/payroll.dart';
import 'package:nm_flat/core/domain/reminder_rules.dart';
import 'package:nm_flat/core/domain/routine_state.dart';
import 'package:nm_flat/core/domain/salary_months.dart';
import 'package:nm_flat/core/domain/staff_text.dart';
import 'package:nm_flat/core/notify/notification_actions.dart';
import 'package:nm_flat/core/notify/notifications.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/sync/background_sync.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/widgets/widget_actions.dart';
import 'package:nm_flat/features/account/appearance_controller.dart';
import 'package:nm_flat/features/salary/salary_providers.dart';

@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  final container = await openBackgroundContainer();
  try {
    if (container.read(prefsProvider).currentHomeId != null) {
      await handleNotificationAction(container.read, r);
    }
  } finally {
    await container.read(dbProvider).close();
    container.dispose();
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    DartPluginRegistrant.ensureInitialized();
    final container = await openBackgroundContainer();
    try {
      switch (task) {
        case 'nm.plan':
          await planAndEnqueue(container.read);
          await _syncWidgetsBestEffort(container.read);
        case 'nm.show':
          await showIfStillValid(
            container.read,
            inputData ?? const <String, dynamic>{},
          );
        case 'nm.sync':
          await runBackgroundSync(container.read);
          await _syncWidgetsBestEffort(container.read);
        case backupTaskName:
          return await runBackupTask(
            container.read,
            inputData ?? const <String, dynamic>{},
          );
      }
      return true;
    } finally {
      await container.read(dbProvider).close();
      container.dispose();
    }
  });
}

Future<void> _syncWidgetsBestEffort(Reader read) async {
  try {
    await drainPendingWidgetActions(read);
    await pushWidgetSnapshots(read);
  } on Object {
    // Best-effort widget refresh; never fail background tasks.
  }
}

Future<ProviderContainer> openBackgroundContainer() async {
  await initializeDateFormatting();
  final prefs = await DevicePrefs.open();
  await prefs.reload();
  final secure = FlutterSecureStore();
  final keyHex = await DbKey.loadOrCreate(secure);
  final container = ProviderContainer(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      dbProvider.overrideWithValue(NestDatabase.open(keyHex: keyHex)),
      secureStoreProvider.overrideWithValue(secure),
    ],
  );
  await container.read(currentHomeIdProvider.future);
  return container;
}

Future<ReminderInputs?> loadReminderInputs(Reader read) {
  final clock = read(clockProvider);
  final now = clock.now();
  return loadReminderInputsForDay(
    read,
    day: Dates.today(clock),
    now: now,
    isToday: true,
  );
}

Future<ReminderInputs?> loadReminderInputsForDay(
  Reader read, {
  required String day,
  required DateTime now,
  required bool isToday,
}) async {
  final prefs = read(prefsProvider);
  final homeId = prefs.currentHomeId;
  if (homeId == null || homeId.isEmpty) return null;

  final db = read(dbProvider);
  final staffRows =
      await (db.select(db.staff)
            ..where(
              (s) =>
                  s.homeId.equals(homeId) &
                  s.deleted.equals(false) &
                  s.active.equals(true),
            )
            ..orderBy([(s) => OrderingTerm.asc(s.name)]))
          .get();
  final visits = isToday
      ? await (db.select(db.visits)
              ..where(
                (v) =>
                    v.homeId.equals(homeId) &
                    v.deleted.equals(false) &
                    v.date.equals(day),
              )
              ..orderBy([(v) => OrderingTerm.asc(v.inAt)]))
            .get()
      : const <Visit>[];
  final leaves =
      await (db.select(db.leaves)..where(
            (l) =>
                l.homeId.equals(homeId) &
                l.deleted.equals(false) &
                l.date.equals(day),
          ))
          .get();
  final routines =
      await (db.select(db.routines)
            ..where((r) => r.homeId.equals(homeId) & r.deleted.equals(false))
            ..orderBy([(r) => OrderingTerm.asc(r.name)]))
          .get();
  final todos =
      await (db.select(db.todos)
            ..where(
              (t) =>
                  t.homeId.equals(homeId) &
                  t.deleted.equals(false) &
                  t.done.equals(false),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.due)]))
          .get();
  final bills =
      await (db.select(db.bills)
            ..where((b) => b.homeId.equals(homeId) & b.deleted.equals(false)))
          .get();
  final month = Dates.month(day);
  final monthStart = Dates.monthStart(month);
  final nextMonthStart = Dates.monthStart(nextMonth(month));
  final monthExpenses = isToday
      ? await (db.select(db.expenses)..where(
              (e) =>
                  e.homeId.equals(homeId) &
                  e.deleted.equals(false) &
                  e.date.isBiggerOrEqualValue(monthStart) &
                  e.date.isSmallerThanValue(nextMonthStart),
            ))
            .get()
      : const <ExpenseRow>[];
  final prevStart = Dates.monthStart(prevMonth(month));
  final rawPayments =
      await (db.select(db.expenses)..where(
            (e) =>
                e.homeId.equals(homeId) &
                e.deleted.equals(false) &
                e.billId.isNotNull() &
                e.date.isBiggerOrEqualValue(prevStart),
          ))
          .get();
  final byBill = <String, List<SpendLite>>{};
  for (final e in rawPayments) {
    final bid = e.billId;
    if (bid != null) {
      (byBill[bid] ??= []).add(
        SpendLite(
          id: e.id,
          merchant: e.merchant,
          merchantKey: e.merchantKey,
          date: e.date,
          source: e.source,
          addedBy: e.addedBy,
          amountPaise: e.amountPaise,
          createdAt: e.createdAt,
          orderChannel: e.orderChannel,
          billId: e.billId,
          forMonth: e.forMonth,
          settlementAttemptId: e.settlementAttemptId,
          method: e.method,
        ),
      );
    }
  }

  final visitStarts = <String, List<DateTime>>{};
  for (final v in visits) {
    final sid = v.staffId;
    final inAt = v.inAt;
    if (sid != null && inAt != null) {
      (visitStarts[sid] ??= []).add(DateTime.fromMillisecondsSinceEpoch(inAt));
    }
  }

  final onLeaveOnDay = <String>{
    for (final l in leaves)
      if (l.staffId != null) l.staffId!,
  };

  final dueTitles = <String>[
    for (final r in routines)
      if (routineState(
            lastDone: r.lastDone,
            everyDays: r.everyDays,
            today: day,
          ).left <=
          0)
        r.name,
    for (final t in todos)
      if (!t.done && t.due.isNotEmpty && Dates.daysBetween(t.due, day) >= 0)
        t.title,
  ];
  final dueCount = dueTitles.length;

  final billInfos = <BillInfo>[
    for (final b in bills)
      if (b.active)
        () {
          final st = billStatus(
            firstDueMonth: b.firstDueMonth,
            dueDay: b.dueDay,
            payments: byBill[b.id] ?? const [],
            today: day,
          );
          return BillInfo(
            id: b.id,
            name: b.name,
            method: b.method,
            dueDate: st.dueDate,
            firstDueMonth: b.firstDueMonth,
            usualPaise: b.usualAmountPaise,
            active: b.active,
            remind: b.remind,
            paidThisMonth: st.kind == BillDue.paid,
          );
        }(),
  ];

  final me = read(myMemberIdProvider);
  final iAddedSpendToday =
      isToday && monthExpenses.any((e) => e.addedBy == me && e.date == day);
  final workDaysByStaff = <String, List<int>>{};
  for (final s in staffRows) {
    final ruleRows =
        await (db.select(db.payRules)
              ..where(
                (r) =>
                    r.homeId.equals(homeId) &
                    r.deleted.equals(false) &
                    r.staffId.equals(s.id),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.effectiveMonth)]))
            .get();
    final days = workDaysForMonth(
      [for (final r in ruleRows) rulesFromRow(r)],
      month,
    );
    if (days != null) workDaysByStaff[s.id] = days;
  }

  return ReminderInputs(
    today: day,
    now: now,
    staff: [
      for (final s in staffRows)
        StaffInfo(
          id: s.id,
          name: s.name ?? '',
          startDate: s.startDate ?? '',
          endDate: s.endDate,
          active: s.active,
          workDays: workDaysByStaff[s.id] ?? parseWorkDays(s.workDays),
          expectedTimes: parseTimes(s.expectedTimes),
        ),
    ],
    visitStartsToday: visitStarts,
    onLeaveToday: onLeaveOnDay,
    dueCount: dueCount,
    dueTitles: dueTitles,
    bills: billInfos,
    iAddedSpendToday: iAddedSpendToday,
    arrivalOn: prefs.notifArrival,
    digestOn: prefs.notifDigest,
    billOn: prefs.notifBillDue,
    eveningOn: prefs.notifEvening,
  );
}

class _LiveReminderScheduler extends PluginReminderScheduler {
  const _LiveReminderScheduler();

  @override
  Future<void> cancelLegacyWork() async {
    try {
      await Workmanager().cancelByTag('nm.show');
    } catch (_) {}
  }
}

Future<void> planAndEnqueue(
  Reader read, {
  ReminderScheduler? scheduler,
}) async {
  final prefs = read(prefsProvider);
  await prefs.reload();
  final clock = read(clockProvider);
  final now = clock.now();
  final today = Dates.today(clock);
  final tomorrow = Dates.addDays(today, 1);

  final todayInputs = await loadReminderInputsForDay(
    read,
    day: today,
    now: now,
    isToday: true,
  );
  if (todayInputs == null) return;

  final tomorrowInputs = await loadReminderInputsForDay(
    read,
    day: tomorrow,
    now: now,
    isToday: false,
  );

  final activeScheduler = scheduler ?? const _LiveReminderScheduler();
  final l10n = lookupUserLocalizations(prefs);

  // Clean up any legacy WorkManager nm.show tasks from older app versions so
  // AlarmManager is the single source of truth without duplicate delivery.
  await activeScheduler.cancelLegacyWork();

  final desired = <PlannedReminder>[
    ...planToday(todayInputs),
    if (tomorrowInputs != null) ...planToday(tomorrowInputs),
  ];
  final allDesiredKeys = <String>{for (final r in desired) r.key};
  final previouslyScheduled = prefs.scheduledNotifKeys.toSet();
  final nextScheduled = <String>[];

  for (final r in desired) {
    if (prefs.wasNotifShown(r.key)) continue;
    final delay = r.at.difference(now);
    if (delay > Duration.zero) {
      await activeScheduler.schedule(r, l10n);
      nextScheduled.add(r.key);
    } else if (previouslyScheduled.contains(r.key)) {
      // AlarmManager already armed this before its fire time; avoid a duplicate
      // catch-up notification while keeping any unread tray item intact.
      await prefs.markNotifShown(r.key, today);
    } else if (delay >= const Duration(minutes: -30) &&
        stillValid(r, todayInputs)) {
      await activeScheduler.showNow(r, l10n);
      await prefs.markNotifShown(r.key, today);
    }
  }

  for (final oldKey in previouslyScheduled) {
    if (!allDesiredKeys.contains(oldKey)) {
      try {
        await activeScheduler.cancelKey(oldKey);
      } catch (_) {}
    }
  }
  await prefs.setScheduledNotifKeys(nextScheduled);

  try {
    final active = await activeScheduler.activeNotifications();
    for (final n in active) {
      final payload = n.payload;
      final id = n.id;
      if (payload == null || id == null) continue;
      try {
        final data = jsonDecode(payload) as Map<String, dynamic>;
        final kindName = data['kind'] as String? ?? '';
        final key = data['key'] as String? ?? '';
        if (kindName == ReminderKind.arrival.name) {
          final probe = PlannedReminder(
            key,
            ReminderKind.arrival,
            now,
            const {},
          );
          if (!stillValid(probe, todayInputs)) {
            await activeScheduler.cancelId(id);
          }
        } else if ((kindName == ReminderKind.digest.name ||
                kindName == ReminderKind.afternoonTasks.name ||
                kindName == ReminderKind.nightTasks.name) &&
            todayInputs.dueCount == 0) {
          await activeScheduler.cancelId(id);
        }
      } catch (_) {}
    }
  } catch (_) {}
}

Future<void> showIfStillValid(Reader read, Map<String, dynamic> input) async {
  await read(prefsProvider).reload();
  final inputs = await loadReminderInputs(read);
  if (inputs == null) return;
  final key = input['key'] as String?;
  if (key == null) return;

  final r = planToday(inputs).where((p) => p.key == key).firstOrNull;
  if (r == null) return;
  final prefs = read(prefsProvider);
  if (!stillValid(r, inputs) || prefs.wasNotifShown(r.key)) return;

  await showReminder(r, lookupUserLocalizations(prefs));
  await prefs.markNotifShown(r.key, inputs.today);
}

Future<int> runRemindersNow(Reader read) async {
  await read(prefsProvider).clearNotifShown();
  final inputs = await loadReminderInputs(read);
  if (inputs == null) return 0;

  final prefs = read(prefsProvider);
  final l10n = lookupUserLocalizations(prefs);
  var shown = 0;
  for (final r in planToday(inputs)) {
    if (!stillValid(r, inputs)) continue;
    await showReminder(r, l10n);
    await prefs.markNotifShown(r.key, inputs.today);
    shown++;
  }
  return shown;
}
