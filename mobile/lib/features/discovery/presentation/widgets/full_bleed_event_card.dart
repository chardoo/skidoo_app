import 'dart:async';
import 'package:jperg_app/core/identity/creator_label.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:jperg_app/core/cache/jperg_image_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jperg_app/core/purchase/paid_photo_watermark.dart';
import 'package:jperg_app/components/comments/comment_sheet_scope.dart';
import 'package:jperg_app/components/media/media_reaction_rail.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/components/media/media_action_buttons.dart';
import 'package:jperg_app/components/media/share_target_sheet.dart';
import 'package:jperg_app/core/cache/comment_counts.dart';
import 'package:jperg_app/components/common/navbar.dart';
import 'package:jperg_app/core/deep_links/deep_link.dart';
import 'package:jperg_app/core/common/widgets/expandable_caption.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/top_comment_line.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/utils/video_mute_preference.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/discovery/presentation/feed_active_event.dart';
import 'package:jperg_app/features/discovery/presentation/utils/open_event_photos.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/event_card/explore_event_cta.dart';
import 'package:jperg_app/features/discovery/presentation/pages/event_comment_page.dart';
import 'package:jperg_app/features/discovery/presentation/utils/open_photographer_profile.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/card_interaction_bar.dart'
    show FollowButton;
import 'package:jperg_app/features/discovery/presentation/widgets/card_photo_preview.dart';
import 'package:jperg_app/features/discovery/presentation/utils/feed_prefetch.dart';
import 'package:jperg_app/features/discovery/presentation/utils/media_readiness.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/event_more_options_sheet.dart';
import 'package:jperg_app/features/gallery/presentation/widgets/gallery_share_sheet.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/navigation/feed_chrome.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/event_card/heart_burst.dart';
import 'package:jperg_app/features/music/presentation/feed_music_controller.dart';
import 'package:jperg_app/features/music/presentation/widgets/feed_music_pill.dart';
import 'package:jperg_app/features/music/presentation/widgets/feed_volume_button.dart';
import 'package:jperg_app/features/music/presentation/widgets/music_track_sheet.dart';
import 'package:jperg_app/core/utils/avatar_initial.dart';
import 'package:jperg_app/core/common/widgets/verified_badge.dart';

/// One full-screen page of the TikTok-style vertical feed — the photo/video
/// carousel fills the entire page edge-to-edge, with the caption and action
/// rail floating on top of it. Purpose-built for the vertical `PageView`
/// feed (see `events_feed.dart`/`following_feed.dart`) rather than a rewrite
/// of `EventDiscoveryCard` — reuses [PostPhotoCarousel] for the swipeable
/// media background (already correctly gates video playback via
/// [cardIndex]/[activeCardIndex]) and [FollowButton] for follow state.
///
/// Deliberately narrower in scope than the original card: no heart-burst
/// double-tap animation, no desktop-web side-panel variant, no guest
/// lock-overlay teaser, no description expand/collapse — just the core
/// swipe/like/comment/save/share/follow interactions, matching the design
/// screenshot this was built from.
/// What this card calls its creator: the handle, falling back to the name.
///
/// A feed card says who somebody is *on this platform*; their full name is
/// for their own profile. See core/identity/creator_label.dart.
String _creatorLabel(EventDiscovery event) => creatorLabel(
      username: event.photographerUsername,
      name: event.photographerName,
    );

class FullBleedEventCard extends StatefulWidget {
  const FullBleedEventCard({
    super.key,
    required this.event,
    required this.cardIndex,
    required this.activeCardIndex,
    required this.onTap,
    required this.onHide,
    this.isAuthenticated = true,
    this.isOwnPage = false,
    this.readiness,
  });

  final EventDiscovery event;
  final int cardIndex;
  final ValueNotifier<int> activeCardIndex;
  final VoidCallback onTap;
  final VoidCallback? onHide;

  /// Defaults to true (the Home feed, which requires login to reach at
  /// all). Set to false on the guest-facing Discovery page — [onTap] then
  /// doubles as the login prompt for every reaction (matches the
  /// established convention in [EventDiscoveryCard]).
  final bool isAuthenticated;

  /// Whether this card *is* the screen, rather than one post in a feed.
  ///
  /// True on [SharedEventFeedPage] — the page a link or a chat message opens.
  /// Two things change, and both follow from the reader already being where
  /// the card would otherwise invite them:
  ///
  ///  * "Explore event photos" is not offered. The carousel already holds
  ///    every photo in the album, unlocked, and the pill was pointing at the
  ///    album the reader had just opened — it reappeared every third photo,
  ///    which reads as the app repeating itself.
  ///  * A tap opens the viewer instead of toggling the feed chrome. There is
  ///    no navigation bar on a pushed page, so that toggle moved nothing a
  ///    reader could see: the tap was dead and the pill was the only way to
  ///    reach zoom, purchase and download. Now the whole photo is the way in,
  ///    which is where somebody taps anyway.
  final bool isOwnPage;

  /// Which of this post's slides have settled. Tests only.
  ///
  /// The card makes its own in production. A widget test has no network, so
  /// nothing ever resolves and the automatic slide waits out its ceiling on
  /// every advance — which makes a test about the slideshow a test about the
  /// gate. Pass [MediaReadiness.resolved] to say that readiness is not what is
  /// being exercised.
  @visibleForTesting
  final MediaReadiness? readiness;

  @override
  State<FullBleedEventCard> createState() => _FullBleedEventCardState();
}

class _FullBleedEventCardState extends State<FullBleedEventCard>
    with SingleTickerProviderStateMixin {
  final _mediaPageCtrl = PageController();

  /// Which of this post's slides have settled.
  ///
  /// Owned here rather than inside the carousel because two things consult it
  /// and they have to agree: the carousel, which refuses a swipe onto a blank
  /// slide, and [_advanceSlide] below, which must not perform that same move
  /// unasked a second later.
  late final MediaReadiness _readiness = widget.readiness ?? MediaReadiness();

  FeedMusicController? _music;

  /// Whether this card is the one the person is actually looking at.
  ///
  /// Both the soundtrack and the automatic slide hang off this, and both are
  /// wrong in the same embarrassing way if it drifts: sound over the wrong
  /// post, photos moving on a card nobody can see. It is deliberately
  /// *derived* rather than tracked with a flag — an answer computed fresh on
  /// every rebuild cannot fall out of step with the screen.
  bool get _cardIsInFront {
    // Not the card in focus. The same notifier that gates video playback, so
    // sound, picture and slide can never disagree about which card is current.
    if (widget.activeCardIndex.value != widget.cardIndex) return false;

    // Off-screen but still mounted: an inactive tab of Home's IndexedStack, or
    // an inactive pill tab inside it. TickerMode is how this app already
    // answers that question — JpergVideoPlayer reads the same signal — and it
    // composes down the tree, so one disabled ancestor covers every feed
    // beneath it. Reading it here also registers the dependency that rebuilds
    // this card when the answer changes.
    if (!TickerMode.valuesOf(context).enabled) return false;

    // Anything was pushed over the feed — the event's photos, a profile, a
    // deep link, or a modal sheet, since a sheet is a route too and
    // `isCurrent` does not distinguish. So opening comments or the share sheet
    // pauses the music and closing them resumes it, which is a defensible
    // place to land: someone reading a comment thread is no longer watching.
    // Telling the two apart would mean a RouteObserver<PageRoute> and a
    // subscription per card, which is a lot of machinery for a debatable
    // difference — worth revisiting only if the pause turns out to grate.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    return true;
  }

  /// Whether this card should have the feed's sound right now.
  bool get _wantsMusic {
    // Nothing to play. The overwhelmingly common case — most events are
    // unscored — and the cheapest check, so it goes first.
    if (widget.event.music.isEmpty) return false;

    // A video slide brings its own audio. Two soundtracks at once is the one
    // outcome nobody wants, so the music yields — and comes back the moment
    // the carousel returns to a photo.
    if (_activeMediaIsVideo) return false;

    return _cardIsInFront;
  }

  // ── The automatic slide ────────────────────────────────────────────────────
  //
  // A card that lands and sits there introduces its album on its own: the
  // photos step forward every few seconds until the third, where the "Explore
  // event photos" offer comes up and the stepping stops for good. It is an
  // introduction, not a slideshow — nobody asked to watch an album hands-free,
  // and a carousel that keeps moving under a reader is an argument with them.

  /// Photos between one showing of the CTA and the next, and equally the point
  /// the automatic slide gives up. Both are the same number in the design and
  /// for the same reason: the third photo is where the offer belongs.
  static const int _exploreEvery = 3;

  Timer? _slideTimer;

  /// Set once the slide has done its job, and never unset. Reaching the third
  /// photo ends it; so does a swipe, because the moment somebody drives the
  /// carousel themselves, a second hand on the wheel is the last thing they
  /// want.
  bool _slideDone = false;

  /// Whether the page change now arriving is one this card asked for. Without
  /// it every automatic step would read as a human swipe and stop the slide on
  /// its own first move.
  bool _selfDrivenSlide = false;

  bool get _wantsAutoSlide {
    if (_slideDone) return false;

    // Paced by the super admin, and zero is the off switch — see AppConfig.
    if (AppConfigRepository.current.feedSlideIntervalSeconds <= 0) return false;

    final pics = widget.event.pictures;
    if (pics.length < 2) return false;

    // At (or past) the photo the CTA belongs on. Nothing further is automatic.
    if (_mediaIndex >= _exploreEvery - 1) return false;

    // A clip is playing with its own sound and its own length. Sliding off it
    // after a few seconds would cut it mid-sentence, so the slide waits for a
    // swipe here rather than talking over the video.
    if (_activeMediaIsVideo) return false;

    return _cardIsInFront;
  }

  /// Safe to call on every rebuild and every change of circumstance: it either
  /// arms the timer or cancels it, and re-arming one already armed is a no-op.
  void _syncAutoSlide() {
    if (!_wantsAutoSlide) {
      _slideTimer?.cancel();
      _slideTimer = null;
      return;
    }
    _slideTimer ??= Timer(
      Duration(seconds: AppConfigRepository.current.feedSlideIntervalSeconds),
      _advanceSlide,
    );
  }

  /// A clip played through, so move on to the next asset.
  ///
  /// The auto-slide deliberately stops on a video — [_wantsAutoSlide] refuses
  /// to talk over one — and until now that was the end of it: the video looped
  /// forever and the card sat there until somebody swiped. Waiting for the
  /// clip to finish is the same courtesy with an ending: it has had its full
  /// say, and then the carousel carries on as it does between photos.
  ///
  /// Deliberately not gated on [_wantsAutoSlide]. That asks whether a *timer*
  /// should fire, and answers no on a video by design; this is the video
  /// itself saying it is done. It still respects the two things that mean
  /// nobody is watching — the card being in front, and the reader having taken
  /// the wheel.
  void _onVideoEnded() {
    if (!mounted || _slideDone || !_cardIsInFront) return;
    if (!_mediaPageCtrl.hasClients) return;

    final next = _mediaIndex + 1;
    if (next >= widget.event.pictures.length) {
      // The last asset. Nothing to advance to, and the CTA belongs on the last
      // photo anyway — see [_showExploreCta].
      _slideDone = true;
      return;
    }
    if (!_mayAutoLandOn(next)) {
      // The clip has finished but the photo after it has not arrived. Hold,
      // and ask again — the same courtesy the slide timer pays, for the same
      // reason: moving now would land on a blank screen.
      _slideTimer = Timer(_slideRetry, _onVideoEnded);
      return;
    }
    _selfDrivenSlide = true;
    _mediaPageCtrl.animateToPage(
      next,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  void _advanceSlide() {
    _slideTimer = null;
    // The circumstances can have changed in the seconds since this was armed —
    // the card scrolled away, a sheet opened, the admin turned it off.
    if (!mounted || !_wantsAutoSlide || !_mediaPageCtrl.hasClients) return;

    final next = _mediaIndex + 1;
    if (next >= widget.event.pictures.length) {
      _slideDone = true;
      return;
    }
    if (!_mayAutoLandOn(next)) {
      // The next photo has not arrived, so the slideshow stays where it is.
      // Nobody asked it to move, and trading a photograph somebody is looking
      // at for a spinner is not something to do on a timer — see
      // [canAutoAdvance]. Asked again shortly so the slideshow resumes by
      // itself the moment the photo lands; the poll stops re-arming as soon
      // as the card is no longer in front, because [_wantsAutoSlide] above
      // turns it off.
      _slideTimer = Timer(_slideRetry, _advanceSlide);
      return;
    }
    _selfDrivenSlide = true;
    _mediaPageCtrl.animateToPage(
      next,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  /// How long to wait before asking again whether a held slide may move.
  ///
  /// Short, because this is a slideshow somebody is watching stall.
  ///
  /// It can now wait indefinitely, which the readiness ceiling used to rule
  /// out — and that is the point: on a connection that has died the photo in
  /// front stays up rather than being replaced by a spinner nobody asked for.
  /// The poll stops re-arming the moment the card is no longer in front, and
  /// a swipe is never gated by any of this.
  static const Duration _slideRetry = Duration(milliseconds: 400);

  /// Whether the slideshow may move itself onto [index].
  ///
  /// Stricter than the gate a swipe passes — `card_photo_preview`'s
  /// `_canAdvance`, which asks [canAdvance] — and the difference is who
  /// asked. A swipe is a request and gets an answer; the timer is not, so it
  /// waits until the next slide has genuinely arrived rather than until the
  /// readiness ceiling stops waiting for it.
  ///
  /// This is the whole of "do not slide onto a photo that has not loaded".
  /// The reader keeps the one in front — which goes on loading, and finishes
  /// — and can still swipe off it whenever they like.
  bool _mayAutoLandOn(int index) {
    final pics = widget.event.pictures;
    if (index < 0 || index >= pics.length) return true;

    return canAutoAdvance(
      nextArrived: _readiness.hasArrived(deliveryUrlFor(
        pics[index],
        logicalWidth: MediaQuery.sizeOf(context).width,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      )),
    );
  }

  /// Whether the CTA belongs on the photo showing now: where the slide stops,
  /// every third photo after that, and the last photo of the album — which for
  /// a single-photo post is the first one, and has to be, or that post would
  /// have no way into the viewer at all now that a tap belongs to the chrome.
  ///
  /// The last-photo rule is a fallback, for an album that does not end on a
  /// multiple of [_exploreEvery]. It used to fire regardless, so an album of
  /// four put the offer on the third photo *and* on the fourth: the reader
  /// swiped once and met the same pill again, which reads as the app repeating
  /// itself rather than as an offer. Every length of `n % 3 == 1` did it — 4,
  /// 7, 10 — which is why it looked intermittent.
  ///
  /// So the fallback stands down when the photo before this one already made
  /// the offer. A single photo is the one case that has no photo before it,
  /// and it keeps the offer.
  bool get _showExploreCta {
    final pics = widget.event.pictures;
    if (pics.isEmpty) return false;
    // Nowhere to explore to: this card is the album's own page, and a tap
    // already opens the viewer. See [isOwnPage].
    if (widget.isOwnPage) return false;
    // A lone clip has nowhere to go either. "View full video" was an offer to
    // open the thing already playing full-screen under the pill — and the pill
    // sat across the middle of it to say so. A photo earns the offer because
    // the feed shows it contained and the viewer shows it properly; a video is
    // already as full as it gets here. See [_exploreCtaLabel].
    if (pics.length == 1 && pics.first.isVideo) return false;
    if ((_mediaIndex + 1) % _exploreEvery == 0) return true;
    if (_mediaIndex != pics.length - 1) return false;
    return _mediaIndex == 0 || _mediaIndex % _exploreEvery != 0;
  }

  /// What the offer says, which depends on what is behind it.
  ///
  /// A post with one photo has no album: "Explore event photos" there promises
  /// a set that does not exist, and whoever taps it lands on the single picture
  /// they were already looking at, wondering where the rest went. The offer is
  /// still worth making — a tap belongs to the chrome now, so this is the only
  /// way to see that photo properly — it just has to say what it does.
  /// A lone clip never reaches here — [_showExploreCta] has already stood the
  /// offer down for it — so the single-item case is a photograph by the time
  /// this is asked.
  String get _exploreCtaLabel {
    final pics = widget.event.pictures;
    if (pics.length != 1) return 'Explore event photos';
    return ExploreEventCta.forOneImage;
  }

  /// Opens the album in the shared full-screen viewer, at the photo on screen.
  void _openEventPhotos() {
    // On the guest feed [onTap] is the login sheet, and the album is what
    // signing in buys — the same bargain every reaction on this card makes.
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    openEventPhotos(context, widget.event, initialIndex: _mediaIndex);
  }

  /// A tap on the photo shows the navigation bar and the sound control, or
  /// sends them away again.
  ///
  /// It used to open the event. Nothing opens on a tap now — the way into the
  /// album is the "Explore event photos" offer, which appears where a reader
  /// is most likely to want it. The trade is deliberate: the chrome is what
  /// somebody reaches for repeatedly while reading a feed, and a full-bleed
  /// photo leaves nowhere else to put that gesture.
  void _onCardTapped() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    // On the album's own page the chrome being toggled does not exist, so the
    // tap went nowhere. It opens the photo properly instead — the thing the
    // CTA used to be the only route to. See [isOwnPage].
    if (widget.isOwnPage) {
      _openEventPhotos();
      return;
    }
    FeedChrome.toggle();
  }

  /// Pushes [_wantsMusic] to the controller. Safe to call on every build —
  /// claiming what this card already owns is a no-op.
  void _syncMusic() {
    final music = _music;
    if (music == null) return;
    if (_wantsMusic) {
      music.claim(this, widget.event.id, widget.event.music);
    } else {
      music.release(this);
    }
  }

  void _onActiveCardChanged() {
    if (!mounted) return;
    _syncMusic();
    _syncAutoSlide();
    _publishIfInFront();
    _syncTopComment();
  }

  // ── The standout comment ──────────────────────────────────────────────────
  //
  // Drawn by [TopCommentLine] above the event's name and caption — never
  // instead of them. The server decides whether there is one at all, and most
  // cards have none, which is what stops this becoming noise (see
  // TOP_COMMENT_FLOOR in main).
  //
  // It arrives a moment after the card does rather than with it. Present from
  // the first frame it is simply part of the furniture: the eye has nothing to
  // catch, because nothing happened. Arriving under a reader who has already
  // settled on the photograph is a small event, and it reads as the card
  // offering something rather than as another label printed on it.
  //
  // What it no longer does is *leave*. The old version borrowed the caption's
  // line and had to give it back, so it needed a second timer and a record of
  // which cards had had their turn. The capsule has its own space now, so
  // there is nothing to return: it comes up once and stays for as long as the
  // card is in front.

  /// How long the card is left alone before the capsule arrives.
  ///
  /// Long enough to be a separate event from the card landing — under about a
  /// second the two read as one, and the arrival is lost. Short enough that
  /// somebody who stops to look does not miss it.
  static const _topCommentDelay = Duration(milliseconds: 1200);

  Timer? _topCommentTimer;
  bool _showTopComment = false;

  /// Arms the arrival, or takes the capsule away again.
  ///
  /// Timed from the card becoming **active**, not from it being built: the
  /// pager builds its neighbours ahead of time, so a card built now may not be
  /// looked at for another minute, and one timed from `initState` would spend
  /// its delay off-screen and be waiting on the reader when they arrived —
  /// which is the thing this exists to avoid.
  void _syncTopComment() {
    final hasComment = widget.event.topComment != null;
    final isActive = widget.activeCardIndex.value == widget.cardIndex;

    if (!hasComment || !isActive) {
      _topCommentTimer?.cancel();
      _topCommentTimer = null;
      // Scrolling away resets it, so coming back is another arrival rather
      // than a capsule that was already sitting there.
      if (_showTopComment && mounted) {
        setState(() => _showTopComment = false);
      }
      return;
    }

    // Already up, or already on its way. Re-arming would restart the delay for
    // a card the reader has not left.
    if (_showTopComment || _topCommentTimer != null) return;

    _topCommentTimer = Timer(_topCommentDelay, () {
      // Re-checked: a second is long enough for the reader to have moved on.
      if (!mounted || widget.activeCardIndex.value != widget.cardIndex) return;
      setState(() => _showTopComment = true);
    });
  }

  /// Tells an open comment sheet which post it is now sitting under.
  ///
  /// Not [_cardIsInFront], which is about the *soundtrack* and answers false
  /// whenever a route is over the feed — and a comment sheet is a route. The
  /// one moment this has to report is the one that getter deliberately
  /// suppresses. What is left is the honest question: is this the card the
  /// pager has stopped on, in a feed that is actually on screen.
  void _publishIfInFront() {
    if (!mounted) return;
    if (widget.activeCardIndex.value != widget.cardIndex) return;
    // An inactive tab of Home's IndexedStack keeps its cards mounted, and one
    // of them is always its pager's current page. Without this, two feeds
    // would each claim the front position and the last to rebuild would win.
    if (!TickerMode.valuesOf(context).enabled) return;
    FeedActiveEvent.publish(widget.event);
  }

  @override
  void initState() {
    super.initState();
    widget.activeCardIndex.addListener(_onActiveCardChanged);
    // The caption steps up out of the navigation bar's way when it appears,
    // and the sound control appears with it — see [_captionBottom].
    // Two things outside this card change what it draws: the navigation bar
    // coming and going, and somebody commenting.
    FeedChrome.visible.addListener(_rebuild);
    CommentCounts.instance.addListener(_rebuild);
  }

  /// Drives the heart that bursts over the photo on a double-tap.
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: HeartBurst.duration,
  );

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Resolved here rather than in initState: the locator is fine either way,
    // but TickerMode and ModalRoute are inherited, and this is the first point
    // both can be read — and the callback for whenever either changes.
    //
    // Absent from the locator is a supported state, not a bug to assert on: a
    // card is a card without music, and a widget test that mounts one to check
    // its share sheet should not have to stand up an audio stack to do it.
    // This is the same stance the rest of the feature takes — music never
    // stops a feed from working.
    _music ??= sl.isRegistered<FeedMusicController>()
        ? sl<FeedMusicController>()
        : null;
    _syncMusic();
    // Same reason it is here rather than in initState: the slide waits on
    // TickerMode and the route, and this is the first point either can be read.
    _syncAutoSlide();
    // And the same reason again — [_publishIfInFront] reads TickerMode. This
    // is also what claims the position for the card a feed opens on, which no
    // page change ever fires for.
    _publishIfInFront();
    // Likewise the only place the *opening* card can start its delay: the
    // pager announces no page change for the page it begins on.
    _syncTopComment();
  }

  @override
  void didUpdateWidget(FullBleedEventCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.activeCardIndex, widget.activeCardIndex)) {
      old.activeCardIndex.removeListener(_onActiveCardChanged);
      widget.activeCardIndex.addListener(_onActiveCardChanged);
    }
    // A recycled card is a different post with the same State — the feed's
    // ValueKey usually prevents it, but a soundtrack that outlived its event
    // would be the worst kind of wrong, so this re-decides rather than assumes.
    if (old.event.id != widget.event.id) {
      // A new post has not been introduced yet, whatever the last one did.
      _slideDone = false;
      _showTopComment = false;
      _topCommentTimer?.cancel();
      _topCommentTimer = null;
      _syncMusic();
      _syncAutoSlide();
      _publishIfInFront();
      _syncTopComment();
    }
  }

  /// Which slide of this card's carousel is showing, so the caption knows
  /// whether it is sitting over a video.
  int _mediaIndex = 0;

  /// Vertical space the video player's own controls occupy along the bottom
  /// edge: a 20 dp scrubber, the timestamp row, and 6 dp of padding
  /// (`_BottomBar` in jperg_video_player.dart). The caption is anchored to
  /// the same edge, so without clearing this band it lands on top of the
  /// scrubber — covering the progress bar and stealing the drags that would
  /// seek the video.
  static const double _videoControlsBand = 40;

  /// The air between the last line of the caption and the top of the bar.
  ///
  /// The caption is the post and the bar is a visitor, so the post runs as far
  /// down the card as it can — but "as far as it can" is not "up against it".
  /// This was 10 for one revision and the bar read as sitting on the text: a
  /// pill of frosted glass has a soft edge, the description's last line hangs
  /// descenders into the gap, and ten points of air disappears between the
  /// two. 20 reads as clear while still being half of the 40-odd that started
  /// this — the gap that looked like a margin somebody chose.
  static const double _kCaptionOverBar = 20;

  /// Where the right-hand action rail sits: a little below the card's middle,
  /// as a fraction of the card rather than an offset from an edge, so it holds
  /// its place across phone sizes.
  ///
  /// Read twice — once to place the rail in the card, once to place the rail's
  /// contents inside a card too short to hold them. Both have to be the same
  /// fraction or the rail jumps at the moment it stops fitting; see the rail
  /// itself for when that happens.
  static const Alignment _railAnchor = Alignment(0, 0.4);

  /// Whether the owner is taking comments on what is on screen.
  ///
  /// Comments only. This used to gate the heart as well, on the reading that
  /// `comments_enabled` meant "no feedback of any kind" — which took the like
  /// off a post whose owner had merely declined a conversation, and left
  /// somebody who liked it yesterday with no way to like it today and no
  /// explanation for either. Closing the thread closes the thread.
  bool get _commentsAllowed {
    final pics = widget.event.pictures;
    if (!widget.event.commentsEnabled) return false;
    if (pics.isEmpty) return true;
    return pics[_mediaIndex.clamp(0, pics.length - 1)].commentsEnabled;
  }

  bool get _activeMediaIsVideo {
    final pics = widget.event.pictures;
    if (_mediaIndex < 0 || _mediaIndex >= pics.length) return false;
    return pics[_mediaIndex].isVideo;
  }

  /// Where the caption sits above the bottom edge.
  ///
  /// The event's name, its description, the track and the hashtags are the
  /// post — the navigation bar is a visitor. When the bar comes up the caption
  /// steps over it rather than being buried under frosted glass, which is what
  /// used to happen: the last line of a caption and the music pill sat behind
  /// the bar and simply could not be read.
  /// [context] because the bar's band depends on the device's bottom inset —
  /// see [AppNavbar.bandHeight].
  double _captionBottom(BuildContext context) {
    final video = _activeMediaIsVideo ? _videoControlsBand.h : 0.0;
    if (!_navBarUp) return video + 24.h;

    // Just clear of the bar, not a band above it.
    //
    // This used to be 24 + a hardcoded 96, which put the last hashtag some 40
    // dp above the top of the pill — a gap wide enough to read as a margin
    // somebody chose, on a card where every other element is pressed to an
    // edge. The bar publishes what it actually occupies now, so this is the
    // real height plus the air it needs, and the two cannot drift apart again
    // the next time the bar moves.
    return AppNavbar.bandHeight(context) + video + _kCaptionOverBar.h;
  }

  /// Whether there is a navigation bar below this card *and* it is up.
  ///
  /// Both halves, and the first one is the one that was missing.
  /// [FeedChrome.visible] is a static that outlives the shell owning the bar,
  /// so a card on a screen that has no bar read a `true` left over from the
  /// Home feed and cleared ninety-six points for nothing — the description and
  /// its hashtags floating with dead space beneath them. Logging out and
  /// continuing as a guest was the reliable way to see it: the guest feed is a
  /// route of its own with no bar, and the flag stayed set until the app was
  /// restarted.
  ///
  /// [FeedNavBarScope] answers the first half by where this card is in the
  /// tree, which is why a pushed shared-event page gets it right too — it is a
  /// sibling of the Home shell, not a descendant.
  bool get _navBarUp => FeedNavBarScope.of(context) && FeedChrome.visible.value;

  /// The description with its hashtags running on from the end of it.
  ///
  /// One string, so they flow as a single paragraph and wrap together: the tags
  /// pick up on whatever line the description finished on instead of opening a
  /// new one. They also come *before* the music pill now — the tags belong to
  /// the words, and the pill is a control that sits under the post rather than
  /// in the middle of it.
  ///
  /// Empty when there is neither, which is what hides the block entirely.
  String get _caption {
    final description = widget.event.description.trim();
    final tags = widget.event.contentTags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .map((t) => '#$t')
        .join(' ');
    if (description.isEmpty) return tags;
    if (tags.isEmpty) return description;
    return '$description $tags';
  }

  bool _sharingExternal = false;

  @override
  void dispose() {
    widget.activeCardIndex.removeListener(_onActiveCardChanged);
    _burst.dispose();
    FeedChrome.visible.removeListener(_rebuild);
    CommentCounts.instance.removeListener(_rebuild);
    _slideTimer?.cancel();
    _topCommentTimer?.cancel();
    // Hands the sound back before going: a card scrolled out of the PageView's
    // cache would otherwise keep the feed's one player held for a post that no
    // longer exists, and nothing else would ever release it.
    _music?.release(this);
    _mediaPageCtrl.dispose();
    // Only the one this card made. A registry handed in belongs to whoever
    // handed it over, and disposing it here would tear down an object they
    // still hold.
    if (widget.readiness == null) _readiness.dispose();
    super.dispose();
  }

  /// What the card was built holding — the Feed tab's copy of this post, or
  /// Following's, or a profile's. The bloc prefers its own record where it has
  /// one and falls back to this, which is what lets a post the bloc never
  /// fetched be liked at all.
  EventReactionState get _ownReaction => EventReactionState(
        likes: widget.event.likes,
        dislikes: widget.event.dislikes,
        userReaction: widget.event.userReaction,
      );

  void _toggleLike() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    final reaction =
        context.read<DiscoveryBloc>().state.reactions[widget.event.id] ??
            _ownReaction;
    context.read<DiscoveryBloc>().add(DiscoveryReactionToggled(
          widget.event.id,
          isLike: !reaction.liked,
          snapshot: _ownReaction,
        ));
  }

  /// A double-tap on the photo: likes, and says so.
  ///
  /// **Likes — it does not toggle.** This used to call [_toggleLike], so a
  /// second double-tap on a post took the like back off. Nobody double-taps a
  /// photo to un-like it; they do it because the first one felt good, or
  /// because they are not sure it registered. Taking the like away on the
  /// gesture people repeat when they are unsure is the worst possible answer,
  /// and it is the reason the burst matters: the heart is the app saying *yes,
  /// that landed*. The rail's heart is where un-liking lives, where it is one
  /// deliberate tap on a glyph that is visibly full.
  ///
  /// The burst plays every time regardless, including on a post already liked.
  /// The gesture was made; it gets an answer.
  void _doubleTapLike() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }

    _burst
      ..reset()
      ..forward();

    final reaction =
        context.read<DiscoveryBloc>().state.reactions[widget.event.id] ??
            _ownReaction;
    if (reaction.liked) {
      // Already liked, so nothing flips and the rail's heart will not pop.
      // The gesture still gets an answer — the burst above, and a tap for it
      // here, which is the one case this method owns its own feedback.
      HapticFeedback.lightImpact();
      return;
    }

    context.read<DiscoveryBloc>().add(DiscoveryReactionToggled(
          widget.event.id,
          isLike: true,
          snapshot: _ownReaction,
        ));
  }

  void _toggleSave() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    context
        .read<DiscoveryBloc>()
        .add(DiscoveryEventSaveToggled(widget.event.id));
  }

  /// The number on the comment glyph.
  ///
  /// Read live rather than from the event this card was built with, which is
  /// whatever the feed was fetched with and does not move when somebody
  /// comments. The badge sat at the old number until the list happened to be
  /// rebuilt — so posting a comment, closing the sheet, and finding the count
  /// unchanged was the ordinary experience of commenting.
  int get _commentCount =>
      CommentCounts.instance.countFor(widget.event.id) ??
      widget.event.commentCount;

  void _openComments({String? focusCommentId}) {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    EventCommentPage.show(
      context,
      widget.event,
      onCommentSent: _onCommentSent,
      focusCommentId: focusCommentId,
    );
  }

  /// A comment of this viewer's just went. Move the badge now.
  ///
  /// An event's comments are messages in its room, so there is no count in a
  /// response to read back — the server increments `Event.commentCount` on the
  /// same path (see chat's ws_handler), and this is the client's optimistic
  /// half of that. The next fetch confirms it.
  ///
  /// [event] rather than `widget.event`: the sheet follows the feed, so by the
  /// time a comment is sent it may be about a post two swipes further down.
  /// Counting it against the card that happened to open the sheet would put
  /// the badge on the wrong post.
  void _onCommentSent(EventDiscovery event) {
    CommentCounts.instance.adjust(event.id, 1, base: event.commentCount);
    // Keeps the Feed tab's own list honest for anything that rebuilds from it
    // rather than from the live count above.
    if (mounted) {
      context.read<DiscoveryBloc>().add(DiscoveryCommentAdded(event.id));
    }
  }

  void _share() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    final event = widget.event;
    if (event.pictures.isEmpty) return;
    final picture = event.pictures.first;
    GalleryShareSheet.show(
      context,
      // The event, not one of its photographs. This used to send
      // `pictures.first` and nothing else: the recipient got a photo with no
      // album name, no count, and no way to reach the event — and tapping it
      // opened the image viewer, which is the one place the event is not. The
      // first picture is still what the card shows, because it is what the
      // feed was showing.
      link: DeepLink(DeepLinkKind.event, id: event.id),
      imageUrl: picture.url,
      photoLabel: event.eventName,
      // The recipient is handed a URL and nothing else, so whether this costs
      // money has to travel with the message — see [PaidPhotoWatermark].
      paidPreview: PaidPhotoWatermark.shouldMark(
        price: picture.price,
        isPurchased: picture.isPurchased,
      ),
    );
  }

  /// Direct native OS share — its own tap target on the rail, not nested
  /// inside the "Send" sheet opened by [_share].
  Future<void> _shareExternal() async {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    if (_sharingExternal) return;
    final event = widget.event;
    if (event.pictures.isEmpty) return;
    setState(() => _sharingExternal = true);
    try {
      await shareOverlayPhotoExternally(
        context,
        imageId: event.pictures.first.id,
        photographerName: event.photographerName,
        eventName: event.eventName,
        description: event.description,
        link: DeepLink(DeepLinkKind.event, id: event.id),
      );
    } finally {
      if (mounted) setState(() => _sharingExternal = false);
    }
  }

  /// Asks where the post is going, then goes there. See [ShareTargetSheet].
  void _openShareTargets() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    if (widget.event.pictures.isEmpty) return;
    ShareTargetSheet.show(
      context,
      title: 'Share this event',
      onInApp: _share,
      onExternal: _shareExternal,
      // The first photograph stands for the album, which is the same one the
      // card was showing when the sheet opened over it.
      previewUrl: widget.event.pictures.first.url,
      previewTitle: widget.event.eventName,
      previewSubtitle: widget.event.photographerName.isEmpty
          ? null
          : 'by ${widget.event.photographerName}',
    );
  }

  void _openPhotographerProfile() {
    // On the guest feed [onTap] is the login sheet, the same trade the album
    // and every reaction on this card make. [openPhotographerProfile] would
    // ask on its own, but it would ask its own way and land the person on the
    // profile with the guest feed still underneath — this card's other gates
    // all go through [onTap], which signs them in and puts them on Home.
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    final event = widget.event;
    openPhotographerProfile(
      context,
      photographerId: event.photographerId,
      photographerName: event.photographerName,
      photographerProfileUrl: event.photographerProfileUrl,
    );
  }

  void _showMoreOptions() {
    if (!widget.isAuthenticated) {
      widget.onTap();
      return;
    }
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => EventMoreOptionsSheet(
        ext: ext,
        eventId: widget.event.id,
        onHide: widget.onHide,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;

    // Scales up out of the way when a comment sheet opens — see
    // [CommentPushArea].
    return CommentPushArea(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ── Full-bleed media background ─────────────────────────────────
          PostPhotoCarousel(
            pics: event.pictures,
            pageController: _mediaPageCtrl,
            showBlur: false,
            // Video is shown whole, exactly as photographs are — see
            // [PostPhotoCarousel.videoFit].
            //
            // `cover` reaches every edge by cropping: 9:16 is the shape phones
            // record and no screen is that shape, so covering a 19.5:9 card
            // scales a vertical clip up by about a fifth and throws away the
            // sides. Whoever stood at the edge of the shot is simply gone.
            // That was tried, reported as "some parts are cut", and reverted.
            //
            // **Filling the card is still the requirement** — it is just not
            // the clip's job. [MediaBackdrop] paints a blurred, scaled copy of
            // the clip's own first frame across the whole card, so the bands
            // carry the video's light rather than reading as dead space. When
            // that copy is missing the bands go dark, and *that* is the bug to
            // chase — not this fit. See [MediaBackdrop.blurhash].
            videoFit: BoxFit.contain,
            onDoubleTap: _doubleTapLike,
            onTap: _onCardTapped,
            cardIndex: widget.cardIndex,
            activeCardIndex: widget.activeCardIndex,
            readiness: _readiness,
            // The scrubber has to clear the navigation bar the same way the
            // caption does. Only while the bar is actually up: with it hidden
            // the player owns the bottom edge and the controls belong on it.
            videoControlsBottomInset:
                _navBarUp ? AppNavbar.bandHeight(context) : 0,
            onVideoEnded: _onVideoEnded,
            onMediaChanged: (i) {
              if (i == _mediaIndex) return;

              // A change this card did not ask for is a swipe, and a swipe
              // ends the automatic slide — see [_slideDone].
              final wasSelfDriven = _selfDrivenSlide;
              _selfDrivenSlide = false;
              if (!wasSelfDriven) _slideDone = true;

              setState(() => _mediaIndex = i);

              // Where the CTA lives, and so where the slide has finished its
              // job even when it got there under its own power.
              if (i >= _exploreEvery - 1) _slideDone = true;

              // Swiping onto a video silences the music and swiping back off
              // one restores it — see [_wantsMusic].
              _syncMusic();
              _syncAutoSlide();
            },
          ),

          // ── Bottom gradient scrim for text legibility ───────────────────
          //
          // It stops short of the very bottom, and that is deliberate: the
          // floating nav bar sits in the last ~100px, and this used to run to
          // 67 % black straight underneath it. The bar frosts whatever is
          // behind it, so it was faithfully blurring a near-black gradient and
          // reading as an opaque slab — no tint or blur radius could have
          // fixed that, because there was genuinely nothing back there to see.
          //
          // ── The double-tap heart ────────────────────────────────────────
          //
          // Directly over the media and under everything else: it belongs to
          // the photograph, and it must not land on top of the caption or the
          // rail — a heart the size of a fist over somebody's own words reads
          // as an error state for the fifth of a second it is there.
          //
          // Always in the tree rather than added and removed. It is a scale
          // and an opacity on one glyph; keeping it mounted costs nothing and
          // means a second double-tap replays it from the top instead of
          // waiting for a rebuild.
          Positioned.fill(
            child: Center(child: HeartBurst(ctrl: _burst)),
          ),

          // The caption sits above this band, so it keeps the contrast it
          // needs; the strip the bar occupies is left as photo.
          //
          // Only the strip a bar is actually using. With no bar below the card
          // — the guest feed, a pushed shared-event page — the gradient runs
          // to the bottom edge, where the caption now is. Held back regardless,
          // it left a lit band under the darkest part of the scrim and the
          // caption sitting above both. See [_navBarUp].
          //
          // The scrim, the caption and the rail are all chrome over the photo,
          // and all of it goes while a comment sheet is open — see
          // [CommentSheetHide]. The band above the sheet is media and nothing
          // else, which is what the designs draw.
          Positioned(
            left: 0,
            right: 0,
            bottom: _navBarUp ? AppNavbar.bandHeight(context) : 0,
            height: 220,
            child: const CommentSheetHide(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xAA000000)],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── "Explore event photos" ───────────────────────────────────────
          //
          // Centred on the photo rather than tucked into a corner: it is the
          // way into the album now that a tap belongs to the chrome, and it
          // has to be found without being hunted for. It comes and goes with
          // the photo showing — see [_showExploreCta].
          if (_showExploreCta)
            Positioned.fill(
              child: CommentSheetHide(
                child: Align(
                  alignment: const Alignment(0, -0.05),
                  child: ExploreEventCta(
                    label: _exploreCtaLabel,
                    onTap: _openEventPhotos,
                  ),
                ),
              ),
            ),

          // ── Sound switch ─────────────────────────────────────────────────
          //
          // Rides in the navigation bar's band and appears with it. Only when
          // this card actually holds the feed's player: a mute button on a post
          // making no sound is a control with nothing to control, and there is
          // exactly one player, so at most one card can offer it.
          if (_music != null && _navBarUp)
            ValueListenableBuilder<FeedMusicNowPlaying?>(
              valueListenable: _music!.nowPlaying,
              builder: (context, playing, _) {
                if (playing == null || playing.eventId != event.id) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  right: 16.w,
                  bottom: AppNavbar.bandHeight(context) + 8,
                  child: CommentSheetHide(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _music!.muted,
                      builder: (context, muted, __) => FeedVolumeButton(
                        muted: muted,
                        onTap: _music!.toggleMute,
                      ),
                    ),
                  ),
                );
              },
            ),

          // ── Sound switch — video ─────────────────────────────────────────
          //
          // The same widget, in the same place, as the soundtrack's. A video's
          // mute lived in the player's own overlay, top-right, behind the
          // tap-to-reveal controls that fade out on a timer — so on the feed it
          // was invisible nearly all the time, and in a different corner from
          // the sound switch people had already learnt.
          //
          // The two can never collide: a soundtrack is released the moment a
          // card reaches a video slide (see [FeedMusicController]), so the
          // block above renders nothing whenever this one does.
          //
          // [VideoMutePreference] is the state, not a flag of this card's: it
          // is what every player reads and what the one on screen listens to,
          // so setting it here reaches the player without this card having to
          // hold a reference to it.
          if (_activeMediaIsVideo && _navBarUp)
            Positioned(
              right: 16.w,
              bottom: AppNavbar.bandHeight(context) + 8,
              child: CommentSheetHide(
                child: ValueListenableBuilder<bool>(
                  valueListenable: VideoMutePreference.notifier,
                  builder: (context, muted, __) => FeedVolumeButton(
                    muted: muted,
                    sourceName: 'video',
                    onTap: () => VideoMutePreference.muted = !muted,
                  ),
                ),
              ),
            ),

          // ── Bottom-left caption ──────────────────────────────────────────
          // Sits above the video's scrubber rather than over it — see
          // [_videoControlsBand] — and steps up over the navigation bar when
          // that appears, see [_captionBottom].
          AnimatedPositioned(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            left: 16.w,
            right: 88.w,
            bottom: _captionBottom(context),
            child: CommentSheetHide(
              // The block's height eases on the same curve and duration as its
              // position above, so the two stop disagreeing.
              //
              // [AnimatedPositioned] animates where the bottom edge sits — for
              // the navigation bar arriving, and for the taller band a video
              // slide needs. The column's *height* was not animated at all, so
              // whenever both moved at once the edge glided while the content
              // jumped. Expanding the caption or the hashtags had the same
              // problem on its own: a bare setState, snapping to full height in
              // one frame.
              //
              // Bottom-aligned because that is the edge being held: growing
              // upward is what this column does, and animating from any other
              // anchor would move the wrong end of it.
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                alignment: Alignment.bottomLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ── The standout comment ───────────────────────────────
                    //
                    // Above the post's own text, exactly as Shorts stacks it:
                    // comment, then who made this, then what they said about
                    // it. Everything is on screen at once.
                    //
                    // It used to *take* the caption's line for five seconds
                    // and then give it back, which cost the description and
                    // the hashtags for as long as the comment was up and cost
                    // the comment for the rest of the time. Nothing here hides
                    // anything else now, so there is no timer, nothing to
                    // remember about which cards have had their turn, and no
                    // reason to suppress it while the caption is expanded.
                    //
                    // It pops in a moment after the card lands rather than
                    // arriving with it — see [_syncTopComment]. Rising as it
                    // fades, because the column is anchored to its bottom
                    // edge: the capsule appearing pushes everything below it
                    // down, so coming up from under the name is the direction
                    // that movement is already going.
                    if (widget.event.topComment != null && _showTopComment) ...[
                      TweenAnimationBuilder<double>(
                        // Keyed to the comment so a recycled card replays the
                        // arrival for its own post instead of inheriting a
                        // finished animation.
                        key: ValueKey(widget.event.topComment!.id),
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 8.h),
                            child: child,
                          ),
                        ),
                        child: TopCommentLine(
                          comment: widget.event.topComment!,
                          onTap: () => _openComments(
                            focusCommentId: widget.event.topComment!.id,
                          ),
                        ),
                      ),
                      SizedBox(height: AppSpacing.sm.h),
                    ],

                    // The title and who shot it, read as one sentence —
                    // "Sunset at Labadi by Kwame Mensah".
                    //
                    // A [Wrap] rather than a [Row], because the two names are
                    // arbitrary lengths and together they routinely do not fit.
                    // In a Row the only outcomes are an overflow or two
                    // half-ellipsised names, and a truncated event name next to
                    // a truncated person reads as neither. Wrapping keeps both
                    // whole: the creator drops to a second line when the pair
                    // is too wide, and comes back up when it is not.
                    //
                    // Wrap measures each child against the full available
                    // width, so an event name too long even on a line of its
                    // own still ellipsizes rather than overflowing.
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6.w,
                      runSpacing: 2.h,
                      children: [
                        Text(
                          event.eventName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        // "by" and the name are one unit: breaking between them
                        // would strand a "by" at the end of the first line.
                        // Empty when the event carries no photographer name,
                        // rather than a "by" with nothing after it.
                        if (_creatorLabel(event).isNotEmpty)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            // The same destination the avatar below opens. It
                            // was a placeholder `() => null` — a name that
                            // looked tappable and was not.
                            onTap: _openPhotographerProfile,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'by',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.6),
                                    fontSize: 9.sp,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(width: 4.w),
                                // Flexible directly under the Row — it applies
                                // FlexParentData, which only a Flex can accept.
                                // Nested inside the GestureDetector it threw on
                                // every build and left the name unable to
                                // shrink, which is what overflowed the row.
                                Flexible(
                                  child: Text(
                                    _creatorLabel(event),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.sp,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                // After the name rather than before it, so an
                                // ellipsised long name does not push the badge
                                // off the row — the tick is the part that must
                                // survive the truncation.
                                if (event.photographerVerified) ...[
                                  SizedBox(width: 4.w),
                                  VerifiedBadge(
                                    size: 14,
                                    onImage: true,
                                    category:
                                        event.photographerVerificationCategory,
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),

                    // The description and the hashtags are one caption, in that
                    // order — the tags run on from the last sentence rather
                    // than starting a block under it, the way a caption is
                    // written everywhere else. Two [ExpandableCaption]s meant
                    // two separate "more" links and two things to expand for
                    // what reads as one paragraph.
                    if (_caption.isNotEmpty) ...[
                      SizedBox(height: AppSpacing.xs.h),
                      ExpandableCaption(
                        text: _caption,
                        collapsedMaxLines: 2,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 14.sp,
                          height: 1.3,
                        ),
                        linkStyle: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    // ── Now playing ─────────────────────────────────────────────
                    // Lit only while this card actually holds the feed's one
                    // player, so exactly one pill can be visible at a time. A
                    // scored event whose turn has not come shows nothing, which is
                    // the honest answer — the pill is a statement about sound, not
                    // a badge saying music exists.
                    //
                    // But its *space* is held from the first frame, on any card
                    // with a track to play. The pill cannot arrive with the card:
                    // claiming publishes null immediately, then waits out the
                    // controller's settle delay, then loads the source over the
                    // network — so it lands half a second or more after you have
                    // started reading. This column is pinned by its bottom edge
                    // and grows upward, so inserting the pill then shoved the
                    // title and description up in a single frame, once per card,
                    // every time the feed was scrolled.
                    //
                    // Holding the row costs the silent cards nothing, because a
                    // card without music never renders it at all.
                    if (_music != null && event.music.isNotEmpty)
                      ValueListenableBuilder<FeedMusicNowPlaying?>(
                        valueListenable: _music!.nowPlaying,
                        builder: (context, playing, _) {
                          final live =
                              playing != null && playing.eventId == event.id;
                          // The event's first track stands in until the real one
                          // is known. Only its *height* is ever seen — the pill is
                          // fully transparent until `live` — and every pill is one
                          // line tall whatever it names, so the space held is the
                          // space eventually filled.
                          final track =
                              live ? playing.track : event.music.first;
                          return Padding(
                            padding: EdgeInsets.only(top: AppSpacing.xs.h),
                            child: IgnorePointer(
                              // An invisible pill must not take taps that belong
                              // to the photograph behind it.
                              ignoring: !live,
                              child: AnimatedOpacity(
                                opacity: live ? 1 : 0,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: _music!.muted,
                                  builder: (context, muted, __) =>
                                      FeedMusicPill(
                                    track: track,
                                    muted: muted,
                                    onToggleMute: _music!.toggleMute,
                                    onOpenTrack: () => MusicTrackSheet.show(
                                      context,
                                      track,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),

          // ── Right action rail ─────────────────────────────────────────────
          //
          // Stretched top to bottom and anchored by [_railAnchor], so where the
          // rail sits is a fraction of the card rather than a number of pixels
          // from an edge.
          Positioned(
            right: 12.w,
            top: 0,
            bottom: 0,
            child: CommentSheetHide(
              child: Align(
                alignment: _railAnchor,
                // The rail keeps its natural height even when the card is
                // shorter than it, and is clipped rather than squeezed.
                //
                // Stretching the [Positioned] hands this column a *tight*
                // height, which is the card's — and when a comment sheet opens,
                // [CommentPushArea] relays the whole card out into the strip
                // above the sheet. Around 253 dp the rail's ~290 dp of avatar,
                // follow button and five reactions no longer fit, and a Column
                // cannot shrink: it overflowed, which in debug is 37 px of
                // stripes across a card somebody is reading comments on.
                //
                // Sizing to the child instead is the same remedy
                // [CommentPushArea.fillsBand] applies to column-shaped cards one
                // level up, for the same reason. It costs nothing at full
                // height, where the rail fits and this box is exactly the
                // column: only once the band is shorter than the rail does it
                // start clipping, and by then [CommentSheetHide] has the rail
                // most of the way faded out — the designs draw that band as
                // media and nothing else.
                //
                // Anchored on [_railAnchor] here too, the same fraction the
                // [Align] outside uses, so the rail slides up continuously as
                // the band closes instead of jumping the moment it stops
                // fitting.
                child: ConstraintsTransformBox(
                  constraintsTransform:
                      ConstraintsTransformBox.maxHeightUnconstrained,
                  alignment: _railAnchor,
                  // Clipped, not striped: an overflow indicator here is a
                  // report about chrome that is on its way out, and there is
                  // nothing for anyone to act on.
                  clipBehavior: Clip.hardEdge,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.bottomCenter,
                        children: [
                          Semantics(
                            button: true,
                            label: "View ${_creatorLabel(event)}'s profile",
                            child: GestureDetector(
                              onTap: _openPhotographerProfile,
                              child: CircleAvatar(
                                radius: 20.r,
                                backgroundColor: Colors.white24,
                                backgroundImage: event.photographerProfileUrl !=
                                        null
                                    ? CachedNetworkImageProvider(
                                        event.photographerProfileUrl!,
                                        cacheManager: JpergImageCache.instance,
                                      )
                                    : null,
                                child: event.photographerProfileUrl == null
                                    ? Text(
                                        avatarInitial(_creatorLabel(event)),
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: -8.h,
                            child: FollowButton(
                              photographerId: event.photographerId,
                              onImage: true,
                              compact: true,
                              initialFollowing: event.isFollowed,
                              onLoginRequired:
                                  widget.isAuthenticated ? null : widget.onTap,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 26.h),
                      // The bookmark and the heart both read bloc state: the
                      // reaction has to come from there rather than from the
                      // event this card was built with, or a like in Following
                      // would be recorded and never shown — see
                      // [EventReactionState].
                      BlocBuilder<DiscoveryBloc, DiscoveryState>(
                        buildWhen: (prev, next) =>
                            prev.savedEventIds != next.savedEventIds ||
                            prev.reactions[widget.event.id] !=
                                next.reactions[widget.event.id],
                        builder: (context, state) {
                          // The bloc's record where it has one, this card's own
                          // copy otherwise — the first time a post is liked in
                          // Following there is nothing in the bloc yet.
                          final reaction =
                              state.reactions[event.id] ?? _ownReaction;
                          return MediaReactionRail(
                            actions: [
                              // The heart is always here. Closing the thread is
                              // the owner declining a conversation, not
                              // declining reactions — see [_commentsAllowed].
                              //
                              // Where they have closed it the comment glyph
                              // stays, drawn unavailable: a rail with no comment
                              // button at all reads as one that never had one,
                              // and their decision is worth stating.
                              MediaReaction.like(
                                liked: reaction.liked,
                                count: reaction.likes,
                                onTap: _toggleLike,
                              ),
                              if (_commentsAllowed)
                                MediaReaction.comment(
                                  count: _commentCount,
                                  onTap: _openComments,
                                )
                              else
                                MediaReaction.commentsDisabled(
                                  count: _commentCount,
                                ),
                              MediaReaction.bookmark(
                                saved: state.savedEventIds.contains(event.id),
                                onTap: _toggleSave,
                              ),
                              // One button, two destinations, named in the sheet it
                              // opens — the paper plane and the share arrow beside it
                              // were two buttons for one intention.
                              MediaReaction.share(
                                busy: _sharingExternal,
                                onTap: _openShareTargets,
                              ),
                              MediaReaction.more(onTap: _showMoreOptions),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
