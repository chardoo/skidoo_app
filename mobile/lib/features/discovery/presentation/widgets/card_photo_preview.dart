import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/widgets/jperg_image.dart';
import 'package:jperg_app/core/widgets/media_backdrop.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/core/widgets/video_player/jperg_video_player.dart';
import 'package:jperg_app/features/discovery/presentation/utils/feed_prefetch.dart';
import 'package:jperg_app/features/discovery/presentation/utils/media_readiness.dart';
import 'package:jperg_app/core/utils/avatar_initial.dart';

/// Full-width swipeable photo/video carousel — Instagram / TikTok style.
/// Media is always shown uncropped at its native aspect ratio (`BoxFit
/// .contain`), backed by a blurred, dimmed cover-fit copy of the same
/// media so letterbox/pillarbox gaps never show bare edges.
class PostPhotoCarousel extends StatefulWidget {
  const PostPhotoCarousel({
    super.key,
    required this.pics,
    required this.pageController,
    required this.showBlur,
    required this.onDoubleTap,
    required this.onTap,
    this.scrollable = true,
    this.cardIndex = 0,
    this.activeCardIndex,
    this.onMediaChanged,
    this.videoControlsBottomInset = 0,
    this.onVideoEnded,
    this.readiness,
    this.videoFit = BoxFit.contain,
  });

  final List<EventPicture> pics;
  final PageController pageController;
  final bool showBlur;
  final VoidCallback onDoubleTap;
  final bool scrollable;
  final VoidCallback onTap;

  /// Fires with the newly-visible slide index. Lets the parent react to *what*
  /// is on screen — the full-bleed card uses it to lift its caption clear of
  /// the video's progress bar, which only exists on video slides.
  final ValueChanged<int>? onMediaChanged;

  /// Which position this card occupies in the feed.
  final int cardIndex;

  /// Feed-level notifier for which card should be playing. Null = always play.
  final ValueNotifier<int>? activeCardIndex;

  /// How far to lift a video's scrubber off the bottom edge, so the navigation
  /// bar does not sit on top of it — see
  /// [JpergVideoPlayer.controlsBottomInset]. The card works this out, because
  /// the card is what knows whether the bar is up.
  final double videoControlsBottomInset;

  /// Fired when a video slide plays through. The card uses it to move on to
  /// the next asset — see [FullBleedEventCard].
  final VoidCallback? onVideoEnded;

  /// Which slides have settled, and so whether a forward swipe is allowed.
  ///
  /// Supplied by the card rather than made here, because the card's auto-slide
  /// has to consult the same answer — a gate that stops the reader reaching a
  /// blank slide while the card slides them onto it unprompted is no gate.
  /// Null opts out entirely: the carousel scrolls freely, which is what the
  /// standalone uses of it want.
  final MediaReadiness? readiness;

  /// How a video fills its slide.
  ///
  /// [BoxFit.contain] by default, which is this carousel's rule for
  /// photographs: anything that does not match the slide is letterboxed over
  /// its own blurred copy, and nothing is cut.
  ///
  /// **The feed overrides it to [BoxFit.cover]** — see
  /// [FullBleedEventCard] — so a clip reaches every edge there, at the cost of
  /// the sides of a vertical one. That is a decision taken with its cost
  /// known, and the override is why this is a parameter and not a constant.
  /// A *thumbnail* passes `cover` for a different reason: a grid tile is a
  /// crop by definition.
  ///
  /// The default stays `contain` because the uses that do not say otherwise —
  /// the smaller discovery card among them — are the ones where the clip is
  /// content to be read rather than a background to be filled.
  final BoxFit videoFit;

  @override
  State<PostPhotoCarousel> createState() => _PostPhotoCarouselState();
}

class _PostPhotoCarouselState extends State<PostPhotoCarousel> {
  /// Drives play/pause for all video slides in this carousel.
  final _activeIndex = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    // From the controller, not zero. A carousel opened part-way through — a
    // deep link into one photo of an album — would otherwise believe it was on
    // slide 0 until the first swipe, and the gate would hold it against a
    // boundary it had already passed.
    _activeIndex.value = widget.pageController.initialPage;
    // The slide after this one, ready before the first swipe rather than
    // after it. A carousel is built when its card reaches the screen, which
    // is the moment there is time to spare — the reader is still looking at
    // the slide it opened on.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _warmNeighbours(_activeIndex.value));
  }

  @override
  void didUpdateWidget(PostPhotoCarousel old) {
    super.didUpdateWidget(old);
    // A recycled carousel showing a different event has different neighbours.
    if (!identical(old.pics, widget.pics)) {
      _warmNeighbours(_activeIndex.value);
    }
  }

  void _warmNeighbours(int index) {
    if (!mounted) return;
    // Both directions, so swiping back is as immediate as swiping on. The one
    // just left goes on downloading even though its widget was disposed —
    // precacheImage outlives the widget tree, which is what makes returning to
    // it instant.
    warmCarouselNeighbours(context, widget.pics, index);
    _trackAround(index);
  }

  /// Watch the slide in front and the one after it settle.
  ///
  /// Only those two: they are the whole of [canAdvance]'s question. The slide
  /// behind is warmed by [warmCarouselNeighbours] above and will be tracked
  /// when it is approached.
  void _trackAround(int index) {
    final readiness = widget.readiness;
    if (readiness == null || !mounted) return;

    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    for (final at in [index, index + 1]) {
      if (at < 0 || at >= widget.pics.length) continue;
      // The *delivery* URL — the rung the slide will actually render — not the
      // stored original. Tracking the original warmed a camera-sized file that
      // nothing then asked for, and left the gate open on a download the
      // widget was still waiting for: the blurhash sat there while the rung it
      // really wanted was fetched, un-warmed, from scratch.
      final url = deliveryUrlFor(
        widget.pics[at],
        logicalWidth: width,
        devicePixelRatio: dpr,
      );
      if (url == null) continue;
      readiness.track(context, url, logicalWidth: width);
    }
  }

  /// Whether a swipe off the slide in front may land.
  ///
  /// Read live from inside the gesture rather than captured at build time, so
  /// a photo that arrives mid-drag opens the gate under the reader's thumb
  /// instead of after the next rebuild.
  bool _canAdvance() {
    final readiness = widget.readiness;
    if (readiness == null) return true;

    final index = _activeIndex.value;
    final next = index + 1;
    // Nothing to advance to — let the pager's own bounds handle the edge.
    if (next >= widget.pics.length) return true;

    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Same key the slide was tracked under — see _trackAround.
    String? urlAt(int at) => deliveryUrlFor(
          widget.pics[at],
          logicalWidth: width,
          devicePixelRatio: dpr,
        );

    return canAdvance(
      currentResolved: readiness.isResolved(urlAt(index)),
      nextResolved: readiness.isResolved(urlAt(next)),
    );
  }

  void _onPageChanged(int i) {
    _activeIndex.value = i;
    widget.onMediaChanged?.call(i);
    _warmNeighbours(i);
  }

  @override
  void dispose() {
    _activeIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: widget.pageController,
      physics: widget.scrollable
          ? (widget.readiness == null
              ? const BouncingScrollPhysics()
              : _GatedForwardPhysics(
                  canAdvance: _canAdvance,
                  currentPage: () => _activeIndex.value,
                  parent: const BouncingScrollPhysics(),
                ))
          : const NeverScrollableScrollPhysics(),
      itemCount: widget.pics.length,
      onPageChanged: _onPageChanged,
      itemBuilder: (context, index) {
        final ext = Theme.of(context).extension<AppThemeExtension>() ??
            AppThemeExtension.dark;
        final pic = widget.pics[index];
        final isLastLocked =
            widget.showBlur && index == 2 && widget.pics.length > 3;

        if (pic.isVideo) {
          return Stack(
            fit: StackFit.expand,
            children: [
              // The backdrop is the clip's own poster frame, blurred. It fills
              // the card wherever the video does not reach.
              //
              // How much that is depends on [videoFit]. On a contained slide
              // it is the band top and bottom of every vertical clip, and the
              // backdrop is the reason a whole, uncropped video can still look
              // full-bleed. On a covering one — the feed, and any thumbnail —
              // the video reaches every edge and only a hair of backdrop shows,
              // for the frame or two before the first video frame is decoded.
              //
              // Kept unconditionally for that second case: without it a
              // covering slide flashes flat colour on every swipe onto a clip.
              MediaBackdrop(
                url: pic.url,
                // Without this the bands are a flat placeholder under the
                // veil — dark — for every clip whose poster frame cannot be
                // derived. That is most of what "the video has dark edges"
                // turns out to be; see [MediaBackdrop.blurhash].
                blurhash: pic.blurhash,
                child: _SliderVideoItem(
                  url: pic.url,
                  index: index,
                  activeIndex: _activeIndex,
                  onTap: widget.onTap,
                  cardIndex: widget.cardIndex,
                  activeCardIndex: widget.activeCardIndex,
                  fit: widget.videoFit,
                  controlsBottomInset: widget.videoControlsBottomInset,
                  onEnded: widget.onVideoEnded,
                ),
              ),
              if (isLastLocked)
                _LockedOverlay(remaining: widget.pics.length - 3),
              // if (pic.owner) const _OwnerCornerRibbon(),
            ],
          );
        }

        return Semantics(
            button: true,
            label: 'Photo',
            child: GestureDetector(
              onTap: widget.onTap,
              onDoubleTap: widget.onDoubleTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaBackdrop(
                    url: pic.url,
                    // Fills the bands while the rung is in flight, instead of
                    // after it fails. A still almost always resolves, so this
                    // is a nicety here — unlike on the clip above, where it is
                    // the difference between the clip's colours and a dark
                    // rectangle.
                    blurhash: pic.blurhash,
                    // The same two the child passes, and they have to be: the
                    // backdrop holds its blur back until *this* photo has
                    // arrived, and it finds "this photo" by building the same
                    // request. A different ladder or cap is a different rung,
                    // and a wait on a file the card never fetches.
                    ladder: pic.ladder,
                    maxPhysicalWidth: feedMaxPhysicalWidth(),
                    // ── Sharp full image, uncropped — actual size, no forced fill ──
                    child: JpergImage(
                      imageUrl: pic.url,
                      ladder: pic.ladder,
                      // The same cap the warm-up used, or the card requests a
                      // rung nothing fetched — see kFeedMaxPhysicalWidth.
                      maxPhysicalWidth: feedMaxPhysicalWidth(),
                      fit: BoxFit.contain,
                      semanticLabel: 'Event photo',
                      // No ease-in on the photo itself, and this is the other
                      // half of the backdrop's wait.
                      //
                      // The image is only painted once it is decoded, so the
                      // fade had nothing to ease *from* except what sits
                      // behind it — which is a blurred copy of the same photo.
                      // Half a second of a picture dissolving up through its
                      // own blur is the "shadow of the image" that opening an
                      // album from a notification showed, and it survived the
                      // backdrop being held back: both arrived together and
                      // the ghost simply moved to the front.
                      //
                      // Swiping is unaffected. A swap keeps the outgoing photo
                      // as the placeholder (`useOldImageOnUrlChange`) and
                      // dissolves *it* out over `swapDuration`, so the slides
                      // still cross-fade — the new one is simply solid
                      // underneath while that happens, rather than two ghosts
                      // overlapping.
                      fadeInDuration: Duration.zero,
                      // A ring on the ground, never a stand-in for the photo.
                      //
                      // This used to paint the BlurHash when the row carried
                      // one: the photo's own colours, instantly, which reads
                      // well on a thumbnail and badly here, where the slot is
                      // the whole screen. Full-bleed, a BlurHash is a blurred
                      // picture of what you are waiting for — and the
                      // complaint about opening an album was exactly that, a
                      // shadow of the image appearing before the image.
                      //
                      // It was also the last of three blurs in that sequence,
                      // after the backdrop that did not wait and the fade that
                      // eased the photo up through it, and the only one still
                      // standing once those went. The slider beside this one
                      // has always used a flat ground for the same reason —
                      // see `event_image_slider`.
                      //
                      // Thumbnails keep theirs: a grid tile is small enough
                      // that a hash reads as the cell filling in rather than
                      // as the photo arriving wrong.
                      placeholder: (_, __) => Center(
                        child: CircularProgressIndicator(
                            color: ext.accentGold, strokeWidth: 2),
                      ),
                      errorWidget: (_, __, ___) =>
                          const JpergImagePlaceholder(),
                    ),
                  ),
                  if (isLastLocked)
                    _LockedOverlay(remaining: widget.pics.length - 3),
                  // if (pic.owner) const _OwnerCornerRibbon(),
                ],
              ),
            ));
      },
    );
  }
}

// ── Holding the carousel still while both slides are blank ────────────────────

/// Refuses forward motion past the slide in front while [canAdvance] says no.
///
/// Forward only. Going back is never blocked — the slide behind has been seen,
/// and the one thing a reader stuck on a spinner must always be able to do is
/// retreat to something real.
///
/// Implemented as a boundary condition rather than by swapping in
/// [NeverScrollableScrollPhysics], which would freeze both directions, and
/// rather than by snapping back after the fact, which would let the blank
/// slide appear and then yank it away. A boundary simply makes the pixels past
/// the current page unreachable: the drag meets resistance exactly where a
/// pager's own end-of-list does, which is a resistance thumbs already know.
class _GatedForwardPhysics extends ScrollPhysics {
  const _GatedForwardPhysics({
    required this.canAdvance,
    required this.currentPage,
    super.parent,
  });

  /// Asked during the gesture, not at build time, so an image that lands
  /// mid-drag opens the gate under the thumb.
  final bool Function() canAdvance;
  final int Function() currentPage;

  @override
  _GatedForwardPhysics applyTo(ScrollPhysics? ancestor) => _GatedForwardPhysics(
        canAdvance: canAdvance,
        currentPage: currentPage,
        parent: buildParent(ancestor),
      );

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final fromParent = super.applyBoundaryConditions(position, value);
    if (canAdvance()) return fromParent;

    // Where the slide in front ends. viewportFraction is 1 here, so a page is
    // exactly one viewport wide.
    final limit = currentPage() * position.viewportDimension;
    if (value > limit && value > position.pixels) {
      // Reject the whole of the forward overshoot. Returning the difference is
      // what tells the scroller "this much did not happen".
      return value - limit;
    }
    return fromParent;
  }
}

// ── Inline video player for the feed carousel ─────────────────────────────────
/// Thin stateful wrapper that listens to [activeIndex] and [activeCardIndex]
/// notifiers and forwards an [isActive] flag to [JpergVideoPlayer].

class _SliderVideoItem extends StatefulWidget {
  const _SliderVideoItem({
    required this.url,
    required this.index,
    required this.activeIndex,
    required this.onTap,
    this.controlsBottomInset = 0,
    this.onEnded,
    this.cardIndex = 0,
    this.activeCardIndex,
    this.fit = BoxFit.contain,
  });

  final String url;
  final int index;
  final ValueNotifier<int> activeIndex;
  final VoidCallback onTap;
  final int cardIndex;
  final ValueNotifier<int>? activeCardIndex;
  final BoxFit fit;

  /// Passed straight through to the player. See
  /// [JpergVideoPlayer.controlsBottomInset].
  final double controlsBottomInset;

  /// Fired when this clip plays through.
  final VoidCallback? onEnded;

  @override
  State<_SliderVideoItem> createState() => _SliderVideoItemState();
}

class _SliderVideoItemState extends State<_SliderVideoItem> {
  bool get _isSlideActive => widget.activeIndex.value == widget.index;
  bool get _isCardActive =>
      widget.activeCardIndex == null ||
      widget.activeCardIndex!.value == widget.cardIndex;

  @override
  void initState() {
    super.initState();
    widget.activeIndex.addListener(_onNotifier);
    widget.activeCardIndex?.addListener(_onNotifier);
  }

  void _onNotifier() => setState(() {});

  @override
  void dispose() {
    widget.activeIndex.removeListener(_onNotifier);
    widget.activeCardIndex?.removeListener(_onNotifier);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Outer tap fires the card's own tap (e.g. open EventPicturesPage)
      // only when the video is not yet considered "tapped" by the player.
      onTap: widget.onTap,
      behavior: HitTestBehavior.translucent,
      child: JpergVideoPlayer(
        url: widget.url,
        isActive: _isSlideActive && _isCardActive,
        autoPlay: true,
        // A looping video never ends, so it could never hand the card a moment
        // to move on from. Loops only when nobody is waiting for it to finish.
        loop: widget.onEnded == null,
        fit: widget.fit,
        showControls: true,
        controlsBottomInset: widget.controlsBottomInset,
        // The feed's sound switch lives in the navigation band, where a
        // soundtrack's does — one control, one place. See [FeedVolumeButton].
        showMuteButton: false,
        onEnded: widget.onEnded,
        // Transparent so the [MediaBackdrop] behind this slide shows through
        // the letterbox bands. The player paints this colour across its whole
        // box, so any opaque value here — themed or not — would cover the
        // backdrop completely and put the flat fill back.
        backgroundColor: Colors.transparent,
        listenToPauseNotifier: true,
      ),
    );
  }
}

// ── Locked overlay ────────────────────────────────────────────────────────────
class _LockedOverlay extends StatelessWidget {
  const _LockedOverlay({required this.remaining});
  final int remaining;
  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          color: Colors.black.withValues(alpha: 0.55),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.12),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.3), width: 1.5),
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.lock_rounded,
                    color: Colors.white, size: 24),
              ),
              const SizedBox(height: 12),
              Text('+$remaining more photos',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3)),
              const SizedBox(height: 4),
              const Text('Sign in to unlock',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Gradient placeholder ──────────────────────────────────────────────────────
class CardGradientPlaceholder extends StatelessWidget {
  const CardGradientPlaceholder({super.key, required this.name});
  final String name;

  /// Stands in for the media on a card that has none, so it fills the whole
  /// card — a background, not an overlay, which is why it has a light set at
  /// all. Same six hue families in both, just inverted in lightness so the
  /// tile belongs to the page it sits on.
  static const _darkPalette = [
    [Color(0xFF1a1a2e), Color(0xFF16213e)],
    [Color(0xFF0f3460), Color(0xFF533483)],
    [Color(0xFF1a0533), Color(0xFF3d0066)],
    [Color(0xFF001a2c), Color(0xFF003366)],
    [Color(0xFF1a0000), Color(0xFF4d0000)],
    [Color(0xFF002200), Color(0xFF004d00)],
  ];
  static const _lightPalette = [
    [Color(0xFFE6E7F2), Color(0xFFDCE0F0)],
    [Color(0xFFDDE6F5), Color(0xFFE7DDF3)],
    [Color(0xFFE8E0F2), Color(0xFFE4D9F5)],
    [Color(0xFFDCE8F2), Color(0xFFDBE6F7)],
    [Color(0xFFF5E2E2), Color(0xFFF7DCDC)],
    [Color(0xFFE0F0E0), Color(0xFFDCF0DC)],
  ];

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final palette = isLight ? _lightPalette : _darkPalette;
    final idx = name.isEmpty ? 0 : name.codeUnitAt(0) % palette.length;
    return Container(
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: palette[idx])),
      alignment: Alignment.center,
      child: Text(avatarInitial(name),
          style: TextStyle(
              // The watermark has to invert with the tile or it vanishes.
              color: (isLight ? Colors.black : Colors.white)
                  .withValues(alpha: isLight ? 0.06 : 0.08),
              fontSize: 120,
              fontWeight: FontWeight.w700)),
    );
  }
}

class CardEmptyTile extends StatelessWidget {
  const CardEmptyTile({super.key});
  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: JpergImagePlaceholder.colorOf(context));
}
