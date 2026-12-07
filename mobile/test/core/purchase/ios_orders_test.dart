import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';

/// How a basket becomes App Store purchases, and what each one says it costs.
///
/// A basket is no longer one purchase. An album priced at an App Store price
/// point charges that price *per photograph*, by buying the same product
/// several times over — and Apple carries one product per transaction, ten of
/// it at most. So the server divides the basket and answers with a list, and
/// the checkout walks it.
///
/// The App Store branch itself cannot run under `flutter test` — there is no
/// iPhone here, and `PhotoPaymentRail.appStoreHere` is false — so what is
/// pinned is the pure part: reading that list, and the fallbacks that keep a
/// malformed one from charging the wrong thing or looping forever.
void main() {
  group('reading the orders', () {
    test('one order per purchase, with its quantity and what it pays for', () {
      final orders = iosOrdersOf({
        'orders': [
          {
            'orderToken': 't1',
            'productId': 'photos_v2_00499',
            'quantity': 7,
            'pictureIds': ['a', 'b', 'c', 'd', 'e', 'f', 'g'],
            'exact': true
          },
          {
            'orderToken': 't2',
            'productId': 'photos_v2_00099',
            'quantity': 2,
            'pictureIds': ['h', 'i'],
            'exact': true
          }
        ]
      }, fallbackPictureIds: const []);

      expect(orders.map((o) => o.quantity), [7, 2]);
      expect(orders.first.orderToken, 't1');
      expect(orders.last.pictureIds, ['h', 'i']);
      expect(orders.every((o) => o.exact), isTrue);
    });

    test('a flat answer is one order, so an old server still works', () {
      // Every basket was this shape before a price could be chosen. An app
      // released ahead of the backend has to keep buying.
      final orders = iosOrdersOf({
        'orderToken': 't1',
        'productId': 'photos_v2_00349',
        'charged': 3.49
      }, fallbackPictureIds: const ['a', 'b']);

      expect(orders, hasLength(1));
      expect(orders.single.quantity, 1);
      expect(orders.single.exact, isFalse);
      // And it pays for the whole basket, which is what that shape meant.
      expect(orders.single.pictureIds, ['a', 'b']);
    });

    test('an order naming no photographs falls back to the whole basket', () {
      // Not cosmetic. The checkout marks an order's photographs as paid and
      // re-quotes what is left; an order naming none would never shrink the
      // basket, and it would be quoted again forever.
      final orders = iosOrdersOf({
        'orders': [
          {'orderToken': 't1', 'productId': 'photos_v2_00499', 'quantity': 1}
        ]
      }, fallbackPictureIds: const ['a']);

      expect(orders.single.pictureIds, ['a']);
    });

    test('a missing quantity means one', () {
      final orders = iosOrdersOf({
        'orders': [
          {'orderToken': 't1', 'productId': 'photos_v2_00499', 'pictureIds': ['a']}
        ]
      }, fallbackPictureIds: const []);

      expect(orders.single.quantity, 1);
    });

    test('an order with no token or no product is dropped', () {
      // Neither can be bought: a purchase with no token cannot be matched to
      // a basket, and a purchase with no product cannot be made at all.
      final orders = iosOrdersOf({
        'orders': [
          {'productId': 'photos_v2_00499', 'quantity': 1},
          {'orderToken': 't2', 'quantity': 1},
          {'orderToken': '', 'productId': 'photos_v2_00499'},
          'not an order',
          {'orderToken': 't3', 'productId': 'photos_v2_00499', 'quantity': 3}
        ]
      }, fallbackPictureIds: const ['a']);

      expect(orders, hasLength(1));
      expect(orders.single.orderToken, 't3');
    });

    test('an answer with neither shape buys nothing', () {
      // The caller turns this into "invalid purchase response" rather than
      // opening a payment sheet for something it could not read.
      expect(iosOrdersOf({'charged': 3.49}, fallbackPictureIds: const ['a']),
          isEmpty);
    });

    test('a rounded order is marked as such', () {
      // It decides what happens when the product is not sellable: a rounded
      // quote can be re-asked one rung up, a chosen price cannot be moved.
      final orders = iosOrdersOf({
        'orders': [
          {
            'orderToken': 't1',
            'productId': 'photos_v2_00349',
            'quantity': 1,
            'pictureIds': ['a'],
            'exact': false
          }
        ]
      }, fallbackPictureIds: const []);

      expect(orders.single.exact, isFalse);
    });
  });

  group('what a chosen price reads as', () {
    test('the price point itself, in dollars, until Apple says otherwise', () {
      // StoreKit cannot be reached from a host test, so this is the fallback
      // path — and the fallback is not a guess: the ladder is denominated in
      // dollars and the Ghana storefront bills in them, so it is exactly what
      // will be charged there.
      expect(IosDisplayPrice.label(499, 'photos_v2_00499'), '\$4.99');
      expect(IosDisplayPrice.label(29, 'photos_v2_00029'), '\$0.29');
      expect(IosDisplayPrice.label(1000, 'photos_v2_01000'), '\$10.00');
    });

    test('and never nothing — a priced photo with no badge reads as free', () {
      expect(IosDisplayPrice.label(499, null), isNotEmpty);
      expect(IosDisplayPrice.label(499, ''), isNotEmpty);
    });

    test('it is not grossed up, because it already covers the commission', () {
      // The whole point of a chosen price. Grossing it up would charge the
      // buyer Apple's cut twice and put a figure on the badge that the
      // payment sheet then contradicts.
      expect(IosDisplayPrice.label(499, 'photos_v2_00499'),
          isNot(contains(IosDisplayPrice.grossUp(4.99, 30).toStringAsFixed(2))));
    });
  });
}
