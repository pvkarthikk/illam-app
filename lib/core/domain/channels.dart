class StoreChannel {
  const StoreChannel(
    this.id, {
    required this.online,
    this.androidPackage,
    this.website,
  });

  final String id;
  final bool online;
  final String? androidPackage;
  final String? website;
}

const storeChannels = <String, StoreChannel>{
  'zepto': StoreChannel(
    'zepto',
    online: true,
    androidPackage: 'com.zeptoconsumerapp',
    website: 'https://www.zeptonow.com',
  ),
  'blinkit': StoreChannel(
    'blinkit',
    online: true,
    androidPackage: 'com.grofers.customerapp',
    website: 'https://blinkit.com',
  ),
  'instamart': StoreChannel(
    'instamart',
    online: true,
    androidPackage: 'in.swiggy.android',
    website: 'https://www.swiggy.com/instamart',
  ),
  'bigbasket': StoreChannel(
    'bigbasket',
    online: true,
    androidPackage: 'com.bigbasket.mobileapp',
    website: 'https://www.bigbasket.com',
  ),
  'jiomart': StoreChannel(
    'jiomart',
    online: true,
    androidPackage: 'com.jpl.jiomart',
    website: 'https://www.jiomart.com',
  ),
  'dmart': StoreChannel(
    'dmart',
    online: true,
    androidPackage: 'in.dmart',
    website: 'https://www.dmart.in',
  ),
  'amazon': StoreChannel(
    'amazon',
    online: true,
    androidPackage: 'in.amazon.mShop.android.shopping',
    website: 'https://www.amazon.in',
  ),
  'flipkart': StoreChannel(
    'flipkart',
    online: true,
    androidPackage: 'com.flipkart.android',
    website: 'https://www.flipkart.com',
  ),
  'meesho': StoreChannel(
    'meesho',
    online: true,
    androidPackage: 'com.meesho.supply',
    website: 'https://www.meesho.com',
  ),
  'myntra': StoreChannel(
    'myntra',
    online: true,
    androidPackage: 'com.myntra.android',
    website: 'https://www.myntra.com',
  ),
  'offline': StoreChannel('offline', online: false),
};

const allListChannels = <String>[
  'zepto',
  'blinkit',
  'instamart',
  'bigbasket',
  'jiomart',
  'dmart',
  'amazon',
  'flipkart',
  'meesho',
  'myntra',
  'offline',
];

const listChannels = <String, List<String>>{
  'grocery': allListChannels,
  'shopping': allListChannels,
};

const _groceryChannels = <String>{
  'zepto',
  'blinkit',
  'instamart',
  'bigbasket',
  'jiomart',
  'dmart',
};

const _retailChannels = <String>{
  'amazon',
  'flipkart',
  'meesho',
  'myntra',
};

const _groceryItemCategories = <String>{
  'Dairy',
  'Vegetables',
  'Fruits',
  'Staples',
  'Breakfast',
  'Cleaning',
};

/// Resolves the default expense category (`'Groceries'` or `'Shopping'`) for a
/// completed store order or offline store bill.
String defaultExpenseCategoryForChannel(
  String channel, {
  Iterable<String> itemCategories = const <String>[],
}) {
  if (_groceryChannels.contains(channel)) return 'Groceries';
  if (_retailChannels.contains(channel)) return 'Shopping';
  final list = itemCategories.toList();
  if (list.isEmpty) return 'Groceries';
  final groceryCount = list.where(_groceryItemCategories.contains).length;
  return groceryCount * 2 >= list.length ? 'Groceries' : 'Shopping';
}
