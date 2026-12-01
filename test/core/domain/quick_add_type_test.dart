import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/quick_add_type.dart';

void main() {
  test('detectQuickAddType routes spends, todos, and unified shopping', () {
    expect(detectQuickAddType('2 kg onions'), QaType.shopping);
    expect(detectQuickAddType('450 swiggy'), QaType.spend);
    expect(detectQuickAddType('Rs 300 milkman'), QaType.spend);
    expect(detectQuickAddType('Pay water bill tomorrow for Priya'), QaType.todo);
    expect(detectQuickAddType('₹450 Swiggy'), QaType.spend);
    expect(detectQuickAddType('phone charger'), QaType.shopping);
    expect(detectQuickAddType('milk 1L'), QaType.shopping);
    expect(detectQuickAddType('paid 1200 electricity bill'), QaType.spend);
    expect(detectQuickAddType('bread x2'), QaType.shopping);
    expect(detectQuickAddType('Call plumber'), QaType.todo);
  });
}
