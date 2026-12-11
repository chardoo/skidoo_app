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

  /// The badge's overall size, in sp — the seal's width, or the diameter of
  /// the disc a category mark sits in.
  ///
  /// **22, and the number is a floor rather than a preference.** It was 18,
  /// which is within a couple of points of the names it sits beside — 14sp
  /// on a feed card, 16 on a creator profile, 18 on a public one — so the
  /// mark read as a punctuation glyph in the text rather than as a thing the
  /// platform was asserting. A badge the same height as the capital letters
  /// next to it is not a badge; it is a full stop.
  ///
  /// A badge is also a *target* in the places it explains itself, and 18sp
  /// is under every tap-size guideline there is.
  ///
  /// Still one number for every surface. The alternative — scaling it to
  /// whatever text happens to be beside it — makes the same claim look
  /// different on every screen, which is the thing this widget was written
  /// to stop. A caller that genuinely needs another size passes [size].
  static const double defaultSize = 22;

  /// How much of the disc the glyph occupies.
  ///
  /// Material icons already carry their own padding, so a glyph drawn at the
  /// full diameter touches the edges and the disc stops reading as a disc.
  /// Two thirds leaves a ring of colour around it, which is what makes the
  /// thing look like a badge rather than a coloured square with a hole.
  ///
  /// 0.68 rather than 0.64: the glyph is the part anybody actually reads —
  /// a camera, a shield — and the ring only has to be visible, not wide. At
  /// the smaller ratio a category mark spent a third of its diameter on
  /// nothing.
  static const double _glyphRatio = 0.68;

  /// The shadow a badge carries over a photograph.
  ///
  /// The same pair the name beside it uses, so the two sit on one plane. On
  /// the disc it goes under the whole shape rather than on the glyph: a
  /// shadow on a white glyph already surrounded by colour does nothing
  /// except muddy it.
  static const List<Shadow> _shadows = [
    Shadow(blurRadius: 12, color: Colors.black87),
    Shadow(blurRadius: 4, color: Colors.black54),
  ];

  @override
  Widget build(BuildContext context) {
    if (!isVerified) return const SizedBox.shrink();
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final badge = VerificationBadges.of(
          verified: isVerified,
          category: category,
        ) ??
        VerificationBadge.fallback;

    // Over a photo the ground is the photo, not the page, so the shade is the
    // dark-ground one — the same green the name beside it is drawn against in
    // both themes. Only the brand accent moves with the ground; a category
    // given its own colour keeps it, which is what makes the mark
    // recognisable wherever it appears.
    final color =
        VerificationBadge.colorFor(badge.color, ext, onImage: onImage);
    final extent = (size ?? defaultSize).sp;
    final glyph = VerificationBadge.glyphFor(badge.icon);

    return Semantics(
      label: semanticLabel ?? badge.label,
      child: VerificationBadge.isSelfContained(badge.icon)
          // The seal is its own container: the colour is the shape and the
          // tick is knocked out of it. Putting that inside a disc would be a
          // badge drawn on top of a badge.
          ? Icon(
              glyph,
              size: extent,
              color: color,
              shadows: onImage ? _shadows : null,
            )
          // Everything else is an ordinary pictogram, and bare it reads as a
          // stray icon sitting after a name rather than as a claim the
          // platform is making. The colour becomes the ground and the glyph
          // rests in it, so every category mark carries the same weight as
          // the seal.
          : Container(
              width: extent,
              height: extent,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: onImage
                    ? [
                        for (final shadow in _shadows)
                          BoxShadow(
                            color: shadow.color,
                            blurRadius: shadow.blurRadius,
                          ),
                      ]
                    : null,
              ),
              child: Icon(
                glyph,
                size: extent * _glyphRatio,
                // White on every one of them. The colours in [colorFor] are
                // all mid-dark enough to carry it, and a glyph that changed
                // shade per category would make the set look like marks from
                // different systems.
                color: Colors.white,
              ),
            ),
    );
  }
}
