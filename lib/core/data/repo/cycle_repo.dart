import 'package:drift/drift.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/undo.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';

class CycleRepo {
  CycleRepo(this.db, this.changes, this.prefs);

  final NestDatabase db;
  final ChangeWriter changes;
  final DevicePrefs prefs;

  String get _me => prefs.memberId ?? prefs.deviceId;

  Stream<List<CycleLogRow>> watchLogs(String homeId, String memberId) =>
      (db.select(db.cycleLogs)
            ..where(
              (c) =>
                  c.homeId.equals(homeId) &
                  c.deleted.equals(false) &
                  (c.memberId.equals(memberId) | c.memberId.equals('')),
            )
            ..orderBy([
              (c) => OrderingTerm.desc(c.startDate),
              (c) => OrderingTerm.desc(c.createdAt),
            ]))
          .watch();

  Future<ChangeResult> createLog({
    required String startDate,
    String? endDate,
    String flow = 'medium',
    int painLevel = 0,
    String mood = '',
    List<String> symptoms = const [],
    double? temperatureC,
    String notes = '',
  }) => changes.write('Cycle log', (c) {
    c.create('cycle_logs', {
      'member_id': _me,
      'start_date': startDate,
      'end_date': (endDate == null || endDate.isEmpty) ? null : endDate,
      'flow': normalizeFlow(flow),
      'pain_level': clampPainLevel(painLevel),
      'mood': mood.trim(),
      'symptoms': encodeCycleSymptoms(symptoms),
      'temperature_c': temperatureC,
      'notes': notes.trim(),
    });
  });

  Future<ChangeResult> updateLog(
    String id, {
    required String startDate,
    String? endDate,
    required String flow,
    required int painLevel,
    required String mood,
    required List<String> symptoms,
    required double? temperatureC,
    required String notes,
  }) => changes.write('Cycle log', (c) {
    c.setAll('cycle_logs', id, {
      'start_date': startDate,
      'end_date': (endDate == null || endDate.isEmpty) ? null : endDate,
      'flow': normalizeFlow(flow),
      'pain_level': clampPainLevel(painLevel),
      'mood': mood.trim(),
      'symptoms': encodeCycleSymptoms(symptoms),
      'temperature_c': temperatureC,
      'notes': notes.trim(),
    });
  });

  Future<ChangeResult> endPeriod(String id, String endDate) =>
      changes.write('End period', (c) {
        c.set('cycle_logs', id, 'end_date', endDate);
      });

  Future<ChangeResult> deleteLog(String id) =>
      changes.write('Cycle log', (c) => c.delete('cycle_logs', id));
}

CycleRecord cycleRecordFromRow(CycleLogRow row) => CycleRecord(
  id: row.id,
  startDate: row.startDate,
  endDate: row.endDate,
  flow: row.flow,
  painLevel: row.painLevel,
  mood: row.mood,
  symptoms: parseCycleSymptoms(row.symptoms),
  temperatureC: row.temperatureC,
  notes: row.notes,
);
