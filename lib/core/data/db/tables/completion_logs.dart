import 'package:drift/drift.dart';

import 'package:nm_flat/core/data/db/tables/synced_columns.dart';

@DataClassName('CompletionLogRow')
@TableIndex(
  name: 'completion_logs_home_kind_at',
  columns: {#homeId, #deleted, #kind, #doneAt},
)
@TableIndex(
  name: 'completion_logs_home_at',
  columns: {#homeId, #deleted, #doneAt},
)
class CompletionLogs extends Table with SyncedColumns {
  /// `'todo'` | `'routine'` | `'shopping'`
  TextColumn get kind => text().withDefault(const Constant('todo'))();
  TextColumn get entityId => text().withDefault(const Constant(''))();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get detail => text().withDefault(const Constant(''))();
  TextColumn get bucket => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  IntColumn get doneAt => integer().withDefault(const Constant(0))();
  TextColumn get doneDate => text().withDefault(const Constant(''))();
  TextColumn get doneBy => text().nullable()();
}
