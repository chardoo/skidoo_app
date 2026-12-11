import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jperg_app/features/ads/data/models/feed_request_model.dart';
import 'package:jperg_app/features/ads/data/repositories/ads_repository.dart';
import 'package:jperg_app/features/ads/presentation/widgets/feed_item_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_typography.dart';
import 'package:jperg_app/core/widgets/image_aspect.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/theme/dark_media_surface.dart';
import 'package:jperg_app/core/purchase/photo_checkout.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/features/gallery/presentation/found/models/found_photo_actions.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_photo_filmstrip.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_selection_panel.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_review_prompt.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_photo_stage.dart';
import 'package:jperg_app/models/photos/Photo.dart';
import 'package:jperg_app/core/common/widgets/app_back_button.dart';
import 'package:jperg_app/core/theme/app_icons.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/photo_more_options_sheet.dart';
import 'package:jperg_app/core/utils/responsive.dart';

/// Full-screen viewer for an album's photos: "n of total" in the app bar, the
/// photo with its badge/action-rail/photographer overlays, and a filmstrip of
/// the whole album along the bottom. Swiping the photo and tapping a
/// thumbnail are two ways to drive the same index.
class FoundPhotoViewerPage extends StatefulWidget {
  const FoundPhotoViewerPage({
    super.key,
    required this.photos,
    this.initialIndex = 0,
    this.showSocialActions = true,
    this.purchaseGated = false,
    this.selection,
    this.onCheckout,
    this.onIndexChanged,
    this.spotlight = false,
    this.title,
  });

  final List<Photo> photos;
  final int initialIndex;

  /// The album's keep/discard selection, when the viewer was opened from one.
  ///
  /// Null from the other seven entry points — the Found feed, the discovery
  /// grid, a profile's liked and bookmarked grids, search, the request page,
  /// a shared `/p/{id}` link — and those used to get no Buy pill and no panel
  /// at all. A priced photo could be looked at there and not bought, which is
  /// the whole of what this screen is for. It makes its own now: see
  /// [_selection].
  final PhotoSelection? selection;

  /// Runs the album's checkout. The viewer delegates rather than repeating it,
  /// so free-saving and payment have exactly one implementation — see
  /// FoundAlbumPage._checkout. Null when the viewer owns the selection, in
  /// which case it runs the same shared checkout itself.
  final VoidCallback? onCheckout;

  /// The event name for the app bar. When given, the "n of total" counter
  /// moves off the bar and onto the photo as a pill, per the design — the bar
  /// names *where you are* and the pill says *where you are in it*. Null keeps
  /// the older layout for the callers that have no album to name.
  final String? title;

  /// Whether to offer the like/comment/save/share rail. False where the photos
  /// are someone's work on show rather than photos of you — see
  /// [FoundPhotoStage.showSocialActions].
  final bool showSocialActions;

  /// Whether the rail's contents follow the photo's price and visibility.
  ///
  /// True only for the two Found-you entry points — the Found feed and a Found
  /// album — where a photo is of the viewer and may be one they have not paid
  /// for. The other six callers show someone's work rather than photos of the
  /// viewer, there is nothing for them to have bought, and their rail is
  /// unchanged. See [FoundPhotoActions].
  final bool purchaseGated;

  /// Fires as the pager settles on each photo. Used by the results viewer to
  /// fetch the next page before the swiping reaches the end of what it has.
  final ValueChanged<int>? onIndexChanged;

  /// Whether a boosted request may be dealt in among the photographs.
  ///
  /// **Off for every caller but "Explore event photos".** The other eleven
  /// entry points are somebody's own purchases, a review of photos of them,
  /// a profile — places where a job advert is an intrusion rather than a
  /// placement. Browsing an album is the one of them where a photographer is
  /// idly scrolling, which is the audience a boost is bought to reach.
  ///
  /// Not every opening shows one even here: the server tosses for it, and
  /// answers with nothing most of the time. See `spotlight.py`.
  final bool spotlight;

  @override
  State<FoundPhotoViewerPage> createState() => _FoundPhotoViewerPageState();
}

class _FoundPhotoViewerPageState extends State<FoundPhotoViewerPage> {
  late int _index = widget.initialIndex.clamp(0, widget.photos.length - 1);
  late final PageController _pageCtrl = PageController(initialPage: _index);

  /// The one this viewer owns, when it was not handed one. Browsing rather
  /// than reviewing: nothing is selected until Buy is pressed.
  ///
  /// It lives and dies with this screen. There is no basket anywhere in the
  /// app — you buy the photos you are looking at, from where you are looking
  /// at them, and closing the screen ends it.
  PhotoSelection? _ownSelection;

  /// Whichever is in play. The album's when it came from one, so a photo
  /// bought here is already ticked back on the grid; otherwise this screen's.
  PhotoSelection get _selection =>
      widget.selection ??
      (_ownSelection ??= PhotoSelection(photos: widget.photos));

  bool _checkingOut = false;

  /// Whether the photo on screen is zoomed in.
  ///
  /// The pager is frozen while it is: a zoomed photo and a [PageView] both
  /// want the horizontal drag and the pager wins, so panning across a
  /// magnified shot would flick to the next photo instead. A page that is
  /// swiped or scrubbed away from resets itself and clears this — see
  /// ZoomableArea.
  bool _zoomed = false;

  // ── The boosted request dealt in among the photographs ────────────────────
  //
  // A boost buys reach, and the request board reaches photographers who were
  // already looking for work. Somebody scrolling an album was not, which is
  // what makes this slot worth buying — see `ads/app/services/spotlight.py`,
  // which decides whether there is a card at all and which one.
  //
  // Null is the ordinary state and means the slot is empty. Most openings.

  /// The request on offer, once the server has answered with one.
  FeedRequestModel? _spot;

  /// Which page it occupies. Meaningless while [_spot] is null.
  int _spotSlide = -1;

  /// Never the first page, and never the last.
  ///
  /// The reader has just tapped "Explore event photos" — the first thing they
  /// see has to be a photograph, or the tap did not do what it said. And a
  /// card at the very end is one most people never swipe to, which is reach
  /// that was paid for and not delivered.
  static const _spotEarliest = 2;
  static const _spotLatest = 6;

  /// How many photographs an album needs before one of these is dealt into it.
  ///
  /// "Among the photographs" needs photographs on both sides of it. In a
  /// three-shot album the card is a third of what the reader came for.
  static const _spotMinPhotos = 5;

  bool get _onSpot => _spot != null && _index == _spotSlide;

  /// Pages in the pager: the photographs, plus the card if there is one.
  int get _slideCount => widget.photos.length + (_spot == null ? 0 : 1);

  /// The photograph a page is showing.
  ///
  /// Everything above and below the pager — the counter, the meta bar, the
  /// buy pill, the filmstrip — is about a photograph, and inserting a page
  /// that is not one shifts every photograph after it by one. One accessor
  /// rather than that arithmetic at each of them.
  int _photoIndexOf(int slide) {
    final shifted = (_spot != null && slide > _spotSlide) ? slide - 1 : slide;
    return shifted.clamp(0, widget.photos.length - 1);
  }

  Photo get _photo => widget.photos[_photoIndexOf(_index)];

  /// The page a photograph is on — [_photoIndexOf] the other way round, for
  /// the filmstrip, which indexes photographs and has to navigate pages.
  int _slideOfPhoto(int photoIndex) =>
      (_spot != null && photoIndex >= _spotSlide) ? photoIndex + 1 : photoIndex;

  Future<void> _loadSpotlight() async {
    if (!widget.spotlight) return;
    if (widget.photos.length < _spotMinPhotos) return;

    final owner = widget.photos.first.userId;
    final found = await AdsRepository()
        .getSpotlightRequest(photographerId: owner.isEmpty ? null : owner);
    if (!mounted || found == null) return;

    // Where it lands is this client's to pick, because only this client knows
    // how many photographs there are to land among — and random, so a reader
    // opening two albums does not meet it in the same place twice.
    //
    // **Always ahead of where they are standing.** "Explore event photos"
    // opens on the photograph that was on screen, which may be the ninth, and
    // a page inserted behind the reader would slide the one under their thumb
    // sideways as it arrived. Ahead of them it is a card they swipe into,
    // which is what being dealt into a scroll means.
    final earliest = math.max(_spotEarliest, _index + 1);
    final latest = math.min(_spotLatest + _index, widget.photos.length - 1);
    if (latest < earliest) return;
    final slide = earliest + math.Random().nextInt(latest - earliest + 1);

    setState(() {
      _spot = found;
      _spotSlide = slide;
    });
  }

  @override
  void initState() {
    super.initState();
    // Unawaited: the photographs are what the reader came for and must not
    // wait on an advert. The card appears mid-scroll if it appears at all.
    unawaited(_loadSpotlight());
  }

  @override
  void didUpdateWidget(FoundPhotoViewerPage old) {
    super.didUpdateWidget(old);
    if (identical(old.photos, widget.photos)) return;

    _ownSelection?.updatePhotos(widget.photos);

    // The list can be replaced under the viewer: the results viewer opens on
    // the photos the grid had and swaps in the server's full result set when
    // it arrives. Follow the photo being looked at rather than the slot it
    // happened to occupy — the two lists are ordered differently, so holding
    // the index would silently change which picture is on screen.
    if (old.photos.isEmpty || widget.photos.isEmpty) return;
    final current = old.photos[_index.clamp(0, old.photos.length - 1)].id;
    final moved = widget.photos.indexWhere((p) => p.id == current);
    if (moved < 0 || moved == _index) return;

    _index = moved;
    // The controller cannot be jumped mid-build; the pager has not been laid
    // out against the new list yet either.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageCtrl.hasClients) _pageCtrl.jumpToPage(moved);
    });
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _ownSelection?.dispose();
    super.dispose();
  }

  /// Pay for what is selected.
  ///
  /// An album hands its own [FoundPhotoViewerPage.onCheckout] down, because it
  /// owns the listener that pushes the payment screen and this route would be
  /// stranded behind it. With no album there is nothing to go back to, so the
  /// same shared checkout runs here.
  Future<void> _checkout() async {
    if (widget.onCheckout != null) {
      Navigator.of(context).pop();
      widget.onCheckout!.call();
      return;
    }
    setState(() => _checkingOut = true);
    try {
      await runPhotoCheckout(context, _selection);
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  void _setZoomed(bool zoomed) {
    if (!mounted || zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  void _goTo(int index) {
    _pageCtrl.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  /// The filmstrip is being dragged: follow it immediately.
  ///
  /// Jumps rather than animates. A scrub can cross many photos in one gesture,
  /// and animating each step would queue transitions the finger has already
  /// moved past — the photo would lag behind the strip and then race to catch
  /// up. The strip's own movement is the animation.
  void _scrubTo(int index) {
    if (!_pageCtrl.hasClients || index == _index) return;
    _pageCtrl.jumpToPage(index);
  }

  /// Dark in a light app as well: the photo is the whole point of this screen,
  /// and the surround's job is to get out of its way. It is also most of the
  /// screen — the media is boxed to its own shape — and the overlays that sit
  /// *on* it (badge, action rail, meta bar) are white-on-scrim for an arbitrary
  /// photo underneath, which a pale surround undercuts.
  @override
  Widget build(BuildContext context) =>
      DarkMediaSurface(child: Builder(builder: _buildViewer));

  /// Answer the "is this your photo?" prompt for the photo on screen.
  ///
  /// Yes leaves it selected, No takes the tick off — the same state the grid's
  /// "Not me" tile shows, and the same state the total below is counted from.
  /// Either way it moves on, because the question has been answered and
  /// staring at the same photo is not the next thing anyone wants.
  void _answerReview({required bool mine}) {
    final selection = widget.selection;
    if (selection == null) return;
    final photo = _photo;

    if (selection.isSelected(photo.id) != mine) selection.toggle(photo.id);

    if (_index < widget.photos.length - 1) {
      _goTo(_index + 1);
    } else {
      // The last one. Back to the grid, where the bar totals what survived.
      Navigator.of(context).pop();
    }
  }

  Widget _buildViewer(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final total = widget.photos.length;
    final selection = widget.selection;
    // Which photograph the chrome is about. On the spotlight page there is
    // none, and the parts that name one are hidden rather than shown about
    // whichever photograph happens to be next to the card.
    final photoIndex = _photoIndexOf(_index);

    final page = Scaffold(
      backgroundColor: ext.homeBackground,
      body: SafeArea(
        child: Column(
          children: [
            _ViewerTopBar(
              index: photoIndex,
              total: total,
              pictureId: widget.photos[photoIndex].id,
              title: widget.title,
            ),
            // Review mode only: recognition proposed this photo and the person
            // is confirming it. Above the image, not over it — the answer
            // depends on seeing the whole frame.
            if (selection != null &&
                !_onSpot &&
                selection.reviewMode &&
                widget.photos[photoIndex].isPendingReview) ...[
              SizedBox(height: AppSpacing.sm.h),
              FoundReviewPrompt(
                onYes: () => _answerReview(mine: true),
                onNo: () => _answerReview(mine: false),
              ),
              SizedBox(height: AppSpacing.sm.h),
            ],
            _buildMedia(total),
            if (total > 1) ...[
              SizedBox(height: AppSpacing.lg.h),
              FoundPhotoFilmstrip(
                photos: widget.photos,
                // The strip is photographs, so it marks a photograph. The
                // card is not in it and tapping a thumbnail goes to that
                // photograph's page, card or no card.
                activeIndex: photoIndex,
                onTap: (i) => _goTo(_slideOfPhoto(i)),
                onScrub: (i) => _scrubTo(_slideOfPhoto(i)),
              ),
            ],
            // Present in every flow now, not only when an album handed one
            // down. It draws nothing until something priced is selected, so a
            // free album or a photo nobody has pressed Buy on looks exactly as
            // it did.
            PhotoCheckoutListener(
              onSuccess: _selection.clear,
              child: FoundSelectionPanel(
                selection: _selection,
                isBusy: _checkingOut,
                onCheckout: _checkout,
              ),
            ),
          ],
        ),
      ),
    );

    return page;
  }

  /// The pager: centred in the space between the top bar and the filmstrip,
  /// and exactly as tall as the current photo needs.
  ///
  /// Two separate things, and both matter. The media sits in the middle of the
  /// page — that is the design, and it is what makes a wide shot and a tall one
  /// feel like the same screen. But its *height* is the image's own
  /// (`width ÷ aspect ratio`) rather than every pixel the column had left, so
  /// the pager's bounds are the photo's bounds: the overlays hang off the
  /// image's edges, swipes and taps land on the photo rather than on empty
  /// background, and a page of an unknown shape can't be handed a fixed slab.
  ///
  /// [Expanded] + [Center] is what centres it; the inner [SizedBox] is what
  /// keeps it the photo's size. The height is capped at what is actually
  /// available so a tall portrait fills the screen instead of overflowing,
  /// without this having to know what the top bar and filmstrip cost.
  Widget _buildMedia(int total) {
    final photo = _photo;

    return Expanded(
      child: Center(
        child: ResolvedAspect(
          imageUrl: photo.url,
          knownAspect: photo.aspectRatio,
          builder: (context, aspect) => LayoutBuilder(
            builder: (context, constraints) {
              final natural = constraints.maxWidth / aspect;
              return AnimatedSize(
                // Pages differ in shape, and onPageChanged fires as the swipe
                // crosses the midpoint — without this the media would jump
                // under the user's thumb.
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: SizedBox(
                  // Width is pinned as well as height: [Center] passes loose
                  // constraints, which would leave the pager unbounded.
                  width: constraints.maxWidth,
                  height: math.min(natural, constraints.maxHeight),
                  child: PageView.builder(
                    controller: _pageCtrl,
                    itemCount: _slideCount,
                    physics:
                        _zoomed ? const NeverScrollableScrollPhysics() : null,
                    onPageChanged: (i) {
                      setState(() => _index = i);
                      widget.onIndexChanged?.call(i);
                    },
                    itemBuilder: (_, i) {
                      // The one page that is not a photograph. Its own card,
                      // with none of the photo chrome — a Buy pill or a
                      // like on a job advert would be the wrong verb on the
                      // wrong thing.
                      if (_spot != null && i == _spotSlide) {
                        return _SpotlightSlide(request: _spot!);
                      }
                      final slidePhoto = widget.photos[_photoIndexOf(i)];
                      return FoundPhotoStage(
                      key: ValueKey('stage_${slidePhoto.id}'),
                      photo: slidePhoto,
                      isActive: i == _index,
                      showSocialActions: widget.showSocialActions,
                      purchaseGated: widget.purchaseGated,
                      // The one in play, not only an album's: this is what puts
                      // the Buy pill on a priced photo whichever screen opened
                      // the viewer.
                      selection: _selection,
                      // Only when the bar has taken the title — otherwise the
                      // counter is still up there and two would disagree.
                      // Photographs, counted as photographs: the card is
                      // not one of them and "4 of 13" must not become "4 of
                      // 14" because an advert was dealt in.
                      counter: widget.title == null
                          ? null
                          : '${_photoIndexOf(i) + 1} of $total',
                      onZoomChanged: _setZoomed,
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ViewerTopBar extends StatelessWidget {
  const _ViewerTopBar({
    required this.index,
    required this.total,
    required this.pictureId,
    this.title,
  });

  final int index;
  final int total;

  /// The photo currently on screen — what the overflow's Report is filed
  /// against. It follows the pager rather than the album, so the menu always
  /// names the photo being looked at.
  final String pictureId;

  /// The album's name. When present it takes the centre and the counter moves
  /// onto the photo — see [FoundPhotoViewerPage.title].
  final String? title;

  /// The three dots, in the slot the design gives them.
  ///
  /// There was a disabled button here once, wired to nothing, and removing it
  /// was right at the time: everything a photo menu would have offered —
  /// share, send, save, download — is already on the rail and the bar over the
  /// photo. Report is the one thing that is not, and a photo is the app's
  /// primary piece of user content, so this is the slot it belongs in.
  Widget _overflow(BuildContext context, AppThemeExtension ext) {
    return Semantics(
      button: true,
      label: 'More options',
      child: IconButton(
        onPressed: () => PhotoMoreOptionsSheet.show(
          context,
          ext: ext,
          pictureId: pictureId,
        ),
        icon: AppSvgIcon(
          AppIcons.moreVertical,
          size: 20.sp,
          color: ext.greetingColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;

    final title = this.title;
    if (title != null) {
      return SizedBox(
        height: 48.tapH,
        child: Row(
          children: [
            const AppBackButton(),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ext.greetingColor,
                  fontFamily: AppTypography.nameFontFamily,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            // Balances the back button so the title sits truly centred, and
            // carries the menu. An IconButton occupies exactly
            // `kMinInteractiveDimension` — Material's minimum tap target, and
            // the same width [AppBackButton] takes on the other side — so the
            // title stays centred either way. See [_overflow].
            _overflow(context, ext),
          ],
        ),
      );
    }

    return SizedBox(
      height: 48.tapH,
      child: Stack(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: AppBackButton(),
          ),
          // The same menu as the titled layout above. This is the bar the
          // callers with no album name get, and a photo carries its Report
          // wherever it is opened from — otherwise which entry point the
          // reader came through would decide whether it can be flagged.
          Align(
            alignment: Alignment.centerRight,
            child: _overflow(context, ext),
          ),
          Center(
            // One label for the whole counter. Split across spans it reads out as
            // "1", "of", "2" — three fragments — and the WidgetSpan leaves a
            // placeholder character in the middle of the plain text.
            child: Semantics(
              label: '${index + 1} of $total',
              child: ExcludeSemantics(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      color: ext.greetingColor.withValues(alpha: 0.7),
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w500,
                      height: 1.0,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                    children: [
                      TextSpan(
                        text: '${index + 1}',
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: Transform.translate(
                          offset:
                              Offset(0, 1), // positive = down; tweak by 0.5–1.5
                          child: Text(
                            ' of ',
                            style: TextStyle(
                              fontWeight: FontWeight.w400,
                              fontSize: 15.sp,
                              color: ext.greetingColor.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                      TextSpan(
                        text: '$total',
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        ],
      ),
    );
  }
}


/// The one page in an album that is not a photograph.
///
/// A boosted request, dealt in among the photographs somebody is scrolling.
/// The board reaches photographers who went looking for work; this reaches
/// one who did not, which is the reach a boost is bought for.
///
/// Drawn with [FeedItemCard] — the same card the two feeds use for a
/// request, so a job looks like a job wherever it is met, and there is one
/// place to change how one reads. Scrollable because a request with a long
/// brief is taller than a photograph's slot, and the pager gives each page
/// exactly the photograph's height.
class _SpotlightSlide extends StatelessWidget {
  const _SpotlightSlide({required this.request});

  final FeedRequestModel request;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: FeedItemCard(
        key: ValueKey('spotlight_${request.id}'),
        data: FeedItemData.fromRequest(request),
      ),
    );
  }
}
