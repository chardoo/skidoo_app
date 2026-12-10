import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/photo_price_badge.dart';

/// **A photograph costs what its creator charges, in their money, everywhere.**
///
/// An album shot in Accra reads `GH₵ 76.77` on a badge, on a card, in a pill,
/// on the web and on an iPhone alike. One photograph, one price, one currency
/// — and the creator's, not the reader's.
///
/// None of that is worked out here. The server resolves the album's App Store
/// rung into the creator's own money and sends the amount with its code (see
/// `main/app/utils/photo_price.py::resolve`); the app writes down what it was
/// told. These pin that it keeps doing so.
///
/// The one exception is the basket total, which also names the dollar figure
/// because that is what Apple takes — see `app_store_total_test.dart`. A
/// creator already working in dollars has nothing to name twice and sees one
/// figure.
void main() {
  group('a badge says the price in the currency it was given', () {
    test('cedis for a creator in Ghana', () {
      expect(PhotoPriceBadge.format(76.77, currency: 'GHS'), 'GH₵ 76.77');
    });

    test('naira for a creator in Lagos', () {
      expect(PhotoPriceBadge.format(4500, currency: 'NGN'), '₦4500');
    });

    test('dollars for a creator in the USA', () {
      expect(PhotoPriceBadge.format(4.99, currency: 'USD'), r'$4.99');
    });
  });

  test('an album priced at an App Store rung is still read in that currency',
      () {
    // **The bug this closes.** The badge used to answer Apple's own localised
    // string whenever the album carried a rung, so a Ghanaian creator's
    // photograph read `$4.99` while the card above it, their pricing screen
    // and the earnings that sale produced all said cedis. One screen, two
    // currencies, disagreeing about what the thing costs.
    //
    // The rung still rides on the payload — the iOS rail needs it to name a
    // product — and it no longer changes what is written on the photograph.
    expect(
      PhotoPriceBadge.format(
        76.77,
        currency: 'GHS',
        iosPriceCents: 499,
        iosProductId: 'photos_v2_00499',
      ),
      'GH₵ 76.77',
    );
  });

  test('a creator in dollars is never shown the same figure twice', () {
    // Their currency *is* the ladder's, so there is nothing to convert and
    // nothing to put in brackets beside it.
    expect(
      PhotoPriceBadge.format(
        4.99,
        currency: 'USD',
        iosPriceCents: 499,
        iosProductId: 'photos_v2_00499',
      ),
      r'$4.99',
    );
  });

  test('a price with no currency on it reads as the platform home one', () {
    // Every row written before the column existed. Showing the amount
    // unlabelled would be worse than showing it under the currency every one
    // of those rows was actually in.
    expect(PhotoPriceBadge.format(20), 'GH₵ 20');
  });

  test('the checkout form keeps its currency too', () {
    // `formatTotal` is the figure somebody is asked to approve, so it carries
    // the subunit in full where the badge drops a trailing zero.
    expect(PhotoPriceBadge.formatTotal(76.77, 'GHS'), 'GH₵ 76.77');
    expect(PhotoPriceBadge.formatTotal(20, 'GHS'), 'GH₵ 20.00');
    expect(PhotoPriceBadge.formatTotal(4.99, 'USD'), r'$4.99');
  });
}
