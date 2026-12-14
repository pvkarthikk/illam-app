import 'package:nm_flat/core/time/dates.dart';

const int kDefaultCycleLengthDays = 28;
const int kMinCycleLengthDays = 21;
const int kMaxCycleLengthDays = 45;

const int kDefaultPeriodLengthDays = 5;
const int kMinPeriodLengthDays = 2;
const int kMaxPeriodLengthDays = 10;

/// Supported flow intensity identifiers stored in `cycle_logs.flow`.
const List<String> kCycleFlowLevels = ['spotting', 'light', 'medium', 'heavy'];

/// Supported mood identifiers stored in `cycle_logs.mood`.
const List<String> kCycleMoods = [
  'calm',
  'happy',
  'tired',
  'irritable',
  'anxious',
  'low',
];

/// Supported symptom identifiers stored comma-separated in `cycle_logs.symptoms`.
const List<String> kCycleSymptoms = [
  'cramps',
  'headache',
  'bloating',
  'fatigue',
  'backache',
  'nausea',
  'acne',
  'cravings',
  'mood_swings',
];

enum CyclePhase { period, follicular, fertile, ovulation, luteal, unknown }

/// Pure domain view of one menstrual cycle log entry.
class CycleRecord {
  const CycleRecord({
    required this.id,
    required this.startDate,
    this.endDate,
    this.flow = 'medium',
    this.painLevel = 0,
    this.mood = '',
    this.symptoms = const [],
    this.temperatureC,
    this.notes = '',
  });

  final String id;
  final String startDate;
  final String? endDate;
  final String flow;
  final int painLevel;
  final String mood;
  final List<String> symptoms;
  final double? temperatureC;
  final String notes;

  /// Inclusive period length in days, or `null` when [endDate] is missing/invalid.
  int? get periodDays {
    final end = endDate;
    if (end == null || end.isEmpty || startDate.isEmpty) return null;
    final diff = Dates.daysBetween(startDate, end);
    if (diff < 0) return null;
    return diff + 1;
  }
}

/// Computed predictions and status derived from logged cycles.
class CycleSummary {
  const CycleSummary({
    required this.averageCycleLength,
    required this.averagePeriodLength,
    required this.lastStartDate,
    required this.isPeriodActive,
    required this.currentCycleDay,
    required this.currentPeriodDay,
    required this.nextPeriodDate,
    required this.daysUntilNextPeriod,
    required this.predictedOvulationDate,
    required this.fertileWindowStart,
    required this.fertileWindowEnd,
    required this.currentPhase,
    required this.loggedCyclesCount,
    required this.cycleLengthById,
  });

  final int averageCycleLength;
  final int averagePeriodLength;
  final String? lastStartDate;
  final bool isPeriodActive;
  final int? currentCycleDay;
  final int? currentPeriodDay;
  final String? nextPeriodDate;
  final int? daysUntilNextPeriod;
  final String? predictedOvulationDate;
  final String? fertileWindowStart;
  final String? fertileWindowEnd;
  final CyclePhase currentPhase;
  final int loggedCyclesCount;

  /// Map of `record.id -> actual days until the next cycle started`.
  final Map<String, int> cycleLengthById;
}

int clampCycleLength(int? days) {
  if (days == null) return kDefaultCycleLengthDays;
  if (days < kMinCycleLengthDays) return kMinCycleLengthDays;
  if (days > kMaxCycleLengthDays) return kMaxCycleLengthDays;
  return days;
}

int clampPeriodLength(int? days) {
  if (days == null) return kDefaultPeriodLengthDays;
  if (days < kMinPeriodLengthDays) return kMinPeriodLengthDays;
  if (days > kMaxPeriodLengthDays) return kMaxPeriodLengthDays;
  return days;
}

String normalizeFlow(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  return kCycleFlowLevels.contains(value) ? value : 'medium';
}

int clampPainLevel(int? level) {
  if (level == null || level < 0) return 0;
  if (level > 3) return 3;
  return level;
}

List<String> parseCycleSymptoms(String raw) {
  if (raw.trim().isEmpty) return const [];
  final seen = <String>{};
  final out = <String>[];
  for (final part in raw.split(',')) {
    final key = part.trim();
    if (key.isNotEmpty && kCycleSymptoms.contains(key) && seen.add(key)) {
      out.add(key);
    }
  }
  return out;
}

String encodeCycleSymptoms(Iterable<String> symptoms) {
  final seen = <String>{};
  final out = <String>[];
  for (final s in symptoms) {
    final key = s.trim();
    if (kCycleSymptoms.contains(key) && seen.add(key)) {
      out.add(key);
    }
  }
  return out.join(',');
}

/// Parses an optional basal body temperature string in °C (`34.0`..`42.0`).
double? parseTemperatureC(String raw) {
  final trimmed = raw.trim().replaceAll(',', '.');
  if (trimmed.isEmpty) return null;
  final val = double.tryParse(trimmed);
  if (val == null || val < 34.0 || val > 42.0) return null;
  return double.parse(val.toStringAsFixed(2));
}

/// Computes current cycle day, phase, averages, and upcoming dates from [records].
CycleSummary computeCycleSummary({
  required List<CycleRecord> records,
  required String today,
  int defaultCycleLength = kDefaultCycleLengthDays,
  int defaultPeriodLength = kDefaultPeriodLengthDays,
}) {
  final fallbackCycle = clampCycleLength(defaultCycleLength);
  final fallbackPeriod = clampPeriodLength(defaultPeriodLength);

  final valid = [
    for (final r in records)
      if (r.startDate.length == 10) r,
  ]..sort((a, b) => b.startDate.compareTo(a.startDate)); // newest first

  if (valid.isEmpty) {
    return CycleSummary(
      averageCycleLength: fallbackCycle,
      averagePeriodLength: fallbackPeriod,
      lastStartDate: null,
      isPeriodActive: false,
      currentCycleDay: null,
      currentPeriodDay: null,
      nextPeriodDate: null,
      daysUntilNextPeriod: null,
      predictedOvulationDate: null,
      fertileWindowStart: null,
      fertileWindowEnd: null,
      currentPhase: CyclePhase.unknown,
      loggedCyclesCount: 0,
      cycleLengthById: const {},
    );
  }

  // Compute actual cycle lengths between consecutive starts (newest first).
  final cycleLengthById = <String, int>{};
  final sampleCycles = <int>[];
  for (var i = 0; i < valid.length - 1; i++) {
    final newer = valid[i];
    final older = valid[i + 1];
    final gap = Dates.daysBetween(older.startDate, newer.startDate);
    if (gap > 0) {
      cycleLengthById[older.id] = gap;
      if (gap >= 15 && gap <= 60 && sampleCycles.length < 6) {
        sampleCycles.add(gap);
      }
    }
  }

  final avgCycle = sampleCycles.isEmpty
      ? fallbackCycle
      : (sampleCycles.reduce((a, b) => a + b) / sampleCycles.length).round();

  final samplePeriods = <int>[];
  for (final r in valid) {
    final days = r.periodDays;
    if (days != null && days >= 1 && days <= 14 && samplePeriods.length < 6) {
      samplePeriods.add(days);
    }
  }
  final avgPeriod = samplePeriods.isEmpty
      ? fallbackPeriod
      : (samplePeriods.reduce((a, b) => a + b) / samplePeriods.length).round();

  final latest = valid.first;
  final daysSinceStart = Dates.daysBetween(latest.startDate, today);
  final int? currentCycleDay = daysSinceStart >= 0 ? daysSinceStart + 1 : null;

  bool isPeriodActive = false;
  int? currentPeriodDay;
  if (daysSinceStart >= 0) {
    final end = latest.endDate;
    if (end != null && end.isNotEmpty) {
      if (Dates.daysBetween(today, end) >= 0) {
        isPeriodActive = true;
        currentPeriodDay = daysSinceStart + 1;
      }
    } else if (daysSinceStart < 14) {
      // Ongoing period with no end date set yet (capped at 14 days so forgotten
      // open logs don't stay "active" indefinitely).
      isPeriodActive = true;
      currentPeriodDay = daysSinceStart + 1;
    }
  }

  final nextPeriodDate = Dates.addDays(latest.startDate, avgCycle);
  final daysUntilNext = Dates.daysBetween(today, nextPeriodDate);
  final ovulationDate = Dates.addDays(nextPeriodDate, -14);
  final fertileStart = Dates.addDays(ovulationDate, -5);
  final fertileEnd = Dates.addDays(ovulationDate, 1);

  final CyclePhase phase;
  if (isPeriodActive) {
    phase = CyclePhase.period;
  } else if (daysSinceStart < 0) {
    phase = CyclePhase.unknown;
  } else if (today == ovulationDate) {
    phase = CyclePhase.ovulation;
  } else if (Dates.daysBetween(fertileStart, today) >= 0 &&
      Dates.daysBetween(today, fertileEnd) >= 0) {
    phase = CyclePhase.fertile;
  } else if (Dates.daysBetween(today, fertileStart) > 0) {
    phase = CyclePhase.follicular;
  } else {
    phase = CyclePhase.luteal;
  }

  return CycleSummary(
    averageCycleLength: avgCycle,
    averagePeriodLength: avgPeriod,
    lastStartDate: latest.startDate,
    isPeriodActive: isPeriodActive,
    currentCycleDay: currentCycleDay,
    currentPeriodDay: currentPeriodDay,
    nextPeriodDate: nextPeriodDate,
    daysUntilNextPeriod: daysUntilNext,
    predictedOvulationDate: ovulationDate,
    fertileWindowStart: fertileStart,
    fertileWindowEnd: fertileEnd,
    currentPhase: phase,
    loggedCyclesCount: valid.length,
    cycleLengthById: Map.unmodifiable(cycleLengthById),
  );
}
