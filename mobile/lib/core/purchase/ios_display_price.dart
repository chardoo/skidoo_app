import 'package:flutter/foundation.dart';

import 'package:jperg_app/core/purchase/ios_store.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
import 'package:jperg_app/core/purchase/money.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';

/// What a creator's price reads as on the screen in front of *this* person.
///
/// Off the App Store rail it is the price itself: Paystack charges the sum of
/// the badges to the pesewa, so the badge is already the truth.
///
/// On an iPhone it is not. Apple takes a share of what the buyer is charged,
/// and the platform covers it by grossing the price up — so a badge showing
/// the creator's bare price is a figure nobody will ever be charged, sitting
/// next to a Buy button quoting a larger one. Both numbers are then correct
/// and they disagree, which is the worst way for money to appear on a screen.
///
/// So every price drawn on this rail goes through here, and the badge says
/// what the basket will cost.
///
/// **One rule, one module.** Every price on a photograph is drawn by
/// `PhotoPriceBadge`, and `PhotoPriceBadge` calls this. Nothing else should:
/// the whole point is that a price cannot be formatted at a call site that
/// forgot which rail it is on.
class IosDisplayPrice {
  const IosDisplayPrice._();

  // ── A price the creator chose ──────────────────────────────────────────────
  //
  // Everything below this block is the arithmetic for an album with *no* App
  // Store price. An album with one needs none of it: the creator picked a
  // price point, the server charges that product once per photograph, and the
  // badge's only job is to say what Apple will ask for one.
  //
  // Which is not a number this app should compute either. StoreKit knows the
  // buyer's storefront and its own localised formatting — "GH₵ 55.00",
  // "₦ 4,500", "€ 3,49" — and asking it is the only way the badge agrees with
  // the payment sheet in every country without a rate anybody maintains.

  /// Apple's own price per product id, once it has answered.
  static final Map<String, StorePrice> _storeKitPrices = {};

  /// Product ids already asked about, answered or not. StoreKit returning
  /// nothing is an answer: the product is missing, and asking again on every
  /// repaint would be a round trip per frame.
  static final Set<String> _asked = {};

  /// Bumped when a price arrives, so badges already on screen repaint with
  /// Apple's string instead of the dollar fallback they drew first.
  ///
  /// A notifier rather than a callback because the badge is drawn in grids,
  /// dozens at a time, by widgets that have no idea a network call is
  /// involved. They listen; nothing has to be told to warm anything.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// What Apple will charge for one photograph priced at [productId].
  ///
  /// Apple's own localised string once StoreKit has answered, and until then
  /// the dollar amount, which is the price point's own currency and exactly
  /// what the Ghana storefront bills. Never null and never blank: a priced
  /// photo with no badge reads as free.
  ///
  /// The first call for a product starts a fetch and returns the fallback;
  /// [revision] fires when the real string lands.
  static String label(int cents, String? productId) {
    final known = priceOf(productId);
    if (known != null) return known.display;
    return '\$${(cents / 100).toStringAsFixed(2)}';
  }

  /// Apple's price for one of [productId] in this buyer's storefront, or null
  /// until StoreKit has said — asking it, the first time, on the way past.
  static StorePrice? priceOf(String? productId) {
    if (productId == null || productId.isEmpty) return null;
    final known = _storeKitPrices[productId];
    if (known != null) return known;
    _ask(productId);
    return null;
  }

  /// What a whole basket costs, in Apple's own money and words.
  ///
  /// `counts` is how many photographs are being bought at each product —
  /// `{photos_v2_00039: 2}` — and the answer is Apple's price for that
  /// product times two, which is exactly what its payment sheet will total.
  ///
  /// **Null unless every product in the basket has been priced by StoreKit**,
  /// and that is the whole value of this. The rung in a product's name is the
  /// price in the *base* storefront the ladder was built against; Apple
  /// equalises rather than converts, so the same product is $0.39 in Accra
  /// and $0.49 in New York. A button adding up rungs quotes a price that is
  /// only right in one country, and the badge beside it — which asks Apple —
  /// disagrees with it everywhere else. That is the bug this exists to close:
  /// the two figures now come from one source.
  ///
  /// A mixed-currency basket is refused the same way. It cannot happen —
  /// every product is priced in the buyer's own storefront — but a total that
  /// added two currencies together would be a number about nothing.
  static StoreTotal? basketTotal(Map<String, int> counts) {
    if (counts.isEmpty) return null;
    double amount = 0;
    StorePrice? any;
    for (final entry in counts.entries) {
      final price = priceOf(entry.key);
      if (price == null || entry.value <= 0) return null;
      if (any != null && price.currencyCode != any.currencyCode) return null;
      any = price;
      amount += price.amount * entry.value;
    }
    if (any == null) return null;
    return StoreTotal(amount: amount, currencyCode: any.currencyCode,
        display: _formatted(amount, any));
  }

  /// `$0.98` — [amount] written the way [one] was written.
  ///
  /// Apple formats one product's price and never a basket's, so this is the
  /// one place the app has to compose a price string itself. It follows the
  /// shape StoreKit gave for the same currency rather than inventing one, and
  /// goes through [IosStore.symbolised] so a locale that spells `USD` out
  /// lands on `$` here exactly as it does on a badge.
  static String _formatted(double amount, StorePrice one) {
    // Two decimals unless Apple showed none — "₦ 4,500" is a whole number of
    // naira, and a total reading "₦9000.00" would be a currency with a
    // subunit it does not have.
    final figure = amount.toStringAsFixed(
        RegExp(r'[.,]\d{2}$').hasMatch(one.display.trim()) ? 2 : 0);
    final symbol = one.currencySymbol;
    if (symbol.isEmpty || symbol == one.currencyCode) {
      return IosStore.symbolised('${one.currencyCode} $figure');
    }
    // And Apple's own spacing: "GH₵ 55.00" is spaced, "$0.49" is not.
    final gap = one.display.trim().startsWith('$symbol ') ? ' ' : '';
    return IosStore.symbolised('$symbol$gap$figure');
  }

  /// `GHS 27.03` — what [dollars] is worth in the money the photographs are
  /// priced in, or null when that cannot be said honestly.
  ///
  /// A chosen App Store price is in dollars, and on a Ghanaian storefront
  /// Apple will bill cedis at its own rate. So a button saying only `$2.00`
  /// asks somebody deciding whether to pay to convert in their head, and a
  /// button saying only a cedi figure would be a number Apple never prints.
  /// Both, with this one marked approximate by its caller: it unwinds the
  /// platform's administered rate, which is the same rate the server quotes
  /// `chargedLocal` from, not Apple's.
  ///
  /// Null rather than a guess when there is no rate configured, and null when
  /// the two would be the same money — a dollar-priced basket read out twice
  /// is noise.
  ///
  /// The rate is dollars per unit, as `ios_fx_rates` holds it and as
  /// [snapToLadder] reads it, so this divides where that multiplies.
  /// **The currency is the basket's, never a default.** This took `'GHS'`
  /// when the caller said nothing, so a creator pricing in naira had their
  /// own total converted into cedis and labelled as such — a number that was
  /// wrong by the rate between two currencies neither of them had chosen.
  /// An empty code means nothing is known about the basket, and nothing is
  /// what gets printed.
  ///
  /// Written through [Money], so the figure reads `GH₵ 27.03` exactly as it
  /// does on every badge rather than `GHS 27.03` — one money, spelled one
  /// way, wherever it appears.
  static String? localEquivalent(double dollars, String currency) {
    final code = currency.trim().toUpperCase();
    if (dollars <= 0 || code.isEmpty || code == 'USD') return null;
    final rate = AppConfigRepository.current.iosFxRates[code];
    if (rate == null || rate <= 0) return null;
    return Money.format(dollars / rate, code);
  }

  /// Stand in for StoreKit. **Tests only** — there is no iPhone under
  /// `flutter test`, so without this the arithmetic over Apple's prices is
  /// the one part of a chosen-price basket that nothing checks, and it is the
  /// part that is money.
  @visibleForTesting
  static void primeStoreKitPrices(Map<String, StorePrice> prices) {
    _storeKitPrices
      ..clear()
      ..addAll(prices);
    _asked
      ..clear()
      ..addAll(prices.keys);
  }

  static void _ask(String productId) {
    // Off an iPhone there is no StoreKit to ask and the dollar figure is all
    // there is. `appStoreHere` rather than the platform alone: with photo IAP
    // switched off, nothing here is what anybody is charged.
    if (!PhotoPaymentRail.appStoreHere) return;
    if (!_asked.add(productId)) return;
    IosStore.instance.detailsFor({productId}).then((prices) {
      final price = prices[productId];
      if (price == null || price.display.isEmpty) {
        // A chosen price whose product is missing, unpriced, unlocalised or
        // unreviewed — StoreKit reports all four the same way. The badge
        // keeps the dollar figure, which is still the amount the server will
        // charge, and the checkout is where it becomes a real problem.
        debugPrint('[IAP] $productId has no App Store price; '
            'showing the dollar amount. Run scripts/asc_products.py --audit');
        return;
      }
      _storeKitPrices[productId] = price;
      revision.value++;
    });
  }

  /// Whether prices here need adjusting before they are shown.
  ///
  /// Delegates to [PhotoPaymentRail.appStoreHere] rather than re-testing the
  /// platform and the switch, because a second copy of that predicate is a
  /// second thing to keep in step with the rail that actually charges people.
  static bool get applies =>
      PhotoPaymentRail.appStoreHere &&
      AppConfigRepository.current.iosPriceMarkupPercent > 0 &&
      // Nothing to add when the creator carries the whole commission: the
      // buyer is charged the asked price, so the badge is already the truth.
      AppConfigRepository.current.iosCommissionBuyerSharePercent > 0;

  /// What each photo in the basket being checked out costs, by photo id.
  ///
  /// **The charge is a basket figure, and a badge is a photo figure.** Apple
  /// sells the whole basket at one price point, so the amount charged is not
  /// the sum of anything until it is split back out — and a screen showing
  /// seven badges above a total that is not their sum is the confusion this
  /// whole flow keeps producing.
  ///
  /// So when a basket is quoted, [AppStoreTotal] splits the charge across its
  /// photos and leaves the shares here. They **sum exactly** to the total on
  /// the button: the split is by largest remainder, not by rounding each one
  /// and hoping.
  ///
  /// Null outside a checkout, and for any photo not in the basket — browsing
  /// a grid there is no basket to divide, so [of] falls back to grossing the
  /// creator's price up.
  static Map<String, double>? _shares;

  /// Publish the split for the basket on screen. Null clears it.
  static void shareBasket(Map<String, double>? shares) {
    _shares = (shares == null || shares.isEmpty) ? null : shares;
  }

  /// This photo's share of the basket charge, if it is in the basket.
  static double? shareOf(String? photoId) =>
      photoId == null ? null : _shares?[photoId];

  /// `price` as it should be shown, in the creator's own currency.
  ///
  /// **Division, not multiplication, and the difference is somebody's money.**
  /// The configured percentage is the share taken out of *what the buyer is
  /// charged*, not a surcharge added to what the creator asked for. Adding 30%
  /// and then having 30% taken off leaves 91% — a 9% shortfall the platform
  /// would be funding on every sale, and a badge that under-states the charge.
  /// `price / 0.70` is the amount from which a 30% cut leaves the creator
  /// whole. This mirrors `ios_markup` in `main/app/services/ios_iap.py`, which
  /// is what the server will actually charge; the two must not drift.
  ///
  /// **Not rounded to anything pretty.** It used to round to the nearest whole
  /// unit on the grounds that `GHS 7.14` on a thumbnail is noise, which cost 14
  /// pesewas of honesty and, worse, meant the badges no longer summed to the
  /// total: seven photos reading `GHS 7` sat under a button reading `GHS 50`,
  /// and the only way to reconcile them was to know about a rounding nobody
  /// had mentioned.
  ///
  /// **But it is snapped to Apple's ladder**, which is a different thing and
  /// the whole point. Apple sells price points, not amounts, so a basket is
  /// charged the rung *above* its grossed-up total. Grossing up and stopping
  /// drew a figure about a cedi under what the sheet would say — GHS 50 as
  /// GHS 58.82 against a charge of GHS 59.85 — and a buyer comparing the two
  /// has no way to tell which is wrong. See [snapToLadder].
  static double of(double price) {
    if (!applies) return price;
    final config = AppConfigRepository.current;
    final grossed = grossUp(
      price,
      config.iosPriceMarkupPercent,
      config.iosCommissionBuyerSharePercent,
    );
    return snapToLadder(grossed, config.iosPriceRungs, config.iosFxRates);
  }

  /// `amount`, in the creator's currency, raised to the rung Apple will charge.
  ///
  /// The last step of the server's `ios_iap.quote`, done here so a price can be
  /// drawn without asking the server about it — a feed draws dozens, and a
  /// round trip per badge is not a thing that can exist.
  ///
  /// Three conversions, in the order the server does them: into the ladder's
  /// currency at the administered rate, up to the first rung at or above that,
  /// and back out again. Rounding is always **up**, never to nearest, because
  /// that is what the server does and a figure under the charge is the bug
  /// being fixed.
  ///
  /// **Returns `amount` untouched whenever the answer would be a guess** — no
  /// ladder (a server too old to publish one), no rate for this currency, or a
  /// basket off the top of the ladder. That leaves the old behaviour: a price
  /// slightly under the charge, which is wrong but was wrong before and is
  /// never wrong in the direction of over-charging somebody on screen.
  ///
  /// ## One photo is exact; a basket is not, and cannot be
  ///
  /// The rung applies to the **basket total**, and snapping each badge
  /// separately rounds up several times instead of once — three GHS 50 photos
  /// read GHS 59.85 each but are charged one rung on GHS 150, which lands
  /// under their sum. So badges now err slightly *above* the total rather than
  /// below it. That is the right direction and it is still only an
  /// approximation: the Buy button takes its figure from the server's own
  /// quote and is the only number that is ever exact for a basket.
  static double snapToLadder(
    double amount,
    List<int> rungsInCents,
    Map<String, double> fxRates, [
    String currency = 'GHS',
  ]) {
    if (amount <= 0 || rungsInCents.isEmpty) return amount;

    // One unit of this currency in dollars. The ladder is itself dollars, so
    // its own currency needs no rate and is never looked up — the same
    // exemption `to_ladder_currency` makes.
    final code = currency.trim().toUpperCase();
    final rate = code == 'USD' ? 1.0 : fxRates[code];
    if (rate == null || rate <= 0) return amount;

    // Cents, which is what the rungs are, and ceiled: a basket worth
    // 388.0001c must not be sold as the 388c product.
    final wanted = (amount * rate * 100).ceil();
    for (final rung in rungsInCents) {
      if (rung >= wanted) return (rung / 100) / rate;
    }
    // Off the top of the ladder. The server will refuse this basket outright,
    // and a price invented here would not make it buyable.
    return amount;
  }

  /// The arithmetic on its own, with no opinion about the device.
  ///
  /// Split out so it can be tested: `applies` is false in a host test — there
  /// is no iPhone under `flutter test` — so [of] can only ever be exercised
  /// along its pass-through branch, and the money would go unchecked.
  /// `percent` is Apple's commission; `buyerSharePercent` is how much of it
  /// the buyer carries. **The gross-up is the product of the two**, which is
  /// the whole correction here: grossing up by the commission alone priced
  /// every badge as though the buyer bore all of it, so a 50/50 split drew
  /// GHS 7.14 over a charge of GHS 6.32 and a creator-borne one drew GHS 7.14
  /// over GHS 5.52. The badge was the only figure on screen that had not been
  /// told who was paying.
  ///
  /// Mirrors `ios_markup` in `main/app/services/ios_iap.py` term for term —
  /// that is what will actually be charged, and the two must not drift.
  static double grossUp(double price, int percent,
      [int buyerSharePercent = 100]) {
    // Guarded at both ends the way the server guards it: at or above 100 the
    // division would blow up or flip the sign, which is what a typo in an
    // admin form produces, and a free photo stays free.
    if (price <= 0 || percent <= 0 || percent >= 100) return price;
    final share = (percent / 100) * (buyerSharePercent.clamp(0, 100) / 100);
    if (share <= 0) return price;
    return price / (1 - share);
  }
}

/// What a basket costs in the buyer's own storefront, as Apple prices it.
///
/// Both halves are needed by the button: [display] is what it says, and
/// [amount] with [currencyCode] is what the cedi equivalent beside it is
/// worked out from — which can only be done when the charge is in dollars,
/// since that is the only rate the platform administers.
class StoreTotal {
  const StoreTotal({
    required this.amount,
    required this.currencyCode,
    required this.display,
  });

  final double amount;
  final String currencyCode;
  final String display;
}
