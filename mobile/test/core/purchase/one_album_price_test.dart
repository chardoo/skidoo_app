import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// One album, one price, and the two ways a basket used to get it wrong.
///
/// An album's App Store price point is now what every platform charges, and
/// `Photo.price` is only consulted for albums that never got one. Two things
/// followed, and both were silent:
///
///   * a photograph in a rung-priced album has `price == 0`, so the old
///     `price > 0` test put the whole album on the **free** pile — the CTA
///     offered to *save* a basket somebody was meant to be buying;
///   * a creator giving one frame away had nowhere to say so, because zero
///     already meant "nobody typed a price".
///
/// Both are decided in one place now. See `PhotoSelection._costsMoney`.

Photo photo({
  required String id,
  double price = 0,
  int? iosPriceCents,
  bool isFree = false,
}) =>
    Photo(
      id,
      'Harvest',
      'img-$id',
      'https://example.test/$id.jpg',
      'u1',
      price,
      '',
      null,
      true,
      eventId: 'e1',
      priceCurrency: 'GHS',
      iosPriceCents: iosPriceCents,
      isFree: isFree,
    );

/// Every photo selected. Nothing is selected by default outside review mode
/// — see `PhotoSelection._defaultFor` — and these tests are about what a
/// chosen basket charges for, not about what starts chosen.
PhotoSelection selectionOf(List<Photo> photos) {
  final selection = PhotoSelection(photos: photos);
  for (final p in photos) {
    selection.toggle(p.id);
  }
  return selection;
}

void main() {
  group('what a basket charges for', () {
    test('a rung-priced photograph is paid for, whatever price says', () {
      // **The regression this file exists for.** The album is priced, the
      // column is zero, and the button used to read "Save 1 photo".
      final s = selectionOf([photo(id: 'a', price: 0, iosPriceCents: 499)]);
      expect(s.paidCount, 1);
      expect(s.freeCount, 0);
      expect(s.hasPurchase, isTrue);
    });

    test('a frame the creator gave away is free, whatever the album costs',
        () {
      final s = selectionOf([
        photo(id: 'a', iosPriceCents: 499, isFree: true),
      ]);
      expect(s.freeCount, 1);
      expect(s.paidCount, 0);
      expect(s.hasPurchase, isFalse);
    });

    test('free beats a typed price too', () {
      // An album with no price point, one frame given away.
      final s = selectionOf([photo(id: 'a', price: 20, isFree: true)]);
      expect(s.freeCount, 1);
    });

    test('an album with no price point still sells at what was typed', () {
      // Every album that existed before price points is in this state, and
      // it has to keep working exactly as it did.
      final s = selectionOf([photo(id: 'a', price: 20)]);
      expect(s.paidCount, 1);
      expect(s.total, 20);
    });

    test('a photograph nobody ever priced is still free', () {
      // No rung, no typed price, nothing chosen. The back catalogue's
      // genuinely-free frames stay free.
      final s = selectionOf([photo(id: 'a')]);
      expect(s.freeCount, 1);
    });

    test('a mixed basket splits on the resolved price', () {
      final s = selectionOf([
        photo(id: 'paid', iosPriceCents: 499),
        photo(id: 'given', iosPriceCents: 499, isFree: true),
        photo(id: 'legacy', price: 20),
        photo(id: 'never'),
      ]);
      expect(s.paid.map((p) => p.id), ['paid', 'legacy']);
      expect(s.free.map((p) => p.id), ['given', 'never']);
    });

    test('the basket is still one currency', () {
      final s = selectionOf([photo(id: 'a', iosPriceCents: 499)]);
      expect(s.currency, 'GHS');
    });
  });
}
