import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/todo_dates.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

/// Formats the due-date or week label for a to-do row.
String todoDueLabel(TodoRow row, String today, AppLocalizations l10n) {
  if (row.due.isNotEmpty) {
    return '📅 ${Formatters.dayLabel(row.due, today, l10n)}';
  }
  if (row.dueWeek.isNotEmpty) {
    if (row.dueWeek == weekStartMonday(today)) {
      return '📅 ${l10n.tasksThisWeekLabel}';
    }
    final weekStr = Formatters.safeDateFormat(
      'd MMM',
      l10n.localeName,
    ).format(Dates.parse(row.dueWeek));
    return '📅 ${l10n.tasksWeekOfLabel(weekStr)}';
  }
  return '';
}

/// Runs the 3-step progressive snooze flow for [row]:
/// 1. 1st snooze -> moves to next day.
/// 2. 2nd snooze -> moves to that week (no specific day).
/// 3. 3rd snooze -> asks the user to either pick a new date or reject the task.
Future<bool> handleTodoSnooze(
  BuildContext context,
  WidgetRef ref,
  TodoRow row,
) async {
  final l10n = AppLocalizations.of(context);
  final today = ref.read(todayDateProvider);
  final repo = ref.read(tasksRepoProvider);
  final snackbar = ref.read(snackbarProvider);
  final plan = planTodoSnooze(
    snoozeCount: row.snoozeCount,
    due: row.due,
    today: today,
  );

  switch (plan) {
    case SnoozeToNextDay(:final nextDue):
      final res = await repo.snoozeTodoNextDay(row.id, nextDue);
      snackbar.show(
        l10n.tasksSnoozedNextDay(
          row.title,
          Formatters.dayLabel(nextDue, today, l10n),
        ),
        undo: res.undo,
      );
      return true;
    case SnoozeToWeek(:final weekMonday):
      final res = await repo.snoozeTodoToWeek(row.id, weekMonday);
      final msg = weekMonday == weekStartMonday(today)
          ? l10n.tasksSnoozedThisWeek(row.title)
          : l10n.tasksSnoozedWeekOf(
              row.title,
              Formatters.safeDateFormat(
                'd MMM',
                l10n.localeName,
              ).format(Dates.parse(weekMonday)),
            );
      snackbar.show(msg, undo: res.undo);
      return true;
    case SnoozeAskUser():
      return _showThirdSnoozeSheet(context, ref, row, today);
  }
}

enum _ThirdSnoozeChoice { newDate, reject }

Future<bool> _showThirdSnoozeSheet(
  BuildContext context,
  WidgetRef ref,
  TodoRow row,
  String today,
) async {
  final l10n = AppLocalizations.of(context);
  final choice = await showNestSheet<_ThirdSnoozeChoice>(
    context,
    (sheetCtx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NestSheetHeader(
          title: l10n.tasksSnoozeThirdTitle,
          lead: l10n.tasksSnoozeThirdLead(row.title),
        ),
        NestButton(
          label: l10n.tasksSnoozeNewDate,
          icon: Icons.calendar_today_outlined,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          onPressed: () =>
              Navigator.of(sheetCtx).pop(_ThirdSnoozeChoice.newDate),
        ),
        const SizedBox(height: 10),
        NestButton(
          label: l10n.tasksSnoozeReject,
          icon: Icons.delete_outline_rounded,
          kind: NestButtonKind.dangerGhost,
          size: NestButtonSize.block,
          onPressed: () =>
              Navigator.of(sheetCtx).pop(_ThirdSnoozeChoice.reject),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;

  final repo = ref.read(tasksRepoProvider);
  final snackbar = ref.read(snackbarProvider);

  switch (choice) {
    case _ThirdSnoozeChoice.reject:
      final res = await repo.deleteTodo(row.id);
      snackbar.show(l10n.tasksSnoozeRejected(row.title), undo: res.undo);
      return true;
    case _ThirdSnoozeChoice.newDate:
      final todayDt = Dates.parse(today);
      final picked = await showDatePicker(
        context: context,
        initialDate: todayDt,
        firstDate: todayDt,
        lastDate: DateTime(todayDt.year + 5, todayDt.month, todayDt.day),
      );
      if (picked == null) return false;
      final newDue = Dates.iso(picked);
      final res = await repo.rescheduleTodo(row.id, newDue);
      snackbar.show(
        l10n.tasksSnoozeRescheduled(
          row.title,
          Formatters.dayLabel(newDue, today, l10n),
        ),
        undo: res.undo,
      );
      return true;
  }
}
