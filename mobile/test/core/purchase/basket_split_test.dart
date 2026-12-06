import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/app_store_total.dart';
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

  // ── The arithmetic ────────────────────────────────────────────────────────

  test('the parts sum to the whole, exactly', () {
    // The screenshot's basket: seven photos at GHS 5, charged GHS 50.62.
    final shares = splitCharge(5062, List.filled(7, 500))!;
    expect(shares.reduce((a, b) => a + b), 5062);
  });

  test('and still do when the division is ugly', () {
    // 1/3 each of an amount that does not divide by three. Rounding each
    // share on its own gives 3.34 + 3.34 + 3.34 = 10.02 against a charge of
    // 10.01, and somebody adding up the badges finds the extra pesewa.
    final shares = splitCharge(1001, [100, 100, 100])!;
    expect(shares.reduce((a, b) => a + b), 1001);
    expect(shares, [334, 334, 333]);
  });

  test('over a thousand random baskets, never off by a pesewa', () {
    var seed = 7;
    int next(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
    for (var t = 0; t < 1000; t++) {
      final weights = [for (var i = 0; i < 1 + next(12); i++) 1 + next(50000)];
      final total = 1 + next(200000);
      expect(splitCharge(total, weights)!.reduce((a, b) => a + b), total);
    }
  });

  test('a dearer photo keeps a larger share', () {
    // Split in proportion to what each creator asked, so the order of the
    // badges still reflects the order of the prices.
    final shares = splitCharge(3000, [500, 1000, 1500])!;
    expect(shares, [500, 1000, 1500]);
    expect(shares[2], greaterThan(shares[0]));
  });

  test('nothing to divide, or nothing to divide among, is no split', () {
    expect(splitCharge(0, [500]), isNull);
    expect(splitCharge(1000, []), isNull);
    expect(splitCharge(1000, [0, 0]), isNull,
        reason: 'free photos carry no weight and cannot absorb a charge');
  });
}
