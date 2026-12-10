import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jperg_app/core/purchase/app_store_total.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// The figure on the Buy button, when nothing is quoting it.
///
/// These run on the test VM, where `Platform.isIOS` is false — so this is the
/// *other* rail, and what is pinned is that it behaves exactly as it did
/// before any of the App Store work existed. That matters more than it sounds:
/// the quoting is new, every Android and web buyer gets this path, and a
/// regression here would be a wrong price on a real checkout.
///
/// The App Store branch is covered by `photo_payment_rail_test.dart` (the
/// label) and by buying a photo on a device.
///
/// The figures read `GH₵` rather than `GHS` because a price is now written
/// with its currency's symbol — see core/purchase/money.dart. That is the
/// same formatter the badges use, which is the point: a total that spells its
/// currency differently from the badges above it is two prices as far as the
/// person paying is concerned.
/// Review mode throughout: it is the one where photos arrive already
/// selected, which is the screen in the report this was built from ("7 photos
/// selected"). Browsing starts empty and would make every total below zero.
PhotoSelection selectionOf(List<Photo> photos) =>
    PhotoSelection(photos: photos, reviewMode: true);

/// `isMine` because review mode only pre-selects photos recognition matched —
/// the album's other photos are not an unanswered "is this you?".
Photo photo(String id, {double price = 5, String? currency}) => Photo.fromMap({
      'id': id,
      'url': 'https://cdn/$id.jpg',
      'price': price,
      // The currency the *server* resolved this photograph's price into —
      // its creator's own. Absent on the older fixtures below, which is the
      // state every row written before the column existed is in.
      if (currency != null) 'priceCurrency': currency,
      'isMine': true,
      'event': const {
        'id': 'evt-1',
        'eventName': 'One Sound',
        'userId': 'pg-1'
      },
    });

void main() {
  tearDown(GetIt.I.reset);

  test('off the App Store rail the total is the sum of the prices', () {
    // The basket from the screenshot: seven photos at GHS 5.
    final selection =
        selectionOf([for (var i = 0; i < 7; i++) photo('pic-$i')]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, 'GH₵ 35.00');
  });

  test('and no quote is fetched, because the sum is already the charge', () {
    // Off this rail Paystack charges the sum of the badges to the pesewa, so
    // there is nothing to ask the server and nothing to explain. The line
    // that used to sit under the button — "includes 30% App Store fees and
    // rounding" — is gone with the gap it described: the badges now carry the
    // App Store figure themselves.
    final selection = selectionOf([photo('pic-1')]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.quote, isNull);
    expect(amount.total, 'GH₵ 5.00');
  });

  test('the total follows the selection', () {
    final selection = selectionOf([photo('a'), photo('b'), photo('c')]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, 'GH₵ 15.00');
    selection.toggle('a'); // "not me"
    expect(amount.total, 'GH₵ 10.00');
  });

  test('free photos are not priced into it', () {
    final selection = selectionOf([photo('paid'), photo('free', price: 0)]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, 'GH₵ 5.00');
  });

  test('it survives being built with no payment rail registered', () {
    // A widget test builds these screens bare, and the locator is empty.
    // Reaching for a rail that is not there must not throw in a constructor
    // that runs during build.
    expect(() => AppStoreTotal(selectionOf([photo('a')])).dispose(),
        returnsNormally);
  });

  // ── The creator's money leads, and Apple's follows ────────────────────────
  //
  // These run on the test VM, where `Platform.isIOS` is false — so the App
  // Store branch cannot be entered here and what is pinned is the figure
  // every *other* platform shows, which is the same one that leads on an
  // iPhone. The bracketed dollar half is covered by
  // `ios_display_price_test.dart`, which tests the arithmetic directly.

  test('the total is the creator\'s own money, not the platform\'s', () {
    // Two photographs from an album priced at an App Store rung, which the
    // server resolved into the creator's currency before sending it. The app
    // adds up what it was told rather than converting a rung itself — doing
    // that again here is how a total comes to differ from the badges above
    // it by a pesewa.
    final selection = selectionOf([
      photo('a', price: 76.77, currency: 'GHS'),
      photo('b', price: 76.77, currency: 'GHS'),
    ]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, 'GH₵ 153.54');
  });

  test('a creator in dollars sees dollars, once', () {
    // Their currency is the ladder's. There is nothing to convert and
    // nothing to put in brackets beside it — the figure is written once.
    final selection = selectionOf([
      photo('a', price: 4.99, currency: 'USD'),
      photo('b', price: 4.99, currency: 'USD'),
    ]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, r'$9.98');
  });

  test('a creator in naira sees naira', () {
    final selection = selectionOf([photo('a', price: 4500, currency: 'NGN')]);
    final amount = AppStoreTotal(selection);
    addTearDown(amount.dispose);

    expect(amount.total, '₦4500.00');
  });
}
