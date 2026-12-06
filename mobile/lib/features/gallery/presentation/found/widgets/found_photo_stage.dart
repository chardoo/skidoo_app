import 'package:flutter/material.dart';
import 'package:jperg_app/core/purchase/paid_photo_watermark.dart';
import 'package:jperg_app/components/comments/comment_sheet_scope.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/features/gallery/presentation/found/models/found_photo_actions.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_action_rail.dart';
import 'package:jperg_app/core/widgets/image_aspect.dart';
import 'package:jperg_app/core/widgets/short_photo_lift.dart';
import 'package:jperg_app/core/widgets/jperg_image.dart';
import 'package:jperg_app/core/widgets/zoomable_photo.dart';
import 'package:jperg_app/core/widgets/video_player/jperg_video_player.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_photo_meta_bar.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_visibility_badge.dart';
import 'package:jperg_app/core/purchase/photo_ownership.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_buy_pill.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_counter_pill.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// One page of the Found viewer: the media itself with the three overlays
/// that hang off its edges — visibility badge (top-left), action rail
/// (right), photographer + share/download bar (bottom).
///
/// The media is boxed to the photo's own aspect ratio so the overlays hug the
/// image rather than the screen, which is what makes the letterboxed look in
/// the design work for both portrait and landscape shots.
class FoundPhotoStage extends StatelessWidget {
  const FoundPhotoStage({
    super.key,
    required this.photo,
    required this.isActive,
    this.showSocialActions = true,
    this.purchaseGated = false,
    this.selection,
    this.counter,
    this.onZoomChanged,
  });

  final Photo photo;

  /// Whether the rail's contents follow the photo's price and visibility —
  /// true only in Found you. See [FoundPhotoActions].
  final bool purchaseGated;

  /// Non-null shows the "GHS 20 | Buy" pill for a priced, unowned photo, and
  /// toggles this photo in the album's selection when it is tapped.
  final PhotoSelection? selection;

  /// "3 of 16", when the app bar has given its centre over to the album name.
  /// It takes the top-left corner, which is why the visibility badge steps
  /// aside below — two pills stacked there would collide over an arbitrary
  /// photo.
  final String? counter;

  /// Whether the photo is something to react to. False where the viewer is
  /// showing someone's work rather than a photo of you — a portfolio opened
  /// while booking has nothing to like, and the rail would be acting on a
  /// sample id the picture endpoints know nothing about.
  final bool showSocialActions;

  /// False for the off-screen neighbours in the viewer's PageView — keeps
  /// their videos paused.
  final bool isActive;

  /// Fires as the photo leaves 1× and as it returns. The viewer freezes its
  /// pager in between — see [ZoomableArea].
  final ValueChanged<bool>? onZoomChanged;

  /// Shape used for the first frame of a record the server sent no dimensions
  /// for. It is a starting point, not the answer — a panorama is never left in
  /// a 4:3 slot — but *who* corrects it differs by medium, which is the whole
  /// of [ResolvedMediaAspect]: a photograph is measured by decoding it, and a
  /// clip can only be measured by the player that plays it.
  static const _defaultAspect = 4 / 3;

  /// Height of the video player's own bottom controls — 20 dp scrubber,
  /// timestamp row, 6 dp padding (`_BottomBar` in jperg_video_player.dart).
  static const double _videoControlsBand = 40;

  @override
  Widget build(BuildContext context) =>
      // Everything priced on this page — the Buy pill, the watermark, what the
      // rail offers — answers to whether the photo has been bought, and that
      // can change while this page is on screen: the payment runs on a route
      // pushed over it and pops back here. See [photoIsBought].
      PurchaseAware(builder: _buildStage);

  Widget _buildStage(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final bought = photoIsBought(photo);

    // Scales up out of the way when a comment sheet opens, so the photo being
    // discussed stays whole and lit above it.
    return CommentPushArea(
      child: Center(
        child: ResolvedMediaAspect(
          url: photo.url,
          // Videos do *not* measure the way photographs do, which is the whole
          // reason this is not [ResolvedAspect]: an `.mp4` is not a decodable
          // image, so resolving one fails and leaves the fallback behind. A
          // vertical clip the server sent no dimensions for was therefore boxed
          // at 4:3 and then cropped to fill it — see [ResolvedMediaAspect].
          isVideo: photo.isVideo,
          knownAspect: photo.aspectRatio,
          fallback: _defaultAspect,
          builder: (context, aspect, reportAspect) => LayoutBuilder(
            // The stage's own size, which decides whether this photo is short
            // enough to be worth lifting — see [liftedAspect]. AspectRatio
            // alone cannot know: it is handed a shape and fits it.
            builder: (context, constraints) {
              final boxAspect = liftedAspect(
                photoAspect: aspect,
                availableWidth: constraints.maxWidth,
                availableHeight: constraints.maxHeight,
              );
              final lifted = boxAspect != aspect;

              return AspectRatio(
                aspectRatio: boxAspect,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (photo.isVideo)
                      JpergVideoPlayer(
                        url: photo.url,
                        isActive: isActive,
                        autoPlay: true,
                        loop: true,
                        // The same rule the photograph below follows, and for
                        // the same reason. `cover` was unconditional here,
                        // which made the box's shape load-bearing without
                        // anything guaranteeing it was right: a clip boxed on
                        // the 4:3 fallback had its top and bottom thrown away
                        // to fill a shape it was never that of.
                        //
                        // Lifted, the box is deliberately not the clip's shape
                        // and filling it is the point — that trade is bounded
                        // at a tenth of the width by [liftedAspect]. Unlifted,
                        // the box *is* the clip's shape, so the two fits agree
                        // — except in the moment before the player reports,
                        // where `contain` shows the whole frame instead of
                        // cropping into a guess and then jumping.
                        fit: lifted ? BoxFit.cover : BoxFit.contain,
                        // Only the player knows how tall this clip is. The box
                        // above re-shapes itself when it says.
                        onAspectResolved: reportAspect,
                        showControls: true,
                        backgroundColor: ext.mediaLetterbox,
                        listenToPauseNotifier: true,
                      )
                    else
                      // Pinch or double-tap to look closer: this is where someone
                      // decides whether the face in a crowd shot is theirs, and at
                      // screen size it often isn't decidable. The zoom is bounded
                      // by the photo's own box, so the magnified image stays under
                      // the overlays that hang off its edges rather than sliding
                      // out over the letterbox.
                      ZoomableArea(
                        isActive: isActive,
                        resetToken: photo.id,
                        onZoomChanged: onZoomChanged,
                        // The mark, over the zoom rather than inside it, and
                        // growing with it. Inside, it travelled with the
                        // photograph, so at 4× in a corner the logo was off
                        // the visible window — pinch, pan, screenshot, and the
                        // paid photo was clean. Pinned but held at one size it
                        // was still beatable: the window shows a quarter as
                        // much picture at 4×, so the mark covered a quarter as
                        // much of it. This one is pinned *and* scales.
                        overlayBuilder: (_, scale) => PaidPhotoWatermark(
                          price: photo.price,
                          isPurchased: bought,
                          scale: scale,
                          child: const SizedBox.expand(),
                        ),
                        child: JpergImage(
                          imageUrl: photo.url,
                          ladder: photo.ladder,
                          blurhash: photo.blurhash,
                          // Identical to `cover` once the box is the photo's own
                          // shape, which is the steady state. It differs only in
                          // the moment before an unmeasured photo resolves, and
                          // there `contain` shows the whole frame rather than
                          // cropping into it and then jumping.
                          //
                          // A lifted box is deliberately *not* the photo's shape,
                          // and there `contain` would put the letterbox back inside
                          // the taller box and gain nothing — so it fills instead,
                          // losing the strip of width the lift traded away.
                          fit: lifted ? BoxFit.cover : BoxFit.contain,
                          semanticLabel: 'Found photo',
                          placeholder: (_, __) => const JpergImagePlaceholder(),
                          errorWidget: (_, __, ___) =>
                              const JpergImagePlaceholder(),
                        ),
                      ),

                    // The mark for a still lives on the zoom itself, above —
                    // it has to know how far the photo has been zoomed, and
                    // only the thing doing the zooming knows that. Video is
                    // not marked at all, so there is nothing to draw here.

                    // Everything below is chrome over the photo, and all of it
                    // goes while a comment sheet is open — see [CommentSheetHide].
                    // The band above the sheet is media and nothing else, the same
                    // as it is on the feeds.
                    Positioned(
                      left: AppSpacing.md.w,
                      top: AppSpacing.md.h,
                      child: CommentSheetHide(
                        child: counter == null
                            ? FoundVisibilityBadge(isPublic: photo.isPublic)
                            : FoundCounterPill(label: counter!),
                      ),
                    ),

                    // "GHS 20 | Buy". Sits above the action rail, which is centred
                    // down the right edge rather than pinned to the top, so the two
                    // do not meet.
                    // Gone the moment the photo is paid for, rather than the
                    // next time the album is fetched: a Buy pill on a photo
                    // somebody has just bought reads as a second charge.
                    if (selection != null && photo.price > 0 && !bought)
                      Positioned(
                        right: AppSpacing.md.w,
                        top: AppSpacing.md.h,
                        child: CommentSheetHide(
                          child: FoundBuyPill(
                            photo: photo,
                            selection: selection!,
                          ),
                        ),
                      ),

                    // Nothing on offer means no rail, not an empty column: an
                    // unbought photo in Found you has no reactions of any kind, and
                    // the space belongs to the photo.
                    if (showSocialActions &&
                        FoundActionRail.actionsFor(photo, gated: purchaseGated)
                            .anyInRail)
                      Positioned(
                        right: AppSpacing.md.w,
                        top: AppSpacing.sm.h,
                        bottom: AppSpacing.huge.h,
                        child: Align(
                          alignment: const Alignment(0, -0.1),
                          // The rail is sized to the *photo*, and a wide landscape
                          // shot leaves it very little height — scaleDown keeps every
                          // action reachable instead of clipping the bottom one off.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: CommentSheetHide(
                              child: FoundActionRail(
                                key: ValueKey('found_actions_${photo.id}'),
                                photo: photo,
                                purchaseGated: purchaseGated,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Cleared of the player's own controls on video: the scrubber and
                    // timestamps are anchored to the same bottom edge, so a meta bar
                    // at 0 covers the progress bar and swallows the drags that seek.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: photo.isVideo ? _videoControlsBand.h : 0,
                      child: CommentSheetHide(
                        child: FoundPhotoMetaBar(
                            photo: photo, purchaseGated: purchaseGated),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
