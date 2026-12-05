import 'package:nm_flat/core/time/dates.dart';

enum TodoGroup { overdue, today, tomorrow, thisWeek, later }

/// Monday (`YYYY-MM-DD`) of the ISO week (Mon–Sun) containing [dateIso].
String weekStartMonday(String dateIso) {
  final w = Dates.weekdayIso(dateIso); // 1 = Mon .. 7 = Sun
  return Dates.addDays(dateIso, -(w - 1));
}

TodoGroup todoGroup(String due, String today, {String dueWeek = ''}) {
  if (due.isEmpty) {
    if (dueWeek.isEmpty) return TodoGroup.later;
    final currentWeek = weekStartMonday(today);
    final cmp = dueWeek.compareTo(currentWeek);
    if (cmp < 0) return TodoGroup.overdue;
    if (cmp == 0) return TodoGroup.thisWeek;
    return TodoGroup.later;
  }
  final diff = Dates.daysBetween(today, due);
  if (diff < 0) return TodoGroup.overdue;
  if (diff == 0) return TodoGroup.today;
  if (diff == 1) return TodoGroup.tomorrow;
  return TodoGroup.later;
}

({String today, String tomorrow, String weekend, String nextWeek}) whenDates(
  String today,
) {
  final wIso = Dates.weekdayIso(today);
  var toSat = (6 - wIso) % 7;
  if (toSat <= 0) toSat += 7;
  return (
    today: today,
    tomorrow: Dates.addDays(today, 1),
    weekend: Dates.addDays(today, toSat),
    nextWeek: Dates.addDays(today, 7),
  );
}

sealed class TodoSnoozePlan {
  const TodoSnoozePlan();
}

/// 1st snooze: move the task to the next day.
final class SnoozeToNextDay extends TodoSnoozePlan {
  const SnoozeToNextDay(this.nextDue);
  final String nextDue;
}

/// 2nd snooze: move the task to that week (no specific day).
final class SnoozeToWeek extends TodoSnoozePlan {
  const SnoozeToWeek(this.weekMonday);
  final String weekMonday;
}

/// 3rd (or subsequent) snooze: ask the user whether to reject or pick a new date.
final class SnoozeAskUser extends TodoSnoozePlan {
  const SnoozeAskUser();
}

/// Computes the next progressive snooze step for a to-do.
///
/// - `snoozeCount <= 0` (1st snooze): moves the task to the next day
///   (`max(due, today) + 1 day`).
/// - `snoozeCount == 1` (2nd snooze): moves the task to the week of
///   `max(due, today)` with no specific day (`due = ''`, `dueWeek = Monday`).
/// - `snoozeCount >= 2` (3rd snooze): prompts the user to either reject the
///   task or pick a new date.
TodoSnoozePlan planTodoSnooze({
  required int snoozeCount,
  required String due,
  required String today,
}) {
  if (snoozeCount >= 2) {
    return const SnoozeAskUser();
  }
  final base = (due.isNotEmpty && Dates.daysBetween(today, due) > 0)
      ? due
      : today;
  if (snoozeCount <= 0) {
    return SnoozeToNextDay(Dates.addDays(base, 1));
  }
  return SnoozeToWeek(weekStartMonday(base));
}
