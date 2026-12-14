import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';

void main() {
  test('computeCycleSummary returns defaults when no logs exist', () {
    final s = computeCycleSummary(
      records: const [],
      today: '2026-12-14',
      defaultCycleLength: 30,
      defaultPeriodLength: 6,
    );
    expect(s.averageCycleLength, 30);
    expect(s.averagePeriodLength, 6);
    expect(s.currentCycleDay, isNull);
    expect(s.isPeriodActive, isFalse);
    expect(s.currentPhase, CyclePhase.unknown);
    expect(s.nextPeriodDate, isNull);
  });

  test('computeCycleSummary computes averages, phase, fertile window, and next period', () {
    final records = [
      const CycleRecord(
        id: 'c3',
        startDate: '2026-12-01',
        endDate: '2026-12-05', // 5 days
        flow: 'medium',
        painLevel: 2,
      ),
      const CycleRecord(
        id: 'c2',
        startDate: '2026-11-01', // gap to c3 = 30 days
        endDate: '2026-11-04', // 4 days
      ),
      const CycleRecord(
        id: 'c1',
        startDate: '2026-10-04', // gap to c2 = 28 days
        endDate: '2026-10-09', // 6 days
      ),
    ];

    // Average cycle = round((30 + 28) / 2) = 29; average period = round((5 + 4 + 6) / 3) = 5.
    // Next period = 2026-12-01 + 29 = 2026-12-30.
    // Ovulation = 2026-12-30 - 14 = 2026-12-16.
    // Fertile window = 2026-12-11 .. 2026-12-17.
    final mid = computeCycleSummary(records: records, today: '2026-12-14');
    expect(mid.averageCycleLength, 29);
    expect(mid.averagePeriodLength, 5);
    expect(mid.currentCycleDay, 14);
    expect(mid.isPeriodActive, isFalse);
    expect(mid.currentPhase, CyclePhase.fertile);
    expect(mid.nextPeriodDate, '2026-12-30');
    expect(mid.daysUntilNextPeriod, 16);
    expect(mid.predictedOvulationDate, '2026-12-16');
    expect(mid.fertileWindowStart, '2026-12-11');
    expect(mid.fertileWindowEnd, '2026-12-17');
    expect(mid.cycleLengthById, {'c2': 30, 'c1': 28});

    // Period active on 2026-12-03.
    final during = computeCycleSummary(records: records, today: '2026-12-03');
    expect(during.isPeriodActive, isTrue);
    expect(during.currentPeriodDay, 3);
    expect(during.currentPhase, CyclePhase.period);

    // Follicular phase on 2026-12-08.
    final foll = computeCycleSummary(records: records, today: '2026-12-08');
    expect(foll.currentPhase, CyclePhase.follicular);

    // Ovulation day on 2026-12-16.
    final ovu = computeCycleSummary(records: records, today: '2026-12-16');
    expect(ovu.currentPhase, CyclePhase.ovulation);

    // Luteal phase on 2026-12-22.
    final lut = computeCycleSummary(records: records, today: '2026-12-22');
    expect(lut.currentPhase, CyclePhase.luteal);

    // Late period on 2027-01-02 (3 days late).
    final late = computeCycleSummary(records: records, today: '2027-01-02');
    expect(late.daysUntilNextPeriod, -3);
  });

  test('ongoing period without endDate is active within 14 days', () {
    final active = computeCycleSummary(
      records: const [CycleRecord(id: 'c1', startDate: '2026-12-12')],
      today: '2026-12-14',
    );
    expect(active.isPeriodActive, isTrue);
    expect(active.currentPeriodDay, 3);
    expect(active.currentPhase, CyclePhase.period);

    // After 14 days without an end date, it is no longer treated as active.
    final stale = computeCycleSummary(
      records: const [CycleRecord(id: 'c1', startDate: '2026-11-25')],
      today: '2026-12-14',
    );
    expect(stale.isPeriodActive, isFalse);
  });

  test('parameter helpers clamp and normalize cleanly', () {
    expect(clampCycleLength(null), 28);
    expect(clampCycleLength(10), 21);
    expect(clampCycleLength(90), 45);
    expect(clampPeriodLength(null), 5);
    expect(clampPeriodLength(1), 2);
    expect(clampPeriodLength(20), 10);
    expect(normalizeFlow('HEAVY'), 'heavy');
    expect(normalizeFlow('bogus'), 'medium');
    expect(clampPainLevel(-1), 0);
    expect(clampPainLevel(9), 3);
    expect(
      parseCycleSymptoms('cramps, fatigue, invalid, cramps'),
      ['cramps', 'fatigue'],
    );
    expect(encodeCycleSymptoms(['bloating', 'acne', 'bloating']), 'bloating,acne');
    expect(parseTemperatureC('36.6'), 36.6);
    expect(parseTemperatureC('36,75'), 36.75);
    expect(parseTemperatureC('29.0'), isNull);
    expect(parseTemperatureC('45.0'), isNull);
    expect(parseTemperatureC(''), isNull);
  });
}
