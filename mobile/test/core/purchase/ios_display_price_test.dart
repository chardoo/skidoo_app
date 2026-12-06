import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';

/// What a price on a photograph reads as, once Apple is taking a cut of it.
///
/// `applies` is false under `flutter test` — there is no iPhone here — so
/// [IosDisplayPrice.of] can only ever run its pass-through branch. The
/// arithmetic is exercised through `grossUp` directly, which is why it is
/// split out: this is money, and it would otherwise go unchecked.
void main() {
  test('the buyer bearing all of it grosses the price fully up', () {
    // GHS 5 at a 30% commission: the charge from which Apple's cut still
    // leaves the creator their 5.
    expect(IosDisplayPrice.grossUp(5, 30, 100), closeTo(7.1428, 0.0001));
  });

  test('the creator bearing all of it leaves the price alone', () {
    // The whole bug this pins. The badge used to read the commission and not
    // who was paying it, so it drew GHS 7.14 over a charge of GHS 5 — the one
    // figure on screen that had not been told.
    expect(IosDisplayPrice.grossUp(5, 30, 0), 5);
  });

  test('a split grosses up by the buyer half only', () {
    // 30% commission, half each: the divisor is 0.85, not 0.70.
    expect(IosDisplayPrice.grossUp(5, 30, 50), closeTo(5.8823, 0.0001));
  });

  test('it is not rounded to a whole unit', () {
    // Rounding to GHS 7 cost 14 pesewas and, worse, stopped the badges
    // summing to the button: seven photos at "7" under a total of 50.
    expect(IosDisplayPrice.grossUp(5, 30, 100), isNot(7.0));
  });

  test('badges sum to the grossed-up basket', () {
    const price = 5.0;
    final badge = IosDisplayPrice.grossUp(price, 30, 100);
    final basket = IosDisplayPrice.grossUp(price * 7, 30, 100);
    expect(badge * 7, closeTo(basket, 0.0001));
  });

  test('a free photo stays free, and a nonsense commission changes nothing',
      () {
    expect(IosDisplayPrice.grossUp(0, 30, 100), 0);
    expect(IosDisplayPrice.grossUp(5, 0, 100), 5);
    expect(IosDisplayPrice.grossUp(5, 100, 100), 5);
    expect(IosDisplayPrice.grossUp(5, 30, -10), 5);
  });

  test('the server computes the same number', () {
    // `ios_markup` in main/app/services/ios_iap.py, term for term. These two
    // drifting is a badge that disagrees with the charge.
    for (final share in [0, 25, 50, 75, 100]) {
      final divisor = 1 - (30 / 100) * (share / 100);
      expect(IosDisplayPrice.grossUp(50, 30, share),
          closeTo(50 / divisor, 0.0001));
    }
  });
}
