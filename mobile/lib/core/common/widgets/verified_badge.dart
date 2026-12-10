import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/common/widgets/verification_badges.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';

/// The verified tick. One widget, so there is one of it.
///
/// It was drawn at six call sites in **three different colours** — `infoBlue`
/// on the creator profile, the public profile and the chat room tile,
/// `accentGold` in search, the portfolio editor and the verification form —
/// which meant the same claim about the same account changed colour depending
/// on which screen you reached it from. A badge that is not consistent is not
/// a badge; it reads as two unrelated marks.
///
/// Green, because that is the brand accent (`accentGold` is #1D9E75 — the
/// token kept its name through the rebrand) and because blue is the tick every
/// other platform uses for something they verify differently from us. The
/// shade follows the ground it sits on: see [AppThemeExtension.accentOnGround],
/// since the lighter green does not carry enough contrast on a light page.
///
/// **One widget, and now more than one mark.** Verification has categories —
/// an ID checked against a Ghana Card, a studio under contract and a press
/// account are three different claims — so a creator carries the slug of the
/// category an admin put them in, and that decides the glyph and the colour.
/// Pass [category] wherever the payload has it. Without one, or with a slug
/// this build has never heard of, it is the plain green tick it has always
/// been: see `VerificationBadges`.
///
/// Nothing is drawn when [isVerified] is false, so callers can hand it the
/// flag rather than wrapping it in an `if` each time.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({
    super.key,
    this.isVerified = true,
    this.category,
    this.size,
    this.semanticLabel,
    this.onImage = false,
  });

  /// Whether to draw anything at all.
  final bool isVerified;

  /// Which kind of verification this is — the category slug the creator's
  /// payload carried. Null is the plain tick, which is what every verified
  /// account wore before categories existed and still wears until an admin
  /// sorts them.
  final String? category;

  /// Overrides the default glyph size. Call sites vary from a 14sp tick beside
  /// a chat name to an 18sp one in a page title; the default suits a name on a
  /// profile.
  final double? size;

  /// What a screen reader says, overriding the category's own label.
  ///
  /// Null is the right answer almost everywhere: the category *is* the
  /// specific thing, so "Press" is read out rather than "Verified" for all
  /// of them, which is the point of having categories at all.
  final String? semanticLabel;

  /// True where the badge sits over a photo rather than on the page.
  ///
  /// The colour does not change — the point of this widget is that the badge
  /// is one colour everywhere — but it picks up the same shadows the name
  /// beside it carries, because the green has to hold against whatever the
  /// photo happens to be behind it. Without them it disappears into a bright
  /// frame.
  final bool onImage;

  /// The default glyph size, in sp. Matches the name line it usually sits on.
  static const double defaultSize = 16;

  @override
  Widget build(BuildContext context) {
    if (!isVerified) return const SizedBox.shrink();
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final badge = VerificationBadges.of(
          verified: isVerified,
          category: category,
        ) ??
        VerificationBadge.fallback;
    return Semantics(
      label: semanticLabel ?? badge.label,
      child: Icon(
        VerificationBadge.glyphFor(badge.icon),
        size: (size ?? defaultSize).sp,
        // Over a photo the ground is the photo, not the page, so the shade is
        // the dark-ground one — the same green the name beside it is drawn
        // against in both themes. Only the brand accent moves with the
        // ground; a category given its own colour keeps it, which is what
        // makes the mark recognisable wherever it appears.
        color: VerificationBadge.colorFor(badge.color, ext, onImage: onImage),
        shadows: onImage
            ? const [
                Shadow(blurRadius: 12, color: Colors.black87),
                Shadow(blurRadius: 4, color: Colors.black54),
              ]
            : null,
      ),
    );
  }
}
