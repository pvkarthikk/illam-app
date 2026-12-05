import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/todo_dates.dart';

void main() {
  const today = '2026-11-20'; // Friday

  test('todoGroup categorizes -1/0/+1/+3 days correctly', () {
    expect(todoGroup('2026-11-19', today), TodoGroup.overdue);
    expect(todoGroup('2026-11-20', today), TodoGroup.today);
    expect(todoGroup('2026-11-21', today), TodoGroup.tomorrow);
    expect(todoGroup('2026-11-23', today), TodoGroup.later);
  });

  test('whenDates computes today, tomorrow, weekend, nextWeek', () {
    final fri = whenDates('2026-11-20');
    expect(fri.today, '2026-11-20');
    expect(fri.tomorrow, '2026-11-21');
    expect(fri.weekend, '2026-11-21');
    expect(fri.nextWeek, '2026-11-27');

    final sat = whenDates('2026-11-21');
    expect(sat.weekend, '2026-11-28');

    final sun = whenDates('2026-11-22');
    expect(sun.weekend, '2026-11-28');
  });

  test('weekStartMonday returns ISO Monday for every weekday', () {
    expect(weekStartMonday('2026-11-16'), '2026-11-16'); // Mon
    expect(weekStartMonday('2026-11-20'), '2026-11-16'); // Fri
    expect(weekStartMonday('2026-11-22'), '2026-11-16'); // Sun
    expect(weekStartMonday('2026-11-23'), '2026-11-23'); // Next Mon
  });

  test('todoGroup handles week-only todos via dueWeek', () {
    // today = 2026-11-20 (week of 2026-11-16)
    expect(todoGroup('', today, dueWeek: '2026-11-09'), TodoGroup.overdue);
    expect(todoGroup('', today, dueWeek: '2026-11-16'), TodoGroup.thisWeek);
    expect(todoGroup('', today, dueWeek: '2026-11-23'), TodoGroup.later);
    expect(todoGroup('', today), TodoGroup.later);
  });

  test('planTodoSnooze follows 3-step progressive escalation', () {
    // 1st snooze (snoozeCount == 0): move to next day.
    final step1Today = planTodoSnooze(
      snoozeCount: 0,
      due: '2026-11-20',
      today: today,
    );
    expect(step1Today, isA<SnoozeToNextDay>());
    expect((step1Today as SnoozeToNextDay).nextDue, '2026-11-21');

    // Overdue task snoozed first time moves to tomorrow (today + 1), not past date + 1.
    final step1Overdue = planTodoSnooze(
      snoozeCount: 0,
      due: '2026-11-10',
      today: today,
    );
    expect((step1Overdue as SnoozeToNextDay).nextDue, '2026-11-21');

    // Future task snoozed first time moves to due + 1.
    final step1Future = planTodoSnooze(
      snoozeCount: 0,
      due: '2026-11-25',
      today: today,
    );
    expect((step1Future as SnoozeToNextDay).nextDue, '2026-11-26');

    // 2nd snooze (snoozeCount == 1): move to that week (Monday of max(due, today)).
    final step2SameWeek = planTodoSnooze(
      snoozeCount: 1,
      due: '2026-11-21', // Saturday of week 2026-11-16
      today: today,
    );
    expect(step2SameWeek, isA<SnoozeToWeek>());
    expect((step2SameWeek as SnoozeToWeek).weekMonday, '2026-11-16');

    final step2NextWeek = planTodoSnooze(
      snoozeCount: 1,
      due: '2026-11-23', // Monday of next week
      today: today,
    );
    expect((step2NextWeek as SnoozeToWeek).weekMonday, '2026-11-23');

    // 3rd snooze (snoozeCount >= 2): ask the user (reject or pick a new date).
    expect(
      planTodoSnooze(snoozeCount: 2, due: '', today: today),
      isA<SnoozeAskUser>(),
    );
    expect(
      planTodoSnooze(snoozeCount: 3, due: '', today: today),
      isA<SnoozeAskUser>(),
    );
  });
}
