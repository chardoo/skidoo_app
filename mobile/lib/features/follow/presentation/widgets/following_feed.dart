import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/cache/disk_cache.dart';
import 'package:jperg_app/core/cache/hidden_events.dart';
import 'package:jperg_app/core/session/view_reporter.dart';
import 'package:flutter/material.dart';
import 'package:jperg_app/core/common/widgets/app_widgets.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/utils/snackbar_utils.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/full_bleed_event_card.dart';
import 'package:jperg_app/features/follow/data/follow_repository.dart';
import 'package:jperg_app/features/follow/presentation/widgets/feed_suggestions_card.dart';
import 'package:jperg_app/features/follow/presentation/widgets/following_empty_state.dart';
import 'package:jperg_app/features/music/presentation/feed_music_warmup.dart';
import 'package:jperg_app/l10n/app_localizations.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/features/discovery/presentation/utils/feed_prefetch.dart'
    as prefetch;

/// The "Following" feed: posts from the creators the user follows, backed by
/// `FollowRepository.getFollowFeed`, with a card of suggested creators dealt
/// in every [eventsPerSuggestionCard] posts — the next five each time.
/// Someone who already follows a couple of people never sees the empty tab, so
/// without those cards the app would never offer them anyone new.
///
/// Pages one post at a time, exactly as `events_feed.dart`'s Feed tab does —
/// a vertical [PageView] that snaps, so the two tabs feel the same under the
/// thumb rather than one gliding and the other catching.
///
/// This did scroll continuously for a while, because as a page the suggestions
/// card was stretched to the whole viewport for the sake of five rows and no
/// arrangement of them could fill the rest — top, centre and bottom each just
/// moved the empty half elsewhere. Stretching was the actual problem, though,
/// not paging: the Feed tab already deals non-post cards (ads, requests) into
/// its pager and keeps them their own size by wrapping them in a [FittedBox],
/// which centres the card in the page instead of pulling it apart. The same
/// wrapper is used here, so the card stays card-shaped and the feed still
/// snaps.
class FollowingFeed extends StatefulWidget {
  const FollowingFeed({
    super.key,
    this.chromeTopPadding = 0,
    this.loadSuggestions,
    this.loadFeed,
  });

  /// Posts between one suggestion card and the next.
  static const eventsPerSuggestionCard = 5;

  /// Creators per card — the "first five, then the next five" of the design.
  static const suggestionsPerCard = 5;

  /// Fewest creators worth giving a whole page to.
  ///
  /// The slices are disjoint, so the last one is whatever is left over: six
  /// suggestions dealt cards of five and then **one**, and a full-screen page
  /// introducing a single creator reads as a mistake. Below this the remainder
  /// is dropped rather than shown — except on the very first card, where a
  /// short list still beats no suggestions at all on a small platform.
  static const minSuggestionsPerCard = 3;

  /// How far the empty state has to start below the floating header to clear
  /// it.
  ///
  /// Only the empty state needs this. It is a static list pinned to the top of
  /// the tab, so without it the headline lands on the status bar. Everything
  /// else here scrolls, and scrolling under a floating header is what a
  /// floating header is for — the posts are full-bleed and meant to run
  /// beneath it.
  final double chromeTopPadding;

  /// Overrides where the interleaved suggestions come from. Tests only.
  final Future<List<SuggestedPhotographer>> Function(int limit)?
      loadSuggestions;

  /// Overrides where the posts come from. Tests only.
  final Future<({List<EventDiscovery> events, bool hasMore})> Function(
      int page, int limit)? loadFeed;

  @override
  State<FollowingFeed> createState() => FollowingFeedState();
}

class FollowingFeedState extends State<FollowingFeed> {
  final _repo = FollowRepository();
  final _activeCardIndex = ValueNotifier<int>(0);
  final _pageCtrl = PageController();

  /// The post being watched, reported when the reader moves on. This feed is
  /// ranked with the same re-view penalty the discover feed uses — see
  /// [ViewWatch], and `EventsFeedState`, which does exactly this.
  final _watch = ViewWatch();

  /// The slots the last build laid out, so the page callback can reason about
  /// what it landed on without rebuilding them.
  List<FeedSlot> _slots = const [];

  List<EventDiscovery> _events = [];

  /// The card Hide just took off the screen, and where it sat, in case Undo is
  /// pressed. Held rather than recomputed: by the time the snackbar closes the
  /// list may have grown underneath it, so the index is a hint and the event is
  /// the thing that has to come back.
  (int, EventDiscovery)? _undoHide;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _page = 1;

  List<SuggestedPhotographer> _suggestions = [];
  bool _loadingSuggestions = false;
  bool _hasMoreSuggestions = true;
  int _suggestionLimit = _suggestionPageSize;

  /// Whether the user followed anyone as far as this session knows. Compared
  /// against the live set to spot the moment the last follow is undone.
  /// Who was followed last time this feed looked.
  ///
  /// The *set*, not a count or a flag. Following one creator and unfollowing
  /// another between two notifications leaves the count identical and the
  /// feed completely different, and a flag cannot tell "nobody" from
  /// "somebody new" at all — which is what left this tab showing an empty
  /// state after the follow that was meant to fill it.
  Set<String> _followedWhenLoaded = Set.of(FollowRepository.followedIds);

  static const _initialLimit = 8;
  static const _pageLimit = 20;

  /// How many suggestions to ask for at a time. Four cards' worth, so the
  /// user has to scroll a long way before another fetch is needed.
  static const _suggestionPageSize = 20;

  /// Back to the first post, and ask the server what is new.
  ///
  /// The Following half of what tapping Home does when Home is already the tab
  /// you are on — see [EventsFeedState.resetAndRefresh], which this matches on
  /// purpose. Two feeds that behave differently under the same button would be
  /// two things to learn.
  ///
  /// The jump is instant: scrolling back through a long feed is a journey
  /// nobody asked for, and every post on the way would start playing.
  ///
  /// [_load] keeps whatever is on screen while it runs and only shows a
  /// spinner when there is nothing to keep, so this reads as going back to the
  /// top rather than as the feed emptying.
  void resetAndRefresh() {
    if (_pageCtrl.hasClients && _pageCtrl.page != null && _pageCtrl.page! > 0) {
      _pageCtrl.jumpToPage(0);
    }
    // They have left the post they were on, whatever the refresh brings back.
    // The index itself is left to the page callback, which fires for the jump
    // above and carries the rest of the bookkeeping with it.
    _watch.hidden();
    _load(userInitiated: true);
  }

  /// Tell the watch which post is on screen — null for a suggestions card,
  /// which is not one. Called from everywhere the answer can change, including
  /// after a load, since the page callback never fires for the post the feed
  /// opens on.
  void _syncWatch() {
    final index = _activeCardIndex.value;
    final slot = index >= 0 && index < _slots.length ? _slots[index] : null;
    _watch.showing(slot?.event?.id);
  }

  @override
  void initState() {
    super.initState();
    FollowRepository.followedRevision.addListener(_onFollowedChanged);
    _restoreFromDisk();
    // Read the hidden set before the first request can answer, then re-filter
    // what the disk restore already painted. The load is a no-op after the
    // first screen asks for it, so this costs nothing on later opens.
    HiddenEvents.load().then((_) {
      if (mounted && _events.isNotEmpty) {
        setState(() => _events = HiddenEvents.filter(_events, (e) => e.id));
      }
    });
    _load();
    _loadSuggestions();
  }

  /// Paint the last-seen posts before the request goes out.
  ///
  /// Synchronous, so this lands in the first frame — the tab opens to content
  /// rather than to a spinner, and with no connection it opens to content
  /// rather than to an error. The photos come with it: their bytes are already
  /// in the image cache, and what was missing was only the list saying which
  /// ones to draw.
  ///
  /// `_loading` stays false afterwards so the refresh runs underneath. If it
  /// succeeds the list is replaced; if it fails the cached posts stay up,
  /// which for somebody with no signal is the whole point.
  void _restoreFromDisk() {
    // Not when a loader has been injected: that is a test or a preview
    // driving this widget with its own data, and the real account's cache
    // has nothing to do with it.
    if (widget.loadFeed != null) return;
    try {
      final cached = sl<DiskCache>(instanceName: kFollowingFeedCache).restore();
      if (cached.isEmpty) return;
      final events = <EventDiscovery>[];
      for (final row in cached.rows) {
        try {
          events.add(EventDiscovery.fromMap(row));
        } catch (_) {
          // One unreadable row is not worth losing the rest of the screen.
        }
      }
      if (events.isEmpty) return;
      _events = HiddenEvents.filter(events, (e) => e.id);
      _loading = false;
      // Where the paging had got to, not just what it had fetched. Restoring
      // three pages of posts as "page 1" would make the next load-more ask
      // for page 2 — posts already on screen, appended a second time.
      _page = cached.page;
      _hasMore = cached.hasMore;
    } catch (_) {
      // No cache is simply a cold start.
    }
  }

  @override
  void dispose() {
    // Leaving the tab ends the look in progress; the last post of a session
    // would otherwise never be reported.
    _watch.hidden();
    FollowRepository.followedRevision.removeListener(_onFollowedChanged);
    _pageCtrl.dispose();
    _activeCardIndex.dispose();
    super.dispose();
  }

  /// Unfollowing the last creator empties this feed by definition — every
  /// post in it came from someone the user has just stopped following. So the
  /// posts go immediately, which puts the empty state (and its suggestions)
  /// on screen without waiting for a request to come back and confirm it.
  ///
  /// Only the transition *to* empty acts. Following someone must not swap the
  /// view out from under a user working down a list of suggestions, and an
  /// empty set at startup means "nothing seeded yet", not "follows nobody".
  /// Follow somebody, and their posts are here — without closing the app.
  ///
  /// This used to answer one question: did the last follow just go, leaving
  /// nobody? It cleared the feed for that and ignored every other change. So
  /// the case the tab exists for — opening it with no follows, tapping
  /// Follow on a suggested creator, and expecting to see their work —
  /// did nothing at all, and the only way to the posts was to restart the
  /// app. Following a second creator while already following one was the
  /// same: their posts appeared whenever the feed happened to be rebuilt.
  ///
  /// Three outcomes now, and the middle one is the fix:
  ///
  ///   * **nobody left** — clear, without a request. The empty state is the
  ///     answer and asking the server for the posts of nobody is a round
  ///     trip whose result we already know.
  ///   * **somebody new** — fetch. Their posts are not in what is on screen
  ///     and cannot be filtered into it.
  ///   * **only departures** — drop theirs from what is already here. The
  ///     rest of the feed is still correct, and refetching would throw away
  ///     a scroll position to replace a list with most of itself.
  void _onFollowedChanged() {
    if (!mounted) return;

    final now = Set.of(FollowRepository.followedIds);
    final gained = now.difference(_followedWhenLoaded);
    final lost = _followedWhenLoaded.difference(now);
    if (gained.isEmpty && lost.isEmpty) return;
    _followedWhenLoaded = now;

    if (now.isEmpty) {
      setState(() {
        _events = [];
        _hasMore = false;
        _loading = false;
        _error = null;
      });
      return;
    }

    if (gained.isNotEmpty) {
      _load();
      return;
    }

    // Only unfollows. Whoever is gone takes their posts with them.
    setState(() {
      _events = _events
          .where((e) => !lost.contains(e.photographerId))
          .toList(growable: false);
    });
  }

  Future<void> _load({bool userInitiated = false}) async {
    setState(() {
      // Only when there is nothing to read. With posts already restored from
      // disk this is a refresh happening underneath them, and a spinner over
      // content that is on screen and correct would undo the restore.
      _loading = _events.isEmpty;
      _error = null;
    });
    try {
      final result = widget.loadFeed != null
          ? await widget.loadFeed!(1, _initialLimit)
          : await _repo.getFollowFeed(page: 1, limit: _initialLimit);
      if (!mounted) return;
      setState(() {
        // Filtered on arrival, not just where Hide was tapped. The server does
        // not know what this reader has hidden, so every page it sends can
        // carry one back — which is exactly how "You won't see this event
        // again" was being broken on this screen.
        _events = HiddenEvents.filter(
          // The same rule the Feed tab uses, through the same helper: the post
          // on screen when the fetch lands does not move unless the reader
          // asked for a new deal. See [DiscoveryBloc.keepFirst].
          DiscoveryBloc.keepFirst(
            result.events,
            onScreen: userInitiated || _events.isEmpty ? null : _events.first,
          ),
          (e) => e.id,
        );
        _loading = false;
        // Reset here rather than before the request: a refresh that fails
        // leaves the restored pages on screen, and calling those "page 1"
        // would make the next load-more refetch pages already shown.
        _page = 1;
        _hasMore = result.hasMore;
      });
      // The page has landed — the soundtracks at the top of it start onto the
      // disk now, so the card the tab opens on has a local file to play rather
      // than a redirect and a buffer to sit through.
      warmFeedSoundtracks(_events);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final next = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final result = widget.loadFeed != null
          ? await widget.loadFeed!(next, _pageLimit)
          : await _repo.getFollowFeed(page: next, limit: _pageLimit);
      if (!mounted) return;
      setState(() {
        _page = next;
        _events = [
          ..._events,
          // Deduped as well as filtered, for the same reason the Feed tab is:
          // a post kept on top because the re-deal demoted it off page one is
          // by construction waiting on a later page, and two pages of one
          // PageView cannot carry the same key.
          ...DiscoveryBloc.withoutSeen(
            HiddenEvents.filter(result.events, (e) => e.id),
            _events,
          ),
        ];
        _loadingMore = false;
        _hasMore = result.hasMore;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  /// Fetches the pool the interleaved cards are sliced from.
  ///
  /// [grow] asks for a bigger page than last time. The endpoint has no cursor
  /// — it returns the best matches, minus anyone already followed — so more
  /// suggestions means asking for a longer list and keeping what's new.
  Future<void> _loadSuggestions({bool grow = false}) async {
    if (_loadingSuggestions || (grow && !_hasMoreSuggestions)) return;
    _loadingSuggestions = true;
    final limit =
        grow ? _suggestionLimit + _suggestionPageSize : _suggestionLimit;

    try {
      final results = widget.loadSuggestions != null
          ? await widget.loadSuggestions!(limit)
          : await _repo.getSuggestedPhotographers(limit: limit);
      if (!mounted) return;
      setState(() {
        _suggestionLimit = limit;
        // The endpoint answers from the top each time, so a grown fetch
        // repeats what we already have; only the tail is new.
        _hasMoreSuggestions = results.length > _suggestions.length;
        _suggestions = results;
      });
    } catch (_) {
      // Suggestions are an extra on this screen, never the point of it — a
      // failed fetch just means no card this time.
      if (mounted) setState(() => _hasMoreSuggestions = false);
    } finally {
      _loadingSuggestions = false;
    }
  }

  /// Hide a card: off the screen now, written down when the snackbar goes.
  ///
  /// The card used to leave only inside the `.then` below — that is, several
  /// seconds later, when the snackbar closed. Tapping Hide appeared to do
  /// nothing at all, which is the whole of "it does not hide, but it works
  /// nicely on the feed": Discover has always removed the card on the tap and
  /// kept the removal pending until the snackbar resolves.
  ///
  /// Three steps, the same three Discover uses. Remove now, put it back on
  /// Undo, and only persist once Undo is no longer on offer — hiding writes to
  /// storage, and a hide that was taken back must leave nothing behind.
  void _onHide(String eventId) {
    final index = _events.indexWhere((e) => e.id == eventId);
    if (index < 0) return;

    setState(() {
      _undoHide = (index, _events[index]);
      _events = [..._events]..removeAt(index);
    });

    AppSnackBar.withAction(
      context,
      AppLocalizations.of(context)!.discoveryContentHidden,
      actionLabel: AppLocalizations.of(context)!.discoveryUndo,
      onAction: _undoLastHide,
    ).then((reason) {
      if (reason == SnackBarClosedReason.action) return;
      // Nothing left to undo means Undo already ran — the snackbar can report
      // its own dismissal after the action has been handled.
      if (_undoHide == null) return;
      _undoHide = null;
      // Written somewhere that outlives this widget, or the next fetch hands
      // the card straight back: the server does not know what this reader has
      // hidden. See [HiddenEvents].
      HiddenEvents.hide(eventId);
    });
  }

  void _undoLastHide() {
    final restore = _undoHide;
    _undoHide = null;
    if (restore == null || !mounted) return;
    final (index, event) = restore;
    setState(() {
      // A load-more may have landed inside the undo window, so the old index is
      // a hint rather than a guarantee.
      _events = [..._events]..insert(index.clamp(0, _events.length), event);
    });
  }

  /// Which slot owns the screen: with a pager, simply the page landed on.
  ///
  /// While this feed scrolled freely there was no such thing — two slots were
  /// on screen for most of a swipe — so it measured which covered the most,
  /// keyed off a [GlobalKey] per slot. Snapping removes the question and the
  /// bookkeeping with it.
  ///
  /// A suggestions page winning is meaningful, not a miss: its index matches
  /// no post card, which is what stops a video or a soundtrack playing under a
  /// card the reader is looking at.
  void _onPageChanged(int pageIndex) {
    if (pageIndex == _activeCardIndex.value) return;
    _activeCardIndex.value = pageIndex;
    _onActiveSlotChanged(pageIndex);
  }

  void _onActiveSlotChanged(int slotIndex) {
    _syncWatch();
    // Backstop for the drag-time check — a slot reached without a drag never
    // produces a scroll update.
    _maybeLoadMore(slotIndex.toDouble());

    // The next event's opening frame, decoded while this card is being read.
    // Suggestion slots are skipped: they carry no event, and the post below
    // one is what a swipe is heading for.
    final below = _eventsAfter(slotIndex);
    prefetch.warmEventFirstFrames(context, below);

    // And their soundtracks. The posts below only — the card in front holds
    // the player and is streaming its own track. See [warmFeedSoundtracks] for
    // why calling this on every slot is cheap.
    warmFeedSoundtracks(below);

    // Top the pool up before the last slice is reached, so the next card is
    // ready rather than silently skipped.
    final slicesUsed =
        _slots.take(slotIndex + 1).where((s) => s.isSuggestions).length;
    final slicesAvailable =
        (_suggestions.length / FollowingFeed.suggestionsPerCard).ceil();
    if (slicesUsed >= slicesAvailable - 1) _loadSuggestions(grow: true);
  }

  /// The next few events below [slotIndex], creator-suggestion cards skipped.
  List<EventDiscovery> _eventsAfter(int slotIndex) {
    final out = <EventDiscovery>[];
    for (var i = slotIndex + 1;
        i < _slots.length && out.length < prefetch.kFeedWarmAhead;
        i++) {
      final event = _slots[i].event;
      if (event != null) out.add(event);
    }
    return out;
  }

  /// Ask for another page while the drag is still moving.
  ///
  /// `onPageChanged` fires once a swipe has settled, which is a whole card
  /// after the reader's intent was plain. On a slow connection that card is
  /// the difference between the next post being there and a spinner.
  void _maybeLoadMore(double leadingEdge) {
    // The trailing spinner is a slot nobody can swipe to, and counting it
    // would have the feed ask for more because of a widget that exists only
    // because it already did.
    if (prefetch.shouldLoadMore(
      leadingEdge: leadingEdge,
      itemCount: _slots.length,
      hasMore: _hasMore,
      isLoading: _loadingMore,
    )) {
      _loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;

    if (_loading) return const AppLoadingIndicator();

    // Only when there is nothing to read. A refresh that failed over posts
    // restored from disk is a failed refresh, not an empty screen — and with
    // no connection those posts are the only thing this tab has, so replacing
    // them with "wifi off" would undo the caching that just supplied them.
    if (_error != null && _events.isEmpty) {
      return AppErrorView(
        message: _error!,
        icon: Icons.wifi_off_outlined,
        onRetry: _load,
      );
    }

    // Nothing to page through yet. Rather than a dead-end message, the empty
    // state is the way out of it: suggested creators, each with its own
    // Follow button.
    if (_events.isEmpty) {
      return FollowingEmptyState(
        topPadding: widget.chromeTopPadding,
        onRefresh: () => _load(userInitiated: true),
      );
    }

    _slots = buildFollowingSlots(
      events: _events,
      suggestions: _suggestions,
    );

    // The slots are only known here, so this is the first moment the watch can
    // be told what a fresh list put under the reader. Idempotent for an
    // unchanged post, which is what makes it safe to say on every build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWatch();
    });

    return RefreshIndicator(
      onRefresh: () => _load(userInitiated: true),
      color: ext.accentGold,
      // The Feed tab's pager, to the letter: vertical, one slot per page,
      // snapping. See the note on [FollowingFeed] for why the suggestions card
      // no longer needs this to be a free-scrolling list.
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          // `page` is null until the controller is attached and laid out.
          final edge = _pageCtrl.hasClients ? _pageCtrl.page : null;
          if (edge != null) _maybeLoadMore(edge);
          return false;
        },
        child: PageView.builder(
          controller: _pageCtrl,
          scrollDirection: Axis.vertical,
          onPageChanged: _onPageChanged,
          itemCount: _slots.length + (_loadingMore ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == _slots.length) {
              return const Center(child: CircularProgressIndicator());
            }

            final slot = _slots[i];
            final suggestions = slot.suggestions;
            if (suggestions != null) {
              // Scaled to fit rather than stretched to fill — the same wrapper
              // the Feed tab puts round its ads and requests. Without it the
              // card is pulled to the height of the viewport and five rows of
              // creators float in a screen of empty space.
              return FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width,
                  child: FeedSuggestionsCard(suggestions: suggestions),
                ),
              );
            }

            final event = slot.event!;
            return FullBleedEventCard(
              key: ValueKey('following_event_${event.id}'),
              event: event,
              // The slot index, not the event index: it is matched against
              // [_activeCardIndex] to decide which card's video and music may
              // play, and a suggestions card matching nothing is the point —
              // nothing plays while one is on screen.
              cardIndex: i,
              activeCardIndex: _activeCardIndex,
              // A tap belongs to the chrome here, exactly as it does on the Feed
              // tab — the card handles it. The way into an album is the card's
              // own "Explore event photos", so this feed has no destination of
              // its own to hand down.
              onTap: () {},
              onHide: () => _onHide(event.id),
            );
          },
        ),
      ),
    );
  }
}

/// The pages of the Following feed, in order: every [eventsPerCard] posts is
/// followed by the next slice of [suggestionsPerCard] creators, for as long as
/// slices last.
///
/// A pure function of the two lists — no cursor to drift — so the page at a
/// given index is the same on every rebuild, and appending posts or
/// suggestions never reshuffles what came before.
List<FeedSlot> buildFollowingSlots({
  required List<EventDiscovery> events,
  required List<SuggestedPhotographer> suggestions,
  int eventsPerCard = FollowingFeed.eventsPerSuggestionCard,
  int suggestionsPerCard = FollowingFeed.suggestionsPerCard,
  int minPerCard = FollowingFeed.minSuggestionsPerCard,
}) {
  final slots = <FeedSlot>[];
  var slice = 0;

  for (var i = 0; i < events.length; i++) {
    slots.add(FeedSlot.event(events[i]));

    if ((i + 1) % eventsPerCard != 0) continue;

    final start = slice * suggestionsPerCard;
    final remaining = suggestions.length - start;
    if (remaining <= 0) continue;
    // A page for one creator is not worth a page. The slices are disjoint, so
    // the last one is the remainder — six suggestions used to deal five and
    // then one. The first card is exempt: on a platform with four creators on
    // it, a short card is the only card there will ever be.
    if (remaining < minPerCard && slice > 0) continue;

    final end = (start + suggestionsPerCard).clamp(0, suggestions.length);
    slots.add(FeedSlot.suggestions(suggestions.sublist(start, end)));
    slice++;
  }
  return slots;
}

/// One page of the feed: either a post or a slice of suggested creators.
class FeedSlot {
  const FeedSlot.event(EventDiscovery this.event) : suggestions = null;
  const FeedSlot.suggestions(List<SuggestedPhotographer> this.suggestions)
      : event = null;

  final EventDiscovery? event;
  final List<SuggestedPhotographer>? suggestions;

  bool get isSuggestions => suggestions != null;
}
