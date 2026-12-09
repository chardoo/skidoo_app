import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
import 'package:jperg_app/core/purchase/photo_price_badge.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';

/// Divide `total` pesewas across `weights`, exactly.
///
/// Largest remainder: floor every share, then give the leftover pesewas to
/// whoever was rounded down hardest. The parts sum to `total` — not to within
/// a pesewa of it — which is the whole reason this is not a loop of
/// `(total * w / sum).round()`.
///
/// Null when there is nothing to divide or nothing to divide it among, which
/// the caller reads as "no basket split".
List<int>? splitCharge(int total, List<int> weights) {
  final sum = weights.fold<int>(0, (a, b) => a + b);
  if (total <= 0 || sum <= 0 || weights.isEmpty) return null;

  final shares = <int>[];
  final remainders = <MapEntry<int, int>>[];
  var given = 0;
  for (var i = 0; i < weights.length; i++) {
    final exact = total * weights[i];
    final share = exact ~/ sum;
    shares.add(share);
    given += share;
    remainders.add(MapEntry(i, exact % sum));
  }
  remainders.sort((a, b) => b.value.compareTo(a.value));
  for (var i = 0; given < total; i++, given++) {
    shares[remainders[i % remainders.length].key] += 1;
  }
  return shares;
}

/// What a Buy button should say a basket costs.
///
/// Off the App Store rail this is simply the sum of the prices on the photos,
/// which is what Paystack will charge to the pesewa. **On an iPhone it is
/// not.** Apple sells pre-registered price points, so a basket is charged at
/// the rung above it with the store's commission grossed up — see
/// `photo_payment_rail.dart`.
///
/// A button adding up the badges would therefore say "GHS 35.00" and Apple's
/// sheet would then say "$3.49": the same money expressed twice with nothing
/// on screen connecting the two, at the exact moment somebody is deciding
/// whether to trust the charge. So on that rail the real figure is fetched and
/// both are shown — `≈GHS 53.69 ($3.49)` — with [note] accounting for the gap.
///
/// A [ChangeNotifier] rather than a widget because **two screens draw this
/// button**: the album's purchase bar and the viewer's selection panel. They
/// are laid out differently and share nothing else, and the one thing that
/// must never differ between them is the price. Each owns one of these.
///
/// Quietly inert when photos are not sold through the App Store here, which is
/// every platform but iOS and an iPhone with the switch off: no timers, no
/// requests, and [totalFor] returns exactly what it always did.
class AppStoreTotal extends ChangeNotifier {
  AppStoreTotal(this._selection) {
    _selection.addListener(_onChanged);
    // And on the switch itself. `/config` is fetched at launch and again on
    // every resume, so it can arrive *after* this is built — and whether
    // photos go through the App Store is the first thing [_rail] asks.
    // Without this the button would quote nothing until the next tap on a
    // photo, which on the review screen is a tap nobody needs to make.
    AppConfigRepository.notifier.addListener(_onChanged);
    // And on Apple answering. [_chosenTotal] draws the rung sum until
    // StoreKit says what the products cost here, and a button left on that
    // first figure is the base storefront's price shown to a buyer in another
    // one — the badges correct themselves off this same notifier.
    IosDisplayPrice.revision.addListener(_onPriced);
    _onChanged();
  }

  final PhotoSelection _selection;

  /// Long enough to sit out a run of taps, short enough that somebody who has
  /// finished choosing is not left looking at a stale figure.
  static const _settleDelay = Duration(milliseconds: 450);

  PhotoQuote? _quote;
  Timer? _debounce;

  /// The basket the figure belongs to.
  ///
  /// Both a staleness guard and the reason a re-quote is skipped: an answer
  /// that arrives after the selection moved on must not label a basket it was
  /// never about, and re-asking for a basket already priced is a round trip
  /// for an answer we have.
  String _quotedFor = '';

  /// Null when photos are not sold through the App Store on this device.
  PhotoPaymentRail? get _rail {
    if (!sl.isRegistered<PhotoPaymentRail>()) return null;
    final rail = sl<PhotoPaymentRail>();
    return rail.usesAppStore ? rail : null;
  }

  /// The quote, once one has arrived. Null on every other rail, and until the
  /// first answer comes back.
  PhotoQuote? get quote => _quote;

  /// What goes on the button after the photo count.
  ///
  /// The App Store figure once it has arrived; the sum of the badges until
  /// then, and for good on every other rail — where it is not an
  /// approximation but exactly what will be charged.
  ///
  /// **A basket of chosen prices needs no quote to be exact**, and says so
  /// immediately. Every photograph costs an App Store price point, so the
  /// total is the sum of those points — the same arithmetic the server does,
  /// on the same integers, in the same currency. Waiting for the round trip
  /// would show a grossed-up cedi figure first and then replace it with a
  /// dollar one, which is the figure jumping under somebody's finger as they
  /// decide whether to pay.
  String get total =>
      _chosenTotal ??
      _quote?.label ??
      PhotoPriceBadge.formatTotal(_selection.total, _selection.currency);

  /// The basket's cost in US dollars when every photograph in it has a chosen
  /// price, and null otherwise — including for a basket that mixes chosen
  /// prices with albums that have none, where only the server's quote is
  /// right.
  ///
  /// In cents throughout. This is money, and a sum of dollar doubles is how a
  /// basket of 37 photographs comes to differ from the server's figure by a
  /// cent that nobody can account for.
  ///
  /// **Apple's figure, not the rung's.** The cents in a product's name are
  /// its price in the storefront the ladder was built against — Ghana — and
  /// Apple *equalises* a price point into every other storefront rather than
  /// converting it. The product that is $0.39 in Accra is $0.49 in New York.
  /// So this asks StoreKit what one costs here and multiplies, which is what
  /// Apple's own sheet will do, and falls back to the rungs only until that
  /// answer arrives. The badges ask the same question of the same module, so
  /// the two cannot disagree — and a button quoting $0.39 over a badge
  /// reading $0.49 is exactly what that disagreement looked like.
  ///
  /// **With the cedi equivalent beside it** — `$0.98 (≈GHS 13.24)` — because
  /// the charge is in dollars and the cedis are the money the reader thinks
  /// in. Everything else on the screen that has a price on it is priced in
  /// cedis; a button that jumps to dollars alone asks somebody to do the
  /// conversion in their head at the moment they are deciding whether to pay.
  /// The charge leads because it is what Apple takes; the local one is marked
  /// approximate because it unwinds our own administered rate rather than
  /// Apple's, is only offered when the charge is in dollars — the one
  /// currency that rate is about — and is left off when there is no rate to
  /// unwind. See [IosDisplayPrice.localEquivalent].
  String? get _chosenTotal {
    if (_rail == null) return null;
    final photos = _selection.paid;
    if (photos.isEmpty) return null;
    var cents = 0;
    final counts = <String, int>{};
    var everyPhotoNamesItsProduct = true;
    for (final photo in photos) {
      final chosen = photo.iosPriceCents;
      if (chosen == null || chosen <= 0) return null;
      cents += chosen;
      final product = photo.iosProductId;
      if (product == null || product.isEmpty) {
        everyPhotoNamesItsProduct = false;
        continue;
      }
      counts[product] = (counts[product] ?? 0) + 1;
    }

    final apple =
        everyPhotoNamesItsProduct ? IosDisplayPrice.basketTotal(counts) : null;
    final charge = apple?.display ?? '\$${(cents / 100).toStringAsFixed(2)}';
    // The rung sum is in the ladder's currency by construction; Apple's figure
    // is in the buyer's, and only converts when that happens to be dollars.
    final dollars = apple == null
        ? cents / 100
        : (apple.currencyCode == 'USD' ? apple.amount : null);
    final local = dollars == null
        ? null
        : IosDisplayPrice.localEquivalent(dollars, _selection.currency);
    // **The creator's money leads.** Every other price on the screen is in
    // it — the badge on each photograph, the pill over the viewer — and a
    // total that jumped to dollars asked somebody to do the conversion in
    // their head at the one moment they are deciding whether to pay. The
    // dollar figure is what Apple actually takes, so it stays; it just stops
    // being the number in front.
    //
    // This is also the only place the two currencies appear together. A
    // badge saying `$4.99` beside one saying `GH₵ 76.77` is two prices for
    // one photograph, which is the confusion the single price point removed.
    return local == null ? charge : '$local ($charge)';
  }

  // There is deliberately no explanatory line under the button any more.
  //
  // It used to read "Photos GHS 20.00 · includes 30% App Store fees and
  // rounding", written when the badges showed the creator's bare price and
  // the button showed the charge — the note existed to account for the gap.
  // The badges now carry the App Store figure themselves (see
  // [IosDisplayPrice]), so the note was explaining a difference the screen no
  // longer shows, in the language of fees rather than price. Removed on that
  // basis: a buyer reads one number on the photograph and a matching one on
  // the button.

  /// Split the charge across the basket, so the badges add up to the button.
  ///
  /// **Apple sells the basket at one price point.** That amount is not the
  /// sum of the photos' prices and never will be — it is the rung above the
  /// grossed-up total — so a screen that shows a price per photo and a total
  /// underneath is showing two things that do not reconcile unless the total
  /// is divided back out.
  ///
  /// Divided **in proportion to what each creator asked**, which is the only
  /// split that keeps a dearer photo dearer, and by **largest remainder**, so
  /// the parts sum to the whole exactly rather than to within a pesewa of it.
  /// Rounding each share on its own and hoping is what leaves seven badges
  /// adding up to a pesewa more than the amount being charged — and somebody
  /// checking the arithmetic is precisely who this is for.
  /// Only for a basket of rounded prices, and that exclusion is the point.
  ///
  /// A chosen price needs no dividing: the badge already shows what one
  /// photograph costs, exactly, and splitting a basket total back across
  /// those badges could only replace a true figure with an approximate one.
  ///
  /// A **mixed** basket is left alone too, which is the less obvious half. The
  /// charge then covers both kinds at once, so dividing it across the rounded
  /// photographs in proportion to their prices would hand them the chosen
  /// photographs' money as well — badges well above what those photos cost,
  /// to make up a total they are not solely responsible for. Those badges fall
  /// back to the per-photo approximation instead, which is what every album
  /// without a chosen price shows everywhere else in the app.
  void _redistribute() {
    final quote = _quote;
    final photos = _selection.paid;
    if (quote == null || photos.isEmpty) {
      IosDisplayPrice.shareBasket(null);
      return;
    }
    if (photos.any((p) => (p.iosPriceCents ?? 0) > 0)) {
      IosDisplayPrice.shareBasket(null);
      return;
    }

    final shares = splitCharge(
      (quote.chargedLocal * 100).round(),
      [for (final p in photos) (p.price * 100).round()],
    );
    if (shares == null) {
      IosDisplayPrice.shareBasket(null);
      return;
    }

    IosDisplayPrice.shareBasket({
      for (var i = 0; i < photos.length; i++) photos[i].id: shares[i] / 100,
    });
  }

  /// A price arrived from StoreKit. Nothing to re-ask the server for — only
  /// the figure on the button has changed.
  void _onPriced() {
    if (_disposed) return;
    notifyListeners();
  }

  void _onChanged() {
    final rail = _rail;
    if (rail == null) return;

    final ids = _selection.paid.map((p) => p.id).toList()..sort();
    final key = ids.join(',');
    if (key == _quotedFor) return;

    _debounce?.cancel();
    if (ids.isEmpty) {
      // Nothing priced left to buy. Drop the figure rather than leaving the
      // last one under a button that now says "Save photos".
      _quotedFor = '';
      if (_quote != null) {
        _quote = null;
        _redistribute();
        notifyListeners();
      }
      return;
    }
    _debounce = Timer(_settleDelay, () => _fetch(rail, ids, key));
  }

  Future<void> _fetch(
      PhotoPaymentRail rail, List<String> ids, String key) async {
    final quote = await rail.quote(ids);
    if (_disposed) return;
    // The selection moved while this was in flight — the answer is about a
    // basket nobody is looking at any more.
    final current =
        (_selection.paid.map((p) => p.id).toList()..sort()).join(',');
    if (current != key) return;

    _quote = quote;
    // Only on success. A failed quote must stay re-askable, or one dropped
    // request leaves the button quoting the raw sum for the rest of the
    // session.
    if (quote != null) _quotedFor = key;
    _redistribute();
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    // The shares belong to the basket on screen; leaving them behind would
    // price photos in the next screen against a basket nobody is holding.
    IosDisplayPrice.shareBasket(null);
    _debounce?.cancel();
    _selection.removeListener(_onChanged);
    AppConfigRepository.notifier.removeListener(_onChanged);
    IosDisplayPrice.revision.removeListener(_onPriced);
    super.dispose();
  }
}
