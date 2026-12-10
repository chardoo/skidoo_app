import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';
import 'package:jperg_app/core/purchase/money.dart';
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

  /// The basket total: **the creator's money first, Apple's beside it.**
  ///
  /// `GH₵ 153.54 ($9.98)`, and for a creator already working in dollars just
  /// `$9.98` — one figure, never the same money written twice.
  ///
  /// Every other price on the screen is in the creator's currency: the badge
  /// on each photograph, the pill over the viewer, the price they set. A
  /// total that jumped to dollars asked somebody to do a conversion in their
  /// head at the one moment they are deciding whether to pay. So the local
  /// figure leads, and the dollar one stays because it is what Apple actually
  /// takes and what the payment sheet will say a moment later.
  ///
  /// **This is the only place the two currencies appear together.** A badge
  /// reading `$4.99` beside a card reading `GH₵ 76.77` is two prices for one
  /// photograph, which is the confusion a single price point removed.
  ///
  /// Null off the App Store rail, where there is no second currency to
  /// mention and the caller already has the sum, and null for a basket that
  /// mixes chosen prices with albums that have none — there only the server's
  /// quote is right.
  ///
  /// ### Where each figure comes from
  ///
  /// The local one is `_selection.total`: the sum of the prices the **server**
  /// resolved into the creator's currency, not a conversion done here. The
  /// rung is a dollar amount and turning it back into cedis at an
  /// administered rate is arithmetic the server has already done, against the
  /// snapshot it priced every other screen from — doing it again here is how
  /// a total comes to differ from the badges above it by a pesewa.
  ///
  /// The dollar one is **Apple's price for this storefront**, times the
  /// count, because Apple *equalises* a price point rather than converting
  /// it: the product that is $0.39 in Accra is $0.49 in New York, and the
  /// rung in its name is only the price where the ladder was built. It falls
  /// back to the rung sum until StoreKit answers.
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

    final local = Money.format(_selection.total, _selection.currency);
    // Nothing to put beside it when the creator already charges in Apple's
    // own currency: the two figures are one figure, and printing it twice
    // reads as two prices.
    if (Money.currencyOf(_selection.currency) == _ladderCurrency) return local;

    final apple =
        everyPhotoNamesItsProduct ? IosDisplayPrice.basketTotal(counts) : null;
    final charge = apple?.display ?? '\$${(cents / 100).toStringAsFixed(2)}';
    return '$local ($charge)';
  }

  /// Apple's own currency — the one the ladder is denominated in.
  static const _ladderCurrency = 'USD';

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
