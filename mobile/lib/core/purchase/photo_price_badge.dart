import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/theme/app_radius.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/theme/app_icons.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';
import 'package:jperg_app/core/purchase/money.dart';

/// The amount on a photo that has to be bought — "GHS 20".
///
/// A solid amber pill with dark text, not the dark scrim of
/// [FoundVisibilityBadge]: the design gives price its own weight, and a price
/// is the one label on a photo that has to survive being glanced past. The
/// colour is the existing `publicAmber` token, which is what the design uses.
///
/// [muted] is the deselected state — the photo is still priced, but it is not
/// being bought, so the badge recedes rather than disappearing. Removing it
/// would make a deselected paid photo look free.
class PhotoPriceBadge extends StatelessWidget {
  const PhotoPriceBadge({
    super.key,
    required this.price,
    this.currency,
    this.photoId,
    this.iosPriceCents,
    this.iosProductId,
    this.muted = false,
    this.compact = false,
  });

  final double price;

  /// What kind of number [price] is — the creator's own currency, off the
  /// photograph. Empty or null reads as the platform's home currency, which
  /// is what every photo uploaded before the server recorded one holds.
  ///
  /// **Pass it wherever the photo is in hand.** A badge given only the number
  /// labels it `GH₵`, and a dollar price drawn as cedis is wrong by a factor
  /// of fourteen rather than by a symbol.
  final String? currency;

  /// Which photo this is, so the badge can show its share of a basket being
  /// checked out. Optional: a grid with no basket behind it has none.
  final String? photoId;

  /// The album's chosen App Store price and the product that charges it,
  /// straight off the photo. Null on an album that has none.
  ///
  /// **Pass them wherever the photo is in hand**, which is everywhere this
  /// badge is drawn. A badge given only [price] falls back to grossing that
  /// up and snapping it to a rung — right for an album with no chosen price
  /// and wrong, by Apple's commission, for one that has.
  final int? iosPriceCents;
  final String? iosProductId;

  final bool muted;

  /// Filmstrip sizing — same pill, smaller.
  final bool compact;

  /// The badge form: "GHS 20", not "GHS 20.00".
  ///
  /// A tag on a thumbnail is a glance, and two decimal places of nothing is
  /// noise at 11sp. Real pesewas still show.
  ///
  /// On an iPhone the figure is the App Store one — see [IosDisplayPrice].
  /// This is the chokepoint for that, and the reason it lives in the formatter
  /// rather than at the eight widgets that draw a price: a badge that showed
  /// the bare price would sit next to a Buy button quoting a larger one.
  /// [photoId] lets a badge show this photo's share of a quoted basket
  /// rather than its own grossed-up price — see [IosDisplayPrice.shareOf].
  /// Without it the badges on a checkout screen do not add up to the button
  /// above them, which is the thing everybody tries to do first.
  ///
  /// ## The creator's money, on every rail
  ///
  /// **A photograph costs what its creator charges, and the badge says so in
  /// their currency wherever it is drawn** — an album shot in Accra reads
  /// `GH₵ 76.77` on an iPhone in Accra exactly as it does on the web. That is
  /// not a conversion done here: the server resolves the album's App Store
  /// rung into the creator's own money and sends both the amount and the
  /// code, so this only writes down what it was told. See
  /// `main/app/utils/photo_price.py`.
  ///
  /// It used to answer Apple's own localised string for a photo with a chosen
  /// price, on the reasoning that the badge should match the payment sheet.
  /// That put one price on the photograph and a different currency on
  /// everything around it — the album card, the creator's own pricing screen,
  /// the earnings that sale produces — and made the screen disagree with
  /// itself about what the thing costs. The dollar figure Apple takes now
  /// appears in exactly one place, the basket total, beside the local one;
  /// see [AppStoreTotal].
  ///
  /// A creator already working in dollars needs none of this and gets none of
  /// it: their currency *is* the ladder's, so there is one figure and it is
  /// never written twice.
  static String format(
    double price, {
    String? currency,
    String? photoId,
    int? iosPriceCents,
    String? iosProductId,
  }) {
    final shown = IosDisplayPrice.shareOf(photoId) ?? IosDisplayPrice.of(price);
    return Money.tag(shown, currency);
  }

  /// The checkout form: "GHS 120.00", always two decimals.
  ///
  /// Deliberately different from [format], because the design draws them
  /// differently and it is right to: this is the amount about to be charged,
  /// and an amount someone is being asked to approve should look like money
  /// rather than like a label.
  ///
  /// Adjusted on the App Store rail for the same reason as [format]. This is
  /// what the button says until the server's own quote arrives, so leaving it
  /// bare would make the figure jump upward the moment it did.
  static String formatTotal(double amount, [String? currency]) =>
      Money.format(IosDisplayPrice.of(amount), currency);

  @override
  Widget build(BuildContext context) {
    // Rebuilt when Apple answers with a localised price, so a badge that drew
    // the dollar fallback on first paint corrects itself rather than waiting
    // for the grid to scroll. Costs nothing on an album with no chosen price:
    // the notifier never fires.
    return ValueListenableBuilder<int>(
      valueListenable: IosDisplayPrice.revision,
      builder: (context, _, __) => _pill(context),
    );
  }

  Widget _pill(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final text = format(
      price,
      currency: currency,
      photoId: photoId,
      iosPriceCents: iosPriceCents,
      iosProductId: iosProductId,
    );

    return Semantics(
      label: 'Costs $text',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: (compact ? AppSpacing.xs : AppSpacing.sm).w,
          vertical: (compact ? 1 : AppSpacing.xs).h,
        ),
        decoration: BoxDecoration(
          color:
              muted ? ext.publicAmber.withValues(alpha: 0.35) : ext.publicAmber,
          borderRadius: BorderRadius.circular(AppRadius.pill.r),
        ),
        child: Text(
          text,
          style: TextStyle(
            // Dark text on amber. The pill is light enough that white would
            // fail contrast at this size.
            color: muted
                ? Colors.black.withValues(alpha: 0.55)
                : const Color(0xFF1A1A1A),
            fontSize: (compact ? 8 : 11).sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// The tick on a photo the viewer is keeping, and the empty ring on one they
/// have marked "Not me".
class PhotoSelectionTick extends StatelessWidget {
  const PhotoSelectionTick({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;

    return Semantics(
      label: selected ? 'Selected' : 'Not selected',
      child: Container(
        width: 22.r,
        height: 22.r,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color:
              selected ? ext.accentGold : Colors.black.withValues(alpha: 0.35),
          border: Border.all(
            color: selected
                ? ext.accentGold
                : Colors.white.withValues(alpha: 0.75),
            width: 1.5,
          ),
        ),
        child: selected
            ? AppSvgIcon(AppIcons.check, size: 14.sp, color: Colors.white)
            : null,
      ),
    );
  }
}
