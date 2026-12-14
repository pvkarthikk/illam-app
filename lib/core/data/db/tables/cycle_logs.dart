import 'package:drift/drift.dart';

import 'package:nm_flat/core/data/db/tables/synced_columns.dart';

@DataClassName('CycleLogRow')
@TableIndex(
  name: 'cycle_logs_home_member_start',
  columns: {#homeId, #memberId, #startDate},
)
class CycleLogs extends Table with SyncedColumns {
  TextColumn get memberId => text().withDefault(const Constant(''))();

  /// Period start date (`YYYY-MM-DD`, local time).
  TextColumn get startDate => text().withDefault(const Constant(''))();

  /// Optional period end date (`YYYY-MM-DD`, null while ongoing).
  TextColumn get endDate => text().nullable()();

  /// `'spotting'` | `'light'` | `'medium'` | `'heavy'`
  TextColumn get flow => text().withDefault(const Constant('medium'))();

  /// Cramps / pain severity `0..3` (`0` = none, `3` = severe).
  IntColumn get painLevel => integer().withDefault(const Constant(0))();

  /// Mood key (`''`, `'calm'`, `'happy'`, `'tired'`, `'irritable'`, `'anxious'`, `'low'`).
  TextColumn get mood => text().withDefault(const Constant(''))();

  /// Comma-separated symptom keys.
  TextColumn get symptoms => text().withDefault(const Constant(''))();

  /// Optional basal body temperature in Celsius.
  RealColumn get temperatureC => real().nullable()();

  /// Optional free-text notes.
  TextColumn get notes => text().withDefault(const Constant(''))();
}
