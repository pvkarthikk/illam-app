import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/usual_store.dart';

void main() {
  test('usualStore resolves learned stores, digit prefixes, and fallbacks', () {
    final c1 = usualStore(
      list: 'grocery',
      nameKey: 'eggs',
      usualByKey: const {'eggs': 'zepto'},
    );
    expect(c1.channel, 'zepto');
    expect(c1.learned, isTrue);

    final c2 = usualStore(
      list: 'grocery',
      nameKey: 'atta 5kg',
      usualByKey: const {'atta': 'bigbasket'},
    );
    expect(c2.channel, 'bigbasket');
    expect(c2.learned, isTrue);

    final c3 = usualStore(
      list: 'shopping',
      nameKey: 'usb hub',
      usualByKey: const {'charger': 'amazon'},
      lastChosen: 'flipkart',
    );
    expect(c3.channel, 'flipkart');
    expect(c3.learned, isFalse);

    final c4 = usualStore(
      list: 'grocery',
      nameKey: 'bedsheet',
      usualByKey: const {'bedsheet': 'meesho'},
    );
    expect(c4.channel, 'meesho');
    expect(c4.learned, isTrue);

    final c5 = usualStore(
      list: 'grocery',
      nameKey: 'dishwash liquid',
      usualByKey: const {'dishwash liquid': 'zepto'},
    );
    expect(c5.channel, 'zepto');
    expect(c5.learned, isTrue);

    final c6 = usualStore(
      list: 'grocery',
      nameKey: 'kurta',
      usualByKey: const {'kurta': 'myntra'},
    );
    expect(c6.channel, 'myntra');
    expect(c6.learned, isTrue);

    final c7 = usualStore(
      list: 'grocery',
      nameKey: 'rice',
      usualByKey: const {'rice': 'dmart'},
      lastChosen: 'instamart',
    );
    expect(c7.channel, 'dmart');
    expect(c7.learned, isTrue);

    final c8 = usualStore(
      list: 'grocery',
      nameKey: 'mystery item',
      usualByKey: const {'mystery item': 'unknown_store'},
      lastChosen: 'jiomart',
    );
    expect(c8.channel, 'jiomart');
    expect(c8.learned, isFalse);
  });
}
