import 'package:drift/drift.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/undo.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/domain/item_category.dart';
import 'package:nm_flat/core/domain/item_parse.dart';
import 'package:nm_flat/core/domain/list_groups.dart';
import 'package:nm_flat/core/domain/order_handoff.dart';
import 'package:nm_flat/core/domain/units.dart';
import 'package:nm_flat/core/domain/usual_store.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/util/hash_id.dart';

enum AddKind { added, merged, incompatible }

class AddOutcome {
  const AddOutcome(this.kind, this.name, this.channel, this.qtyText, this.undo);

  final AddKind kind;
  final String name;
  final String channel;
  final String qtyText;
  final UndoToken? undo;
}

class ListsRepo {
  ListsRepo(this.db, this.changes, this.prefs, this.clock);

  final NestDatabase db;
  final ChangeWriter changes;
  final DevicePrefs prefs;
  final Clock clock;

  String get _me => prefs.memberId ?? prefs.deviceId;
  int get _now => clock.nowMs;

  Stream<List<ItemRow>> watchItems(String homeId, String list) =>
      (db.select(db.items)
            ..where(
              (i) => i.homeId.equals(homeId) & i.deleted.equals(false),
            )
            ..orderBy([
              (i) => OrderingTerm.asc(i.createdAt),
              (i) => OrderingTerm.asc(i.id),
            ]))
          .watch();

  Stream<List<ItemRow>> watchOpenItems(String homeId) =>
      (db.select(db.items)
            ..where(
              (i) =>
                  i.homeId.equals(homeId) &
                  i.done.equals(false) &
                  i.deleted.equals(false),
            )
            ..orderBy([
              (i) => OrderingTerm.asc(i.createdAt),
              (i) => OrderingTerm.asc(i.id),
            ]))
          .watch();

  Stream<List<ItemHistoryRow>> watchHistory(String homeId, String list) =>
      (db.select(db.itemHistory)
            ..where(
              (h) =>
                  h.homeId.equals(homeId) &
                  h.deleted.equals(false) &
                  h.lastBoughtAt.isNotNull(),
            )
            ..orderBy([
              (h) => OrderingTerm.desc(h.lastBoughtAt),
              (h) => OrderingTerm.desc(h.updatedAt),
            ]))
          .watch()
          .map((rows) {
            final seen = <String>{};
            final deduped = <ItemHistoryRow>[];
            for (final h in rows) {
              if (seen.add(h.nameKey)) {
                deduped.add(h);
                if (deduped.length >= 40) break;
              }
            }
            return deduped;
          });

  Stream<List<ItemHistoryRow>> watchUsual(String homeId, String list) =>
      (db.select(db.itemHistory)
            ..where(
              (h) =>
                  h.homeId.equals(homeId) &
                  h.deleted.equals(false) &
                  h.usualChannel.isNotNull(),
            )
            ..orderBy([(h) => OrderingTerm.asc(h.updatedAt)]))
          .watch();

  Future<AddOutcome> addItem({
    required String homeId,
    required String list,
    required String text,
    String? pickedChannel,
    String source = 'manual',
  }) async {
    const canonicalList = 'grocery';
    final parsed = parseItem(text);
    final name = parsed.name;
    final nameKey = itemNameKey(name);

    // Only rows that can matter for this one item: the same name among open
    // items across the unified list, and the usual store for the name.
    final openRows =
        await (db.select(db.items)
              ..where(
                (i) =>
                    i.homeId.equals(homeId) &
                    i.nameKey.equals(nameKey) &
                    i.done.equals(false) &
                    i.deleted.equals(false),
              )
              ..orderBy([
                (i) => OrderingTerm.asc(i.createdAt),
                (i) => OrderingTerm.asc(i.id),
              ]))
            .get();

    final usualKeys = {nameKey, ?_digitPrefix(nameKey)};
    final usualRows =
        await (db.select(db.itemHistory)
              ..where(
                (h) =>
                    h.homeId.equals(homeId) &
                    h.deleted.equals(false) &
                    h.usualChannel.isNotNull() &
                    h.nameKey.isIn(usualKeys),
              )
              ..orderBy([(h) => OrderingTerm.asc(h.updatedAt)]))
            .get();

    final usualByKey = <String, String>{
      for (final h in usualRows)
        if (h.usualChannel != null) h.nameKey: h.usualChannel!,
    };

    final snaps = [
      for (final r in openRows)
        ItemSnap(
          id: r.id,
          nameKey: r.nameKey,
          unit: r.unit,
          qtyMilli: r.qtyMilli,
          createdAt: r.createdAt,
        ),
    ];

    final decision = decideAdd(snaps, nameKey, parsed.unit, parsed.qtyMilli);
    switch (decision) {
      case AddNew():
        final channel =
            pickedChannel ??
            usualStore(
              list: canonicalList,
              nameKey: nameKey,
              usualByKey: usualByKey,
              lastChosen: prefs.lastStore(canonicalList),
            ).channel;
        final res = await changes.write('Added $name', (c) {
          final id = c.create('items', {
            'list': canonicalList,
            'name': name,
            'name_key': nameKey,
            'unit': parsed.unit,
            'channel': channel,
            'category': guessCategory(name),
            'source': source,
          });
          c.inc('items', id, 'qty_milli', parsed.qtyMilli);
        });
        return AddOutcome(
          AddKind.added,
          name,
          channel,
          formatQty(parsed.qtyMilli, parsed.unit),
          res.undo,
        );
      case MergeInto(:final group, :final incMilli):
        final survivor = openRows.firstWhere((r) => r.id == group.survivor.id);
        final res = await changes.write('Added ${survivor.name}', (c) {
          c.inc('items', survivor.id, 'qty_milli', incMilli);
        });
        return AddOutcome(
          AddKind.merged,
          survivor.name,
          survivor.channel,
          formatQty(group.totalMilli + incMilli, survivor.unit),
          res.undo,
        );
      case Incompatible(:final group):
        final survivor = openRows.firstWhere((r) => r.id == group.survivor.id);
        return AddOutcome(
          AddKind.incompatible,
          survivor.name,
          survivor.channel,
          formatQty(group.totalMilli, survivor.unit),
          null,
        );
    }
  }

  void _applyRename(ChangeBuilder c, List<String> ids, String newName) {
    final key = itemNameKey(newName);
    for (final id in ids) {
      c.set('items', id, 'name', newName);
      c.set('items', id, 'name_key', key);
    }
  }

  void _applyCategory(ChangeBuilder c, List<String> ids, String cat) {
    for (final id in ids) {
      c.set('items', id, 'category', cat);
    }
  }

  void _applyQtyAndUnit(
    ChangeBuilder c,
    String survivorId,
    int deltaMilli,
    String? newUnit,
  ) {
    if (deltaMilli != 0) {
      c.inc('items', survivorId, 'qty_milli', deltaMilli);
    }
    if (newUnit != null) {
      c.set('items', survivorId, 'unit', newUnit);
    }
  }

  Future<ChangeResult> tickGroup(List<String> ids, bool done) =>
      changes.write('Ticked', (c) {
        final ts = done ? _now : null;
        final by = done ? _me : null;
        for (final id in ids) {
          c.setAll('items', id, {'done': done, 'done_at': ts, 'done_by': by});
        }
      });

  Future<ChangeResult> stepQty(String survivorId, int deltaMilli) =>
      changes.write(
        'Quantity',
        (c) => c.inc('items', survivorId, 'qty_milli', deltaMilli),
      );

  Future<ChangeResult> takeFromGroup(List<String> ids, int milli) async {
    if (ids.isEmpty || milli <= 0) {
      return changes.write('Quantity', (_) {});
    }
    final rows =
        await (db.select(db.items)..where(
              (i) => i.id.isIn(ids) & i.deleted.equals(false),
            ))
            .get();
    final byId = {for (final r in rows) r.id: r};
    final survivor = byId[ids.first];
    if (survivor == null) {
      return changes.write('Quantity', (_) {});
    }

    return changes.write('Quantity', (c) {
      var rest = milli;
      for (var idx = ids.length - 1; idx >= 0 && rest > 0; idx--) {
        final row = byId[ids[idx]];
        if (row == null) continue;
        final heldInSurv = convertMilli(row.qtyMilli, row.unit, survivor.unit);
        if (heldInSurv == null) continue;

        if (idx > 0 && heldInSurv <= rest) {
          c.delete('items', row.id);
          if (heldInSurv > 0) rest -= heldInSurv;
          continue;
        }

        final restInRow = convertMilli(rest, survivor.unit, row.unit);
        if (restInRow == null || restInRow <= 0 || row.qtyMilli <= 0) continue;
        final take = restInRow < row.qtyMilli ? restInRow : row.qtyMilli;
        c.inc('items', row.id, 'qty_milli', -take);
        final takenInSurv = convertMilli(take, row.unit, survivor.unit) ?? 0;
        rest -= takenInSurv;
      }
    });
  }

  Future<ChangeResult> setQtyAndUnit(
    ItemRow survivor,
    int newMilli,
    String newUnit,
  ) => changes.write(
    'Quantity',
    (c) => _applyQtyAndUnit(
      c,
      survivor.id,
      newMilli - survivor.qtyMilli,
      newUnit != survivor.unit ? newUnit : null,
    ),
  );

  Future<ChangeResult> renameGroup(List<String> ids, String newName) =>
      changes.write('Renamed', (c) => _applyRename(c, ids, newName));

  Future<ChangeResult> setCategory(List<String> ids, String cat) =>
      changes.write('Category', (c) => _applyCategory(c, ids, cat));

  Future<ChangeResult> removeGroup(List<String> ids) =>
      changes.write('Removed', (c) {
        for (final id in ids) {
          c.delete('items', id);
        }
      });

  bool _tracksPantry(ItemRow item) =>
      pantryCategories.contains(item.category) || item.source == 'meal';

  Future<ChangeResult> moveGroup(
    List<String> ids,
    String list,
    String nameKey,
    String name,
    String channel,
  ) => changes.write('Moved $name', (c) {
    for (final id in ids) {
      c.set('items', id, 'channel', channel);
    }
    const canonicalList = 'grocery';
    final histId = itemHistoryId(canonicalList, nameKey);
    c.setAll('item_history', histId, {
      'deleted': false,
      'list': canonicalList,
      'name': name,
      'name_key': nameKey,
      'usual_channel': channel,
    });
  });

  Future<({Map<String, ItemHistoryRow> history, Map<String, PantryEntry> pantry})>
  loadClearRows(List<ItemRow> doneItems) async {
    final histIds = <String>{
      for (final item in doneItems) itemHistoryId(item.list, item.nameKey),
    };
    final pantryIds = <String>{
      for (final item in doneItems)
        if (_tracksPantry(item)) sha1Hex(item.nameKey),
    };
    final histRows = histIds.isEmpty
        ? const <ItemHistoryRow>[]
        : await (db.select(
            db.itemHistory,
          )..where((h) => h.id.isIn(histIds))).get();
    final pantryRows = pantryIds.isEmpty
        ? const <PantryEntry>[]
        : await (db.select(
            db.pantry,
          )..where((p) => p.id.isIn(pantryIds))).get();
    return (
      history: {for (final r in histRows) r.id: r},
      pantry: {for (final r in pantryRows) r.id: r},
    );
  }

  void buildClearOps(
    ChangeBuilder c,
    List<ItemRow> doneItems,
    int nowMs, {
    Map<String, ItemHistoryRow> history = const {},
    Map<String, PantryEntry> pantry = const {},
  }) {
    final groups = <String, List<ItemRow>>{};
    for (final item in doneItems) {
      c.delete('items', item.id);
      final histId = itemHistoryId(item.list, item.nameKey);
      (groups[histId] ??= []).add(item);
    }

    for (final entry in groups.entries) {
      final histId = entry.key;
      final items = entry.value;
      final first = items.first;

      var totalMilli = 0;
      int? latestDoneAt;
      String? doneBy;
      for (final item in items) {
        final converted = convertMilli(item.qtyMilli, item.unit, first.unit);
        if (converted != null) totalMilli += converted;
        final itemDoneAt = item.doneAt;
        if (itemDoneAt != null &&
            (latestDoneAt == null || itemDoneAt > latestDoneAt)) {
          latestDoneAt = itemDoneAt;
        }
        doneBy ??= item.doneBy;
      }
      final effectiveDoneAt = latestDoneAt ?? nowMs;
      final effectiveDoneBy = (doneBy != null && doneBy.isNotEmpty)
          ? doneBy
          : _me;

      final storedHist = history[histId];
      c.setAll('item_history', histId, {
        if (storedHist == null || storedHist.deleted != false) 'deleted': false,
        if (storedHist == null || storedHist.list != first.list)
          'list': first.list,
        if (storedHist == null || storedHist.name != first.name)
          'name': first.name,
        if (storedHist == null || storedHist.nameKey != first.nameKey)
          'name_key': first.nameKey,
        if (storedHist == null || storedHist.usualChannel != first.channel)
          'usual_channel': first.channel,
        'last_bought_at': effectiveDoneAt,
        if (storedHist == null || storedHist.lastQtyMilli != totalMilli)
          'last_qty_milli': totalMilli,
        if (storedHist == null || storedHist.lastUnit != first.unit)
          'last_unit': first.unit,
      });
      c.inc('item_history', histId, 'times_bought', 1);

      c.create('completion_logs', {
        'kind': 'shopping',
        'entity_id': first.id,
        'title': first.name,
        'detail': formatQty(totalMilli, first.unit),
        'bucket': first.channel,
        'category': first.category,
        'done_at': effectiveDoneAt,
        'done_date': Dates.dateOfMs(effectiveDoneAt),
        'done_by': effectiveDoneBy,
      });

      if (items.any(_tracksPantry)) {
        final pantryId = sha1Hex(first.nameKey);
        final storedPantry = pantry[pantryId];
        final pantryFields = <String, Object?>{
          if (storedPantry == null || storedPantry.deleted != false)
            'deleted': false,
          if (storedPantry == null || storedPantry.name != first.name)
            'name': first.name,
          if (storedPantry == null || storedPantry.nameKey != first.nameKey)
            'name_key': first.nameKey,
          if (storedPantry == null || storedPantry.inStock != true)
            'in_stock': true,
        };
        if (pantryFields.isNotEmpty) {
          c.setAll('pantry', pantryId, pantryFields);
        }
      }
    }
  }

  Future<(ChangeResult, int)> clearChannel(String list, String channel) async {
    final homeId = prefs.currentHomeId;
    if (homeId == null) {
      return (await changes.write('Cleared', (_) {}), 0);
    }
    final doneItems =
        await (db.select(db.items)..where(
              (i) =>
                  i.homeId.equals(homeId) &
                  i.channel.equals(channel) &
                  i.done.equals(true) &
                  i.deleted.equals(false),
            ))
            .get();
    final rows = await loadClearRows(doneItems);
    final res = await changes.write('Cleared $channel', (c) {
      buildClearOps(
        c,
        doneItems,
        _now,
        history: rows.history,
        pantry: rows.pantry,
      );
    });
    return (res, doneItems.length);
  }

  Future<ChangeResult> saveGroup({
    required ItemGroup group,
    required ItemRow survivor,
    required String name,
    required int qtyMilli,
    required String unit,
    required String category,
    ItemGroup? mergeInto,
  }) => changes.write('Edited $name', (c) {
    if (mergeInto != null) {
      final inc = convertMilli(qtyMilli, unit, mergeInto.survivor.unit) ?? 0;
      if (inc != 0) {
        c.inc('items', mergeInto.survivor.id, 'qty_milli', inc);
      }
      for (final id in group.ids) {
        c.delete('items', id);
      }
      return;
    }

    if (name != survivor.name) {
      _applyRename(c, group.ids, name);
    }
    final unitChanged = unit != survivor.unit ? unit : null;
    final diff = qtyMilli - group.totalMilli;
    final collapse =
        group.ids.length > 1 &&
        (unitChanged != null || survivor.qtyMilli + diff <= 0);
    final delta = collapse ? qtyMilli - survivor.qtyMilli : diff;
    if (delta != 0 || unitChanged != null) {
      _applyQtyAndUnit(c, survivor.id, delta, unitChanged);
    }
    if (collapse) {
      for (final id in group.ids) {
        if (id != survivor.id) c.delete('items', id);
      }
    }
    if (category != survivor.category) {
      _applyCategory(c, group.ids, category);
    }
  });

  Future<ChangeResult> applyHandoff(
    List<HandoffRow> ticked,
    String Function(HandoffLine) noteText,
  ) async {
    final remainderIds = [
      for (final row in ticked)
        if (row.kind == HandoffKind.keepRemainder) row.line.itemId,
    ];
    final remainderRows = remainderIds.isEmpty
        ? const <ItemRow>[]
        : await (db.select(
            db.items,
          )..where((i) => i.id.isIn(remainderIds))).get();
    final remainderById = {for (final r in remainderRows) r.id: r};

    return changes.write('Marked ordered', (c) {
      final now = _now;
      final me = _me;
      for (final row in ticked) {
        final id = row.line.itemId;
        switch (row.kind) {
          case HandoffKind.markDone || HandoffKind.unitChanged:
            c.setAll('items', id, {'done': true, 'done_at': now, 'done_by': me});
          case HandoffKind.keepRemainder:
            c.inc('items', id, 'qty_milli', -row.line.qtyMilli);
            c.set('items', id, 'note', noteText(row.line));
            final existing = remainderById[id];
            c.create('completion_logs', {
              'kind': 'shopping',
              'entity_id': id,
              'title': row.line.name,
              'detail': formatQty(row.line.qtyMilli, row.line.unit),
              'bucket': existing?.channel ?? '',
              'category': existing?.category ?? '',
              'done_at': now,
              'done_date': Dates.dateOfMs(now),
              'done_by': me,
            });
        }
      }
    });
  }
}

/// The part of [nameKey] before its first digit, as `usualStore` looks it up.
String? _digitPrefix(String nameKey) {
  final digitIdx = nameKey.indexOf(RegExp(r'\d'));
  if (digitIdx <= 0) return null;
  final cut = nameKey.substring(0, digitIdx).trim();
  return cut.isEmpty ? null : cut;
}
