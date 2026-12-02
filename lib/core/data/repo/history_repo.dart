import 'package:drift/drift.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/time/clock.dart';

class HistoryRepo {
  HistoryRepo(this.db, this.changes, this.prefs, this.clock);

  final NestDatabase db;
  final ChangeWriter changes;
  final DevicePrefs prefs;
  final Clock clock;

  Stream<List<CompletionLogRow>> watchCompletionLogs(
    String homeId, {
    required int sinceMs,
  }) =>
      (db.select(db.completionLogs)
            ..where(
              (l) =>
                  l.homeId.equals(homeId) &
                  l.deleted.equals(false) &
                  l.doneAt.isBiggerOrEqualValue(sinceMs),
            )
            ..orderBy([(l) => OrderingTerm.desc(l.doneAt)]))
          .watch();

  Stream<List<ItemRow>> watchDoneItemsSince(
    String homeId, {
    required int sinceMs,
  }) =>
      (db.select(db.items)
            ..where(
              (i) =>
                  i.homeId.equals(homeId) &
                  i.deleted.equals(false) &
                  i.done.equals(true) &
                  i.doneAt.isBiggerOrEqualValue(sinceMs),
            )
            ..orderBy([(i) => OrderingTerm.desc(i.doneAt)]))
          .watch();

  Stream<List<ItemHistoryRow>> watchBoughtHistorySince(
    String homeId, {
    required int sinceMs,
  }) =>
      (db.select(db.itemHistory)
            ..where(
              (h) =>
                  h.homeId.equals(homeId) &
                  h.deleted.equals(false) &
                  h.lastBoughtAt.isBiggerOrEqualValue(sinceMs),
            )
            ..orderBy([(h) => OrderingTerm.desc(h.lastBoughtAt)]))
          .watch();

  /// Soft-deletes completion logs and completed to-dos older than [cutoffMs].
  ///
  /// Never touches open to-dos, routines, open shopping items, or
  /// `item_history` (which powers Buy Again and usual-store learning).
  Future<int> pruneOlderThan(String homeId, int cutoffMs) async {
    final oldLogs =
        await (db.select(db.completionLogs)..where(
              (l) =>
                  l.homeId.equals(homeId) &
                  l.deleted.equals(false) &
                  l.doneAt.isSmallerThanValue(cutoffMs),
            ))
            .get();

    final oldTodos =
        await (db.select(db.todos)..where(
              (t) =>
                  t.homeId.equals(homeId) &
                  t.deleted.equals(false) &
                  t.done.equals(true) &
                  t.doneAt.isNotNull() &
                  t.doneAt.isSmallerThanValue(cutoffMs),
            ))
            .get();

    final total = oldLogs.length + oldTodos.length;
    if (total == 0) return 0;

    await changes.write('Pruned old history', (c) {
      for (final log in oldLogs) {
        c.delete('completion_logs', log.id);
      }
      for (final todo in oldTodos) {
        c.delete('todos', todo.id);
      }
    }, homeId: homeId);
    return total;
  }
}
