import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/ios_store.dart';

/// How Apple's price string reads on a badge.
///
/// StoreKit formats a price in the *device's* locale rather than the
/// product's, and the ladder is in dollars — so a phone set to Ghana gets
/// "USD 1.00" back, because `$` is only unambiguous inside its own region.
/// Correct, and it reads like a ledger entry on a price tag.
void main() {
  test('a spelled-out dollar code becomes the symbol', () {
    // The screenshot this came from: two photographs from an album priced at
    // an App Store point, both badged "USD 1.00".
    expect(IosStore.symbolised('USD 1.00'), '\$1.00');
  });

  test('wherever the locale puts the code', () {
    expect(IosStore.symbolised('1,00 USD'), '\$1,00');
    // Formatters use a non-breaking space, which a plain ' ' split would miss.
    expect(IosStore.symbolised('USD 1.00'), '\$1.00');
  });

  test('a string Apple already symbolised is left exactly as it was', () {
    for (final price in ['\$1.00', 'GH₵ 15.00', '₦ 4,500', '€ 3,49']) {
      expect(IosStore.symbolised(price), price);
    }
  });

  test('another storefront\'s own currency is never rewritten', () {
    // Their locale renders their own money the way they read it, and this app
    // has no business inventing a symbol for a currency it does not price in
    // — a badge claiming a charge in the wrong money is worse than a code.
    expect(IosStore.symbolised('KES 150.00'), 'KES 150.00');
    expect(IosStore.symbolised('AUD 1.50'), 'AUD 1.50');
  });

  test('a code that is part of a longer word is not a currency', () {
    expect(IosStore.symbolised('USDC 1.00'), 'USDC 1.00');
  });

  test('a price that is nothing but the code is left alone', () {
    // Nothing to put a symbol in front of, and "$" on its own is not a price.
    expect(IosStore.symbolised('USD'), 'USD');
  });
}
