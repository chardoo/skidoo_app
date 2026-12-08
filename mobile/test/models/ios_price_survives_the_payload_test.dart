import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/photo_price_badge.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// The album's App Store price, from the payload to the badge.
///
/// An iPhone charges a price point chosen for the album, and the badge is
/// supposed to say that figure rather than the cedi one beside it. Every step
/// between the two is a place it can be dropped silently — the photo arrives
/// through four differently-shaped payloads, is converted between two models
/// on the way into the viewer, and the badge is drawn by five widgets.
///
/// Dropping it is invisible: the badge keeps working, draws the cedi price,
/// and disagrees with Apple's sheet by whatever the commission and the
/// rounding come to. So each step is pinned here.
///
/// What is *not* here: the badge actually preferring the App Store figure.
/// That branch asks `PhotoPaymentRail.appStoreHere`, which is false under
/// `flutter test` — there is no iPhone — so the formatter can only ever run
/// its cedi branch. `ios_orders_test.dart` exercises the figure itself.
void main() {
  group('a photo carries its album price', () {
    test('from the client endpoints, where the fields are top level', () {
      // `/client/my-photos` — the Found tab's own list.
      final photo = Photo.fromMap({
        'id': 'p1',
        'imageId': 'i1',
        'url': 'https://x/p1.jpg',
        'price': 20,
        'iosPriceCents': 499,
        'iosProductId': 'photos_v2_00499',
      });

      expect(photo.iosPriceCents, 499);
      expect(photo.iosProductId, 'photos_v2_00499');
    });

    test('from the dashboard, where the picture is nested', () {
      // `/client/dashboard` wraps the picture; the rest of the payload is the
      // purchase around it.
      final photo = Photo.fromMap({
        'picture': {
          'id': 'p1',
          'imageId': 'i1',
          'url': 'https://x/p1.jpg',
          'price': 20,
          'iosPriceCents': 499,
          'iosProductId': 'photos_v2_00499',
        },
      });

      expect(photo.iosPriceCents, 499);
    });

    test('from the search stream, which is flat and has its own parser', () {
      final photo = Photo.fromMap2({
        'id': 'p1',
        'imageId': 'i1',
        'url': 'https://x/p1.jpg',
        'price': 20,
        'iosPriceCents': 499,
        'iosProductId': 'photos_v2_00499',
        'event': {'id': 'e1', 'eventName': 'Homowo', 'userId': 'u1'},
      });

      expect(photo.iosPriceCents, 499);
      expect(photo.iosProductId, 'photos_v2_00499');
    });

    test('from the feed, as an EventPicture', () {
      final picture = EventPicture.fromMap({
        'id': 'p1',
        'url': 'https://x/p1.jpg',
        'imageId': 'i1',
        'price': 20,
        'iosPriceCents': 499,
        'iosProductId': 'photos_v2_00499',
      });

      expect(picture.iosPriceCents, 499);
      expect(picture.iosProductId, 'photos_v2_00499');
    });

    test('and through the session cache a card is restored from', () {
      // A cached card that lost this would draw the old grossed-up figure
      // beside one that kept it.
      final original = EventPicture.fromMap({
        'id': 'p1',
        'url': 'https://x/p1.jpg',
        'imageId': 'i1',
        'price': 20,
        'iosPriceCents': 499,
        'iosProductId': 'photos_v2_00499',
      });
      final restored = EventPicture.fromMap(original.toMap());

      expect(restored.iosPriceCents, 499);
      expect(restored.iosProductId, 'photos_v2_00499');
    });

    test('an album with no App Store price says so rather than guessing', () {
      final photo = Photo.fromMap({
        'id': 'p1',
        'imageId': 'i1',
        'url': 'https://x/p1.jpg',
        'price': 20,
      });

      expect(photo.iosPriceCents, isNull);
      expect(photo.iosProductId, isNull);
    });
  });

  group('the badge', () {
    test('a free photo is never labelled with the album price', () {
      // The one case the five call sites all gate on, pinned at the
      // chokepoint so it does not depend on all of them continuing to.
      // `Picture.price` is what makes a photo for sale at all — the server
      // refuses an unpriced one at checkout — so a rung on it would quote an
      // amount nobody can be charged.
      expect(
        PhotoPriceBadge.format(0,
            iosPriceCents: 499, iosProductId: 'photos_v2_00499'),
        isNot(contains('4.99')),
      );
    });

    test('off the App Store rail it is the creator\'s own price', () {
      // Which is every platform but an iPhone, and an iPhone with photo IAP
      // switched off. Paystack charges the sum of the badges to the pesewa.
      expect(
        PhotoPriceBadge.format(20,
            iosPriceCents: 499, iosProductId: 'photos_v2_00499'),
        'GH₵ 20',
      );
    });
  });
}
