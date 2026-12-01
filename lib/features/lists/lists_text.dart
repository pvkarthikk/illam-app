import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/domain/list_groups.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

String channelName(AppLocalizations l10n, String id) => switch (id) {
  'zepto' => l10n.listsChannelZepto,
  'blinkit' => l10n.listsChannelBlinkit,
  'instamart' => l10n.listsChannelInstamart,
  'bigbasket' => l10n.listsChannelBigbasket,
  'jiomart' => l10n.listsChannelJiomart,
  'dmart' => l10n.listsChannelDmart,
  'amazon' => l10n.listsChannelAmazon,
  'flipkart' => l10n.listsChannelFlipkart,
  'meesho' => l10n.listsChannelMeesho,
  'myntra' => l10n.listsChannelMyntra,
  'offline' => l10n.listsChannelOffline,
  _ => id,
};

String channelEta(AppLocalizations l10n, String id) => switch (id) {
  'zepto' => l10n.listsEtaZepto,
  'blinkit' => l10n.listsEtaBlinkit,
  'instamart' => l10n.listsEtaInstamart,
  'bigbasket' => l10n.listsEtaBigbasket,
  'jiomart' => l10n.listsEtaJiomart,
  'dmart' => l10n.listsEtaDmart,
  'amazon' => l10n.listsEtaAmazon,
  'flipkart' => l10n.listsEtaFlipkart,
  'meesho' => l10n.listsEtaMeesho,
  'myntra' => l10n.listsEtaMyntra,
  'offline' => l10n.listsEtaOffline,
  _ => id,
};

List<ItemSnap> snapsOf(List<ItemRow> rows) => [
  for (final r in rows)
    ItemSnap(
      id: r.id,
      nameKey: r.nameKey,
      unit: r.unit,
      qtyMilli: r.qtyMilli,
      createdAt: r.createdAt,
    ),
];
