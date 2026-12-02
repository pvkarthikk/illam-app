import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/domain/history_retention.dart';
import 'package:nm_flat/core/domain/item_parse.dart';
import 'package:nm_flat/core/domain/units.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';

/// Unified, de-duplicated activity history within the configured retention window.
final historyEntriesProvider = Provider<AsyncValue<List<HistoryEntry>>>((ref) {
  final logsAsync = ref.watch(completionLogsProvider);
  final doneTodosAsync = ref.watch(doneTodosProvider);
  final doneItemsAsync = ref.watch(doneShoppingItemsProvider);
  final routinesAsync = ref.watch(routinesProvider);
  final boughtHistAsync = ref.watch(boughtHistoryFallbackProvider);
  final today = ref.watch(todayDateProvider);
  final retentionDays = ref.watch(historyRetentionDaysProvider);
  final cutoffMs = ref.watch(historyCutoffMsProvider);
  final cutoffDate = historyCutoffDate(today, retentionDays);

  for (final a in <AsyncValue<Object?>>[
    logsAsync,
    doneTodosAsync,
    doneItemsAsync,
  ]) {
    if (a case AsyncError(:final error, :final stackTrace)) {
      return AsyncError(error, stackTrace);
    }
  }
  if (logsAsync is AsyncLoading &&
      doneTodosAsync is AsyncLoading &&
      doneItemsAsync is AsyncLoading) {
    return const AsyncLoading();
  }

  final logs = logsAsync.value ?? const <CompletionLogRow>[];
  final doneTodos = doneTodosAsync.value ?? const <TodoRow>[];
  final doneItems = doneItemsAsync.value ?? const <ItemRow>[];
  final routines = routinesAsync.value ?? const <RoutineRow>[];
  final boughtHist = boughtHistAsync.value ?? const <ItemHistoryRow>[];

  final entries = <HistoryEntry>[];
  final loggedRoutineKeys = <String>{};
  final loggedShoppingKeys = <String>{};

  // 1. Done to-dos within the retention window.
  for (final t in doneTodos) {
    final ts = t.doneAt ?? t.updatedAt;
    if (ts < cutoffMs) continue;
    final doneDate = Dates.dateOfMs(ts);
    entries.add(
      HistoryEntry(
        id: 'todo:${t.id}',
        kind: HistoryEntryKind.todo,
        title: t.title,
        detail: t.due,
        bucket: t.assignee,
        doneAtMs: ts,
        doneDate: doneDate,
        doneBy: t.doneBy,
      ),
    );
  }

  // 2. Completion logs (routines + cleared/partial-ordered shopping items).
  for (final l in logs) {
    if (l.doneAt < cutoffMs) continue;
    final doneDate = l.doneDate.isNotEmpty
        ? l.doneDate
        : Dates.dateOfMs(l.doneAt);
    final kind = switch (l.kind) {
      'routine' => HistoryEntryKind.routine,
      'shopping' => HistoryEntryKind.shopping,
      _ => HistoryEntryKind.todo,
    };
    if (kind == HistoryEntryKind.routine) {
      loggedRoutineKeys.add('${l.entityId}|$doneDate');
    } else if (kind == HistoryEntryKind.shopping) {
      loggedShoppingKeys.add('${itemNameKey(l.title)}|$doneDate');
    }
    entries.add(
      HistoryEntry(
        id: 'log:${l.id}',
        kind: kind,
        title: l.title,
        detail: l.detail,
        bucket: l.bucket,
        category: l.category,
        doneAtMs: l.doneAt,
        doneDate: doneDate,
        doneBy: l.doneBy,
      ),
    );
  }

  // 3. Currently ticked-done shopping items not yet cleared from the list.
  // Group identical items in the same channel and day so quantities sum cleanly.
  final liveGroups = <String, List<ItemRow>>{};
  for (final item in doneItems) {
    final ts = item.doneAt ?? item.updatedAt;
    if (ts < cutoffMs) continue;
    final date = Dates.dateOfMs(ts);
    final key = '${item.channel}|${item.nameKey}|$date';
    (liveGroups[key] ??= []).add(item);
  }
  for (final entry in liveGroups.entries) {
    final group = entry.value;
    final first = group.first;
    var totalMilli = 0;
    var latestTs = first.doneAt ?? first.updatedAt;
    String? doneBy;
    for (final item in group) {
      final converted = convertMilli(item.qtyMilli, item.unit, first.unit);
      if (converted != null) totalMilli += converted;
      final ts = item.doneAt ?? item.updatedAt;
      if (ts > latestTs) latestTs = ts;
      doneBy ??= item.doneBy;
    }
    final date = Dates.dateOfMs(latestTs);
    loggedShoppingKeys.add('${first.nameKey}|$date');
    entries.add(
      HistoryEntry(
        id: 'item:${first.id}',
        kind: HistoryEntryKind.shopping,
        title: first.name,
        detail: totalMilli > 0 ? formatQty(totalMilli, first.unit) : '',
        bucket: first.channel,
        category: first.category,
        doneAtMs: latestTs,
        doneDate: date,
        doneBy: doneBy,
        isPendingClear: true,
      ),
    );
  }

  // 4. Pre-upgrade fallback for routines that already have lastDone in window.
  for (final r in routines) {
    if (r.lastDone.isEmpty) continue;
    if (r.lastDone.compareTo(cutoffDate) < 0) continue;
    if (loggedRoutineKeys.contains('${r.id}|${r.lastDone}')) continue;
    entries.add(
      HistoryEntry(
        id: 'routine-last:${r.id}:${r.lastDone}',
        kind: HistoryEntryKind.routine,
        title: r.name,
        detail: r.room,
        bucket: r.assignee,
        doneAtMs: Dates.msAt(r.lastDone, 0),
        doneDate: r.lastDone,
        doneBy: r.lastDoneBy,
        hasExactTime: false,
      ),
    );
  }

  // 5. Pre-upgrade fallback for item_history rows cleared before v17.
  for (final h in boughtHist) {
    final boughtAt = h.lastBoughtAt;
    if (boughtAt == null || boughtAt < cutoffMs) continue;
    final date = Dates.dateOfMs(boughtAt);
    if (loggedShoppingKeys.contains('${h.nameKey}|$date')) continue;
    final qty = h.lastQtyMilli;
    final detail = (qty != null && qty > 0)
        ? formatQty(qty, h.lastUnit ?? '')
        : '';
    entries.add(
      HistoryEntry(
        id: 'hist:${h.id}',
        kind: HistoryEntryKind.shopping,
        title: h.name,
        detail: detail,
        bucket: h.usualChannel ?? '',
        doneAtMs: boughtAt,
        doneDate: date,
      ),
    );
  }

  return AsyncData(entries);
});
