import 'package:nm_flat/core/time/dates.dart';

const int kDefaultHistoryRetentionDays = 30;
const int kMinHistoryRetentionDays = 1;
const int kMaxHistoryRetentionDays = 365;
const List<int> kHistoryRetentionPresets = [7, 14, 30, 60, 90, 180, 365];

int clampHistoryRetentionDays(int? days) {
  if (days == null) return kDefaultHistoryRetentionDays;
  if (days < kMinHistoryRetentionDays) return kMinHistoryRetentionDays;
  if (days > kMaxHistoryRetentionDays) return kMaxHistoryRetentionDays;
  return days;
}

int? parseHistoryRetentionDays(String raw) {
  final parsed = int.tryParse(raw.trim());
  if (parsed == null) return null;
  if (parsed < kMinHistoryRetentionDays || parsed > kMaxHistoryRetentionDays) {
    return null;
  }
  return parsed;
}

/// Inclusive local-midnight cutoff timestamp (epoch ms) for [retentionDays].
///
/// For example, `retentionDays == 1` starts at local midnight of [now]'s day
/// (today only); `retentionDays == 7` covers today and the previous 6 calendar
/// days.
int historyCutoffMs(DateTime now, int retentionDays) {
  final days = clampHistoryRetentionDays(retentionDays);
  return DateTime(now.year, now.month, now.day - (days - 1))
      .millisecondsSinceEpoch;
}

/// Inclusive `YYYY-MM-DD` start date for [retentionDays] ending on [todayIso].
String historyCutoffDate(String todayIso, int retentionDays) {
  final days = clampHistoryRetentionDays(retentionDays);
  return Dates.addDays(todayIso, -(days - 1));
}

bool isWithinHistoryWindow({
  required int doneAtMs,
  required DateTime now,
  required int retentionDays,
}) => doneAtMs >= historyCutoffMs(now, retentionDays);

enum HistoryEntryKind { todo, routine, shopping }

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.doneAtMs,
    required this.doneDate,
    this.detail = '',
    this.bucket = '',
    this.category = '',
    this.doneBy,
    this.hasExactTime = true,
    this.isPendingClear = false,
  });

  final String id;
  final HistoryEntryKind kind;
  final String title;
  final String detail;
  final String bucket;
  final String category;
  final int doneAtMs;
  final String doneDate;
  final String? doneBy;
  final bool hasExactTime;
  final bool isPendingClear;

  bool get isTask =>
      kind == HistoryEntryKind.todo || kind == HistoryEntryKind.routine;
  bool get isShopping => kind == HistoryEntryKind.shopping;
}

class HistoryDayGroup {
  const HistoryDayGroup({required this.date, required this.entries});

  final String date;
  final List<HistoryEntry> entries;
}

List<HistoryEntry> filterHistoryEntries(
  List<HistoryEntry> entries, {
  String tab = 'all',
  HistoryEntryKind? taskKind,
  String? channel,
  String query = '',
  String Function(HistoryEntry entry)? extraSearchText,
}) {
  final q = query.trim().toLowerCase();
  final out = <HistoryEntry>[];
  for (final e in entries) {
    if (tab == 'tasks' && !e.isTask) continue;
    if (tab == 'shopping' && !e.isShopping) continue;
    if (tab == 'tasks' && taskKind != null && e.kind != taskKind) continue;
    if (tab == 'shopping' && channel != null && e.bucket != channel) continue;
    if (q.isNotEmpty) {
      final extra = extraSearchText?.call(e).toLowerCase() ?? '';
      final matches =
          e.title.toLowerCase().contains(q) ||
          e.detail.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          e.bucket.toLowerCase().contains(q) ||
          extra.contains(q);
      if (!matches) continue;
    }
    out.add(e);
  }
  out.sort(_compareHistoryEntries);
  return out;
}

List<HistoryDayGroup> groupHistoryByDate(List<HistoryEntry> entries) {
  if (entries.isEmpty) return const [];
  final sorted = [...entries]..sort(_compareHistoryEntries);
  final byDate = <String, List<HistoryEntry>>{};
  for (final e in sorted) {
    (byDate[e.doneDate] ??= []).add(e);
  }
  final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in dates) HistoryDayGroup(date: d, entries: byDate[d]!),
  ];
}

int _compareHistoryEntries(HistoryEntry a, HistoryEntry b) {
  final byDate = b.doneDate.compareTo(a.doneDate);
  if (byDate != 0) return byDate;
  final byTime = b.doneAtMs.compareTo(a.doneAtMs);
  if (byTime != 0) return byTime;
  return a.title.toLowerCase().compareTo(b.title.toLowerCase());
}
