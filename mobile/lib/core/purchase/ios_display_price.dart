import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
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
  /// **Not rounded.** It used to round to the nearest whole unit on the
  /// grounds that `GHS 7.14` on a thumbnail is noise, which cost 14 pesewas of
  /// honesty and, worse, meant the badges no longer summed to the total: seven
  /// photos reading `GHS 7` sat under a button reading `GHS 50`, and the only
  /// way to reconcile them was to know about a rounding nobody had mentioned.
  static double of(double price) {
    if (!applies) return price;
    final config = AppConfigRepository.current;
    return grossUp(
      price,
      config.iosPriceMarkupPercent,
      config.iosCommissionBuyerSharePercent,
    );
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
