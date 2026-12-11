import 'package:flutter_test/flutter_test.dart';

/// Where a boosted request sits among an album's photographs.
///
/// One page of the viewer's pager is not a photograph, and everything else on
/// the screen — the counter, the meta bar, the buy pill, the filmstrip — is
/// about one. So every photograph after the card is one page further along
/// than its own index, and the arithmetic that undoes that is the whole of
/// what can go wrong here.
///
/// It would go wrong quietly: the meta bar would name the photographer of the
/// photograph before, the counter would say "5 of 13" on the sixth, and the
/// filmstrip would highlight a neighbour. Nothing throws.
///
/// The mapping is private to the viewer's state, so it is restated here as
/// the two one-line functions it is. A copy of three lines pinned against its
/// original, rather than a widget test that would have to drive a pager, mock
/// an HTTP call and win a race with a coin toss.
void main() {
  // Mirrors `_photoIndexOf` and `_slideOfPhoto` in found_photo_viewer_page.
  int photoIndexOf(int slide, int? spotSlide, int photoCount) {
    final shifted =
        (spotSlide != null && slide > spotSlide) ? slide - 1 : slide;
    return shifted.clamp(0, photoCount - 1);
  }

  int slideOfPhoto(int photoIndex, int? spotSlide) =>
      (spotSlide != null && photoIndex >= spotSlide)
          ? photoIndex + 1
          : photoIndex;

  group('with no card dealt', () {
    test('a page is its own photograph', () {
      for (var i = 0; i < 8; i++) {
        expect(photoIndexOf(i, null, 8), i);
        expect(slideOfPhoto(i, null), i);
      }
    });
  });

  group('with a card at page 3', () {
    const spot = 3;

    test('photographs before it are untouched', () {
      for (var i = 0; i < spot; i++) {
        expect(photoIndexOf(i, spot, 10), i);
      }
    });

    test('photographs after it shift back by one', () {
      // Page 4 is the fourth photograph — the card took page 3.
      expect(photoIndexOf(4, spot, 10), 3);
      expect(photoIndexOf(9, spot, 10), 8);
    });

    test('the two mappings are each other’s inverse', () {
      // The filmstrip navigates by photograph and the pager by page, so a
      // tap on the seventh thumbnail has to land on the seventh photograph.
      for (var photo = 0; photo < 9; photo++) {
        expect(photoIndexOf(slideOfPhoto(photo, spot), spot, 9), photo);
      }
    });

    test('the card’s own page does not run off the end of the photographs', () {
      // The card page has no photograph. What the chrome reads there is
      // whatever is nearest rather than a crash — and it is hidden anyway,
      // which is the belt this braces.
      final atCard = photoIndexOf(spot, spot, 10);
      expect(atCard, inInclusiveRange(0, 9));
    });

    test('the last page stays in range', () {
      // Ten photographs plus a card is eleven pages, and page ten must not
      // index photograph ten.
      expect(photoIndexOf(10, spot, 10), 9);
    });
  });
}
