import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jperg_app/core/common/widgets/reaction_pop.dart';
import 'package:jperg_app/core/theme/app_icons.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/common/reaction_feedback.dart';
import 'package:jperg_app/core/utils/responsive.dart';

/// One button in an action rail over media: an icon with its count underneath,
/// both shadowed so they stay legible on any photo, and a press-scale so the
/// tap has some weight to it.
///
/// The single button primitive for every reaction surface drawn over media —
/// the home feed's full-bleed card, the Found tab's photo viewer, and the
/// gallery viewer's bottom bar. Assemble a rail out of [MediaReactionRail]
/// rather than reaching for this directly: the rail owns which glyph a
/// reaction uses and what it looks like once active, which is the part that
/// used to drift between screens.
class MediaRailAction extends StatefulWidget {
  const MediaRailAction({
    super.key,
    required this.icon,
    this.iconColor = Colors.white,
    this.label,
    required this.onTap,
    this.busy = false,
    this.enabled = true,
    this.labelColor,
    this.semanticLabel,
    this.iconSize,
    this.assetIcon,
    this.tapTargetSize,
    this.active = false,
  });

  final IconData icon;
  final Color iconColor;

  /// Count shown under the icon. Null renders the icon alone — used where
  /// there is genuinely no count rather than showing a hardcoded zero.
  final String? label;

  /// Colour of that count. Defaults to white, which is what every live action
  /// wants over media. An action drawn as unavailable passes its own so the
  /// count dims along with the glyph rather than staying bright above it.
  final Color? labelColor;

  /// False draws the action but takes the interaction away: no press-scale,
  /// and the tap does nothing at all. It still occupies its place in the rail
  /// and still absorbs the tap, so a press near it doesn't fall through to
  /// whatever is behind — an unavailable action is stated, not hidden.
  final bool enabled;

  final VoidCallback onTap;

  /// Shows a small spinner in place of the icon while an async action (e.g.
  /// the external share round trip) is in flight.
  final bool busy;

  final String? semanticLabel;

  /// Glyph size, before rounding. Defaults to 24 — see [_MediaRailActionState].
  final double? iconSize;

  /// A supplied glyph to draw instead of [icon].
  ///
  /// Design's own engagement set — see [EngagementIcons]. The icon-font glyph
  /// is still required and is what an *active* reaction falls back to, since
  /// the supplied set has rest states only.
  final String? assetIcon;

  /// Pads the glyph out to a fixed square so a row of these keeps a finger-
  /// sized tap target even where the icons themselves are small. Null leaves
  /// the target the size of the glyph, which is what a vertical rail wants.
  final double? tapTargetSize;

  /// Whether the reaction is on — liked, saved.
  ///
  /// Drives the pop and the tap that goes with it: the glyph overshoots and
  /// settles the moment this turns true, and the device taps and clicks. Not a
  /// style flag — the caller already colours and fills the glyph itself — but
  /// the *transition*, which is the part a tap needs acknowledging. Without it
  /// a like was a silent colour swap on a glyph under the thumb that had just
  /// hidden it. See [ReactionPop].
  final bool active;

  /// The glyph, at the size it is actually drawn.
  ///
  /// Rounded here for the same reason [_MediaRailActionState._size] rounds:
  /// an icon font rasterised at a fraction of a pixel comes out soft. One
  /// expression, so a caller measuring this control and the control itself
  /// cannot disagree.
  static double glyphSize([double? iconSize]) =>
      (iconSize ?? 24.sp).roundToDouble();

  /// How far this control's edge sits outside its glyph.
  ///
  /// Zero without a [tapTargetSize] — the control is then exactly its glyph,
  /// which is what a vertical rail draws. With one, the glyph is centred in a
  /// finger-sized square and there is dead space either side of it.
  ///
  /// **Which matters whenever two of these are lined up and only one is
  /// padded.** The viewer's download is a padded 44, the reactions on the
  /// rail above it are bare 24s, and both are flush to the same right-hand
  /// inset — so the download's *glyph* sat ten points inside the column of
  /// glyphs it was supposed to line up with. Not enough to look like a bug,
  /// exactly enough to look untidy. The fix is to overhang by this much; the
  /// arithmetic belongs here, beside the sizes it is made of.
  static double overhang({double? tapTargetSize, double? iconSize}) {
    if (tapTargetSize == null) return 0;
    final box = math.max(tapTargetSize, kMinTapTarget);
    return math.max(0, (box - glyphSize(iconSize)) / 2);
  }

  @override
  State<MediaRailAction> createState() => _MediaRailActionState();
}

class _MediaRailActionState extends State<MediaRailAction>
    with TickerProviderStateMixin {
  /// The press: a small dip under the finger, released on tap-up. Says the
  /// touch landed, and says nothing about what it did.
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 100),
    lowerBound: 0.85,
    upperBound: 1.0,
    value: 1.0,
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  /// A tight drop shadow, offset, rather than a halo.
  ///
  /// This used to be a 4 px blur at 45 % black with no offset: a blurred copy
  /// of the glyph in every direction at once, which thickens the stroke and
  /// reads as an icon slightly out of focus. A shadow that falls *somewhere*
  /// is what every native rail uses — one pixel down and two of blur separates
  /// a white glyph from a bright photo without softening its edges.
  static const _shadows = [
    Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1)),
  ];

  /// The glyph, at a whole number of logical pixels.
  ///
  /// Rounded deliberately. `.sp` lands on a fraction for most devices — 24 sp
  /// is 26.46 on a 430 pt phone — and an icon font rasterised at a fractional
  /// size sits between the pixel grid and comes out soft. Rounding is the
  /// difference between a crisp glyph and a faintly smeared one, and costs at
  /// most half a pixel of size.
  ///
  /// 24 rather than the 28 it was: the rail sits over somebody's photograph,
  /// and at 28 the five glyphs were the loudest thing on the screen.
  double get _size => MediaRailAction.glyphSize(widget.iconSize);

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final glyph = widget.busy
        ? SizedBox(
            width: size * 0.8,
            height: size * 0.8,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: widget.iconColor),
          )
        : widget.assetIcon != null
            ? AppSvgIcon(
                widget.assetIcon!,
                size: size,
                color: widget.iconColor,
                shadows: _shadows,
              )
            : Icon(widget.icon,
                color: widget.iconColor, size: size, shadows: _shadows);

    final inert = widget.busy || !widget.enabled;

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel ?? widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: inert ? null : (_) => _press.reverse(),
        onTapUp: inert
            ? null
            : (_) {
                _press.forward();
                // This control wraps its own [ReactionPop], so a change to
                // `active` arriving after this tap is this tap's. One that
                // arrives without a tap — a patched row, a recycled widget —
                // is nobody's, and stays silent.
                ReactionFeedback.arm();
                widget.onTap();
              },
        onTapCancel: () => _press.forward(),
        // Two scales, multiplied by nesting: the press dip belongs to the
        // whole control, the pop to the glyph alone — a count that leapt
        // half its size and back would pull the eye off the thing that
        // changed.
        child: ScaleTransition(
          scale: _press,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.tapTargetSize != null)
                SizedBox(
                  // Floored here rather than at the call sites, so a caller
                  // asking for a compact button gets a compact *glyph* and
                  // not a target a thumb misses. The album's download asked
                  // for `32.r`, which is 25pt on an iPhone SE.
                  width: math.max(widget.tapTargetSize!, kMinTapTarget),
                  height: math.max(widget.tapTargetSize!, kMinTapTarget),
                  child: Center(
                      child: ReactionPop(active: widget.active, child: glyph)),
                )
              else
                ReactionPop(active: widget.active, child: glyph),
              if (widget.label != null) ...[
                SizedBox(height: 3.h),
                Text(
                  widget.label!,
                  style: TextStyle(
                    color: widget.labelColor ?? Colors.white,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w500,
                    // Same treatment as the glyph above it, so the pair reads
                    // as one control rather than a sharp number under a soft
                    // icon.
                    shadows: _shadows,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
