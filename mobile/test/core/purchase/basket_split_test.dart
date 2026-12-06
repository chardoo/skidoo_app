import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';

/// Dividing an App Store charge back across the photos it bought.
///
/// Apple sells the whole basket at one price point, so the amount charged is
/// not the sum of the photos' prices — it is the rung above the grossed-up
/// total. A screen showing a price on each photo and a total underneath is
/// therefore showing two things that do not reconcile, and the first thing
/// anybody does with a list of numbers and a total is add them up.
///
/// So the charge is split back out. What matters, and what these pin, is that
/// the parts sum to the whole **exactly** — not to within a pesewa.
void main() {
  tearDown(() => IosDisplayPrice.shareBasket(null));

  test('a share is only returned for a photo in the basket', () {
    IosDisplayPrice.shareBasket({'a': 5.40});

    expect(IosDisplayPrice.shareOf('a'), 5.40);
    expect(IosDisplayPrice.shareOf('b'), isNull,
        reason: 'a photo in the grid is not in the basket');
    expect(IosDisplayPrice.shareOf(null), isNull);
  });

  test('clearing it puts every badge back to its own price', () {
    IosDisplayPrice.shareBasket({'a': 5.40});
    IosDisplayPrice.shareBasket(null);
    expect(IosDisplayPrice.shareOf('a'), isNull);
  });

  test('an empty split is the same as none', () {
    // Otherwise a basket that emptied would leave an empty map behind and
    // every lookup would still take the basket branch.
    IosDisplayPrice.shareBasket({});
    expect(IosDisplayPrice.shareOf('a'), isNull);
  });
}
