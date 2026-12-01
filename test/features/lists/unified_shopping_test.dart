import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/data/ops/change_writer.dart';
import 'package:nm_flat/core/data/ops/collection_registry.dart';
import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/data/repo/lists_repo.dart';
import 'package:nm_flat/core/data/secure/secure_store.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/channels.dart';
import 'package:nm_flat/core/domain/list_groups.dart';
import 'package:nm_flat/core/nav/routes.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/time/hlc.dart';
import 'package:nm_flat/core/util/hash_id.dart';
import 'package:nm_flat/features/lists/item_sheet.dart';
import 'package:nm_flat/features/lists/lists_screen.dart';
import 'package:nm_flat/features/quickadd/quick_add_sheet.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<({
  NestDatabase db,
  DevicePrefs prefs,
  ChangeWriter changes,
  ListsRepo lists,
})> _seedListEnv(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final db = NestDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final prefs = await DevicePrefs.inMemory();
  await prefs.setCurrentHomeId('NM-SHOP1');
  await prefs.setMemberId('mem-1');
  final clock = FixedClock(DateTime(2026, 12, 1, 9, 0));
  final changes = ChangeWriter(
    db,
    CollectionRegistry.build(db),
    HlcClock(clock, prefs),
    prefs,
  );
  await changes.write('Seed home', (c) {
    c.create('homes', {'name': 'Home'}, id: 'NM-SHOP1');
    c.create('members', {
      'full_name': 'Karthik',
      'first_name': 'Karthik',
      'role': 'admin',
      'status': 'active',
      'color': '#23503A',
    }, id: 'mem-1');
  }, homeId: 'NM-SHOP1');

  return (
    db: db,
    prefs: prefs,
    changes: changes,
    lists: ListsRepo(db, changes, prefs, clock),
  );
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('defaultExpenseCategoryForChannel classifies online & offline channels', () {
    for (final ch in const [
      'zepto',
      'blinkit',
      'instamart',
      'bigbasket',
      'jiomart',
      'dmart',
    ]) {
      expect(defaultExpenseCategoryForChannel(ch), 'Groceries');
    }
    for (final ch in const ['amazon', 'flipkart', 'meesho', 'myntra']) {
      expect(defaultExpenseCategoryForChannel(ch), 'Shopping');
    }
    expect(
      defaultExpenseCategoryForChannel(
        'offline',
        itemCategories: const ['Dairy', 'Vegetables'],
      ),
      'Groceries',
    );
    expect(
      defaultExpenseCategoryForChannel(
        'offline',
        itemCategories: const ['Electronics', 'Kids'],
      ),
      'Shopping',
    );
    expect(defaultExpenseCategoryForChannel('offline'), 'Groceries');
  });

  test('ListsRepo.clearChannel clears legacy grocery+shopping rows & tracks only pantry categories', () async {
    final db = NestDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final prefs = await DevicePrefs.inMemory();
    await prefs.setCurrentHomeId('home1');
    await prefs.setMemberId('mem-1');
    final clock = FixedClock(DateTime(2026, 12, 1, 9, 0));
    final changes = ChangeWriter(
      db,
      CollectionRegistry.build(db),
      HlcClock(clock, prefs),
      prefs,
    );
    final lists = ListsRepo(db, changes, prefs, clock);

    await changes.write('Seed mixed Amazon items', (c) {
      c.create('items', {
        'list': 'grocery',
        'name': 'Olive oil',
        'name_key': 'olive oil',
        'unit': 'L',
        'channel': 'amazon',
        'category': 'Staples',
        'done': true,
      });
      c.create('items', {
        'list': 'shopping',
        'name': 'Phone charger',
        'name_key': 'phone charger',
        'unit': '',
        'channel': 'amazon',
        'category': 'Electronics',
        'done': true,
      });
    });

    final (_, count) = await lists.clearChannel('grocery', 'amazon');
    expect(count, 2);

    final remaining = await (db.select(
      db.items,
    )..where((i) => i.deleted.equals(false))).get();
    expect(remaining, isEmpty);

    final pantryRows = await (db.select(
      db.pantry,
    )..where((p) => p.deleted.equals(false))).get();
    expect(pantryRows.map((p) => p.id), [sha1Hex('olive oil')]);
  });

  testWidgets('ListsScreen merges legacy grocery + shopping rows into Shopping with 11 stores & 3 QuickAdd chips', (
    tester,
  ) async {
    final env = await _seedListEnv(tester);
    await env.changes.write('Seed legacy items', (c) {
      final milkId = c.create('items', {
        'list': 'grocery',
        'name': 'Milk',
        'name_key': 'milk',
        'unit': 'L',
        'channel': 'zepto',
        'category': 'Dairy',
      });
      c.inc('items', milkId, 'qty_milli', 1000);
      final oliveId = c.create('items', {
        'list': 'grocery',
        'name': 'Olive oil',
        'name_key': 'olive oil',
        'unit': 'L',
        'channel': 'amazon',
        'category': 'Staples',
      });
      c.inc('items', oliveId, 'qty_milli', 1000);
      final chargerId = c.create('items', {
        'list': 'shopping',
        'name': 'Phone charger',
        'name_key': 'phone charger',
        'unit': '',
        'channel': 'amazon',
        'category': 'Electronics',
      });
      c.inc('items', chargerId, 'qty_milli', 1000);
      c.create('items', {
        'list': 'shopping',
        'name': 'Kurta',
        'name_key': 'kurta',
        'unit': '',
        'channel': 'myntra',
        'category': 'Kids',
      });
    });

    final router = GoRouter(
      initialLocation: Routes.lists,
      routes: [
        GoRoute(path: Routes.lists, builder: (_, _) => const ListsScreen()),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(env.db),
          prefsProvider.overrideWithValue(env.prefs),
          secureStoreProvider.overrideWithValue(MemorySecureStore()),
          changesProvider.overrideWithValue(env.changes),
        ],
        child: MaterialApp.router(
          theme: NestTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('Grocery'), findsNothing);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Olive oil'), findsOneWidget);
    expect(find.text('Phone charger'), findsOneWidget);
    expect(find.text('Kurta'), findsOneWidget);
    expect(find.text('Myntra'), findsWidgets);

    // Open store picker -> all 10 online apps + Offline available.
    await tester.tap(find.text('Zepto').first);
    await tester.pumpAndSettle();
    expect(find.text('Swiggy Instamart'), findsOneWidget);
    expect(find.text('JioMart'), findsOneWidget);
    expect(find.text('DMart Ready'), findsOneWidget);
    expect(find.text('Myntra'), findsWidgets);
    expect(find.text('Offline'), findsOneWidget);
    Navigator.of(tester.element(find.text('Swiggy Instamart'))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('QuickAddSheet renders 3 unified chips (Shopping, To-do, Spend)', (
    tester,
  ) async {
    final env = await _seedListEnv(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(env.db),
          prefsProvider.overrideWithValue(env.prefs),
          secureStoreProvider.overrideWithValue(MemorySecureStore()),
          changesProvider.overrideWithValue(env.changes),
        ],
        child: MaterialApp(
          theme: NestTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showQuickAdd(context, ref, origin: 1),
                  child: const Text('QuickAdd'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('QuickAdd'));
    await tester.pumpAndSettle();
    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('To-do'), findsOneWidget);
    expect(find.text('Spend'), findsOneWidget);
    expect(find.text('Grocery'), findsNothing);
  });

  testWidgets('ItemSheet shows unified Move to store chips without overflow', (
    tester,
  ) async {
    final env = await _seedListEnv(tester);
    late String rowId;
    await env.changes.write('Seed one item', (c) {
      rowId = c.create('items', {
        'list': 'grocery',
        'name': 'Detergent',
        'name_key': 'detergent',
        'unit': 'kg',
        'channel': 'zepto',
        'category': 'Cleaning',
      });
    });

    final row = await (env.db.select(
      env.db.items,
    )..where((i) => i.id.equals(rowId))).getSingle();
    final group = ItemGroup(
      survivor: ItemSnap(
        id: row.id,
        nameKey: row.nameKey,
        unit: row.unit,
        qtyMilli: row.qtyMilli,
        createdAt: row.createdAt,
      ),
      ids: [row.id],
      totalMilli: row.qtyMilli,
      checkQty: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(env.db),
          prefsProvider.overrideWithValue(env.prefs),
          secureStoreProvider.overrideWithValue(MemorySecureStore()),
          changesProvider.overrideWithValue(env.changes),
        ],
        child: MaterialApp(
          theme: NestTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ItemSheet(group: group, survivor: row),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Swiggy Instamart'), findsOneWidget);
    expect(find.text('JioMart'), findsOneWidget);
    expect(find.text('DMart Ready'), findsOneWidget);
    expect(find.text('Myntra'), findsOneWidget);
    expect(find.text('Kids'), findsOneWidget);
  });
}
