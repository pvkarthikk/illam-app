import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/history_retention.dart';

void main() {
  group('history retention clamping & parsing', () {
    test('clampHistoryRetentionDays defaults and clamps to 1..365', () {
      expect(clampHistoryRetentionDays(null), kDefaultHistoryRetentionDays);
      expect(clampHistoryRetentionDays(0), kMinHistoryRetentionDays);
      expect(clampHistoryRetentionDays(-10), kMinHistoryRetentionDays);
      expect(clampHistoryRetentionDays(1), 1);
      expect(clampHistoryRetentionDays(45), 45);
      expect(clampHistoryRetentionDays(365), 365);
      expect(clampHistoryRetentionDays(500), kMaxHistoryRetentionDays);
    });

    test('parseHistoryRetentionDays parses 1..365 and rejects invalid input', () {
      expect(parseHistoryRetentionDays('1'), 1);
      expect(parseHistoryRetentionDays(' 14 '), 14);
      expect(parseHistoryRetentionDays('365'), 365);
      expect(parseHistoryRetentionDays('0'), isNull);
      expect(parseHistoryRetentionDays('-5'), isNull);
      expect(parseHistoryRetentionDays('366'), isNull);
      expect(parseHistoryRetentionDays('abc'), isNull);
      expect(parseHistoryRetentionDays(''), isNull);
    });
  });

  group('history window cutoffs', () {
    test('1 day starts at local midnight of today', () {
      final now = DateTime(2026, 12, 2, 15, 30);
      final cutoff = historyCutoffMs(now, 1);
      expect(cutoff, DateTime(2026, 12, 2).millisecondsSinceEpoch);
      expect(historyCutoffDate('2026-12-02', 1), '2026-12-02');
      expect(
        isWithinHistoryWindow(
          doneAtMs: DateTime(2026, 12, 2, 0, 0).millisecondsSinceEpoch,
          now: now,
          retentionDays: 1,
        ),
        isTrue,
      );
      expect(
        isWithinHistoryWindow(
          doneAtMs: DateTime(2026, 12, 1, 23, 59, 59).millisecondsSinceEpoch,
          now: now,
          retentionDays: 1,
        ),
        isFalse,
      );
    });

    test('7 days spans today and previous 6 calendar days', () {
      final now = DateTime(2026, 12, 2, 10, 0);
      expect(
        historyCutoffMs(now, 7),
        DateTime(2026, 11, 26).millisecondsSinceEpoch,
      );
      expect(historyCutoffDate('2026-12-02', 7), '2026-11-26');
    });
  });

  group('filtering and grouping history entries', () {
    final entries = [
      HistoryEntry(
        id: '1',
        kind: HistoryEntryKind.todo,
        title: 'Pay electricity bill',
        doneAtMs: DateTime(2026, 12, 2, 9, 0).millisecondsSinceEpoch,
        doneDate: '2026-12-02',
        doneBy: 'm1',
      ),
      HistoryEntry(
        id: '2',
        kind: HistoryEntryKind.routine,
        title: 'Mop kitchen',
        detail: 'Kitchen',
        doneAtMs: DateTime(2026, 12, 2, 14, 0).millisecondsSinceEpoch,
        doneDate: '2026-12-02',
        doneBy: 'm2',
      ),
      HistoryEntry(
        id: '3',
        kind: HistoryEntryKind.shopping,
        title: 'Milk',
        detail: '2 L',
        bucket: 'zepto',
        category: 'Dairy',
        doneAtMs: DateTime(2026, 12, 1, 18, 30).millisecondsSinceEpoch,
        doneDate: '2026-12-01',
        doneBy: 'm1',
      ),
      HistoryEntry(
        id: '4',
        kind: HistoryEntryKind.shopping,
        title: 'Phone charger',
        detail: '1',
        bucket: 'amazon',
        category: 'Electronics',
        doneAtMs: DateTime(2026, 12, 1, 11, 0).millisecondsSinceEpoch,
        doneDate: '2026-12-01',
        doneBy: 'm2',
      ),
    ];

    test('filters by tab, task kind, channel, and search text', () {
      expect(
        filterHistoryEntries(entries, tab: 'tasks').map((e) => e.id),
        ['2', '1'],
      );
      expect(
        filterHistoryEntries(
          entries,
          tab: 'tasks',
          taskKind: HistoryEntryKind.routine,
        ).map((e) => e.id),
        ['2'],
      );
      expect(
        filterHistoryEntries(
          entries,
          tab: 'shopping',
          channel: 'zepto',
        ).map((e) => e.id),
        ['3'],
      );
      expect(
        filterHistoryEntries(entries, query: 'dairy').map((e) => e.id),
        ['3'],
      );
      expect(
        filterHistoryEntries(
          entries,
          query: 'meera',
          extraSearchText: (e) => e.doneBy == 'm2' ? 'Meera' : 'Anand',
        ).map((e) => e.id),
        ['2', '4'],
      );
    });

    test('groups by date newest-first and sorts entries newest-first per day', () {
      final groups = groupHistoryByDate(entries);
      expect(groups.map((g) => g.date), ['2026-12-02', '2026-12-01']);
      expect(groups[0].entries.map((e) => e.id), ['2', '1']);
      expect(groups[1].entries.map((e) => e.id), ['3', '4']);
    });
  });
}
