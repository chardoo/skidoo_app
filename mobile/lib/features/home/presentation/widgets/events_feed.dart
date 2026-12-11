import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/session/view_reporter.dart';
import 'package:jperg_app/core/utils/snackbar_utils.dart';
import 'package:jperg_app/features/ads/presentation/feed_promos.dart';
import 'package:jperg_app/features/ads/presentation/widgets/feed_item_card.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/full_bleed_event_card.dart';
import 'package:jperg_app/features/discovery/presentation/utils/feed_prefetch.dart'
    as prefetch;
import 'package:jperg_app/features/music/presentation/feed_music_warmup.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/swipe_up_hint.dart';
import 'package:jperg_app/services/auth_service.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

// ── Virtual feed item types ───────────────────────────────────────────────────

sealed class _FeedItem {
  const _FeedItem();
}

final class _EventItem extends _FeedItem {
  const _EventItem(this.event, this.eventIndex);
  final EventDiscovery event;
  final int eventIndex;
}

// Each ad slot carries its own index so the builder can map it to _ads[index].
final class _AdItem extends _FeedItem {
  const _AdItem(this.adIndex);
  final int adIndex;
}

final class _RequestItem extends _FeedItem {
  const _RequestItem(this.requestIndex);
  final int requestIndex;
}

final class _LoadingItem extends _FeedItem {
  const _LoadingItem();
}

// ── Build the virtual list ────────────────────────────────────────────────────

List<_FeedItem> _buildVirtualList(
  List<EventDiscovery> events,
  bool isLoadingMore,
  FeedPromos promos,
) {
  final adsInterval = promos.adsInterval;
  final requestsInterval = promos.requestsInterval;

  final items = <_FeedItem>[];
  var requestSlot = 0;
  var adSlot = 0;

  for (var i = 0; i < events.length; i++) {
    items.add(_EventItem(events[i], i));
    final count = i + 1;
    // Requests take priority when both intervals coincide.
    if (count % requestsInterval == 0) {
      if (promos.requestsEnabled) items.add(_RequestItem(requestSlot++));
    } else if (count % adsInterval == 0) {
      if (promos.adsEnabled) items.add(_AdItem(adSlot++));
    }
  }

  // When the feed is shorter than both intervals, append one slot of each
  // so they always appear. The builder collapses them when data is absent.
  if (events.isNotEmpty) {
    if (adSlot == 0 && promos.adsEnabled) items.add(const _AdItem(0));
    if (requestSlot == 0 && promos.requestsEnabled) {
      items.add(const _RequestItem(0));
    }
  }

  if (isLoadingMore) items.add(const _LoadingItem());
  return items;
}

// ── Vertically-paged events feed (authenticated) ──────────────────────────────
//
// TikTok-style: each item (event, ad, or request) is one full-viewport page.
// Vertical swipe moves between pages; horizontal swipe within an event moves
// between that event's own photos/videos (FullBleedEventCard's nested
// PostPhotoCarousel — unchanged from before).

class EventsFeed extends StatefulWidget {
  const EventsFeed({
    super.key,
    required this.discoveryState,
    required this.onCardTap,
    required this.onCommentTap,
    required this.onLoadMore,
    this.topPadding = 0,
  });

  final DiscoveryState discoveryState;
  final ValueChanged<EventDiscovery> onCardTap;
  final ValueChanged<EventDiscovery> onCommentTap;
  final VoidCallback onLoadMore;
  final double topPadding;

  @override
  State<EventsFeed> createState() => EventsFeedState();
}

class EventsFeedState extends State<EventsFeed> {
  final _activeCardIndex = ValueNotifier<int>(0);
  final _pageCtrl = PageController();
  final _feedFocusNode = FocusNode();

  /// Reports the card being watched, and for how long — the signal the ranking
  /// uses to stop offering the same album twice. See [ViewWatch].
  final _watch = ViewWatch();

  /// So the feed can tell your own request apart from everyone else's — you
  /// cannot answer your own.
  String _myUserId = '';

  /// The campaigns and requests dealt in between the events, and everything
  /// about how often they come round. Shared with the Following feed — see
  /// [FeedPromos].
  late final _promos = FeedPromos(
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  /// Back to the first card, and ask the server what is new.
  ///
  /// What tapping Home does when Home is already the tab you are on. Both
  /// halves matter and neither substitutes for the other: returning to the top
  /// of a feed loaded an hour ago shows an hour-old first card, and refetching
  /// without moving leaves somebody forty cards down looking at nothing that
  /// changed.
  ///
  /// The jump is instant rather than animated. Scrolling back through forty
  /// cards is a long, meaningless journey, and every card it passes would
  /// start playing on the way; [PageController.jumpToPage] shows the
  /// destination and nothing in between.
  ///
  /// The refetch keeps the current cards up while it runs —
  /// [DiscoveryLoadRequested] paints from cache first — so this reads as the
  /// feed going back to the top, not as the feed emptying and refilling.
  void resetAndRefresh() {
    if (_pageCtrl.hasClients && _pageCtrl.page != null && _pageCtrl.page! > 0) {
      _pageCtrl.jumpToPage(0);
    }
    _activeCardIndex.value = 0;
    // They have left the card they were on, whatever the refetch brings back.
    _syncWatch();
    // Tapping Home while already on Home means "show me what is there
    // now" — the same request a pull to refresh makes.
    context
        .read<DiscoveryBloc>()
        .add(const DiscoveryLoadRequested(userInitiated: true));
  }

  /// Tell the watch what is being looked at now.
  ///
  /// Called from everywhere the answer can change rather than only from the
  /// page callback, which never fires for the card the feed opens on — and
  /// that first card is the one this is most about.
  void _syncWatch() {
    final events = widget.discoveryState.events;
    final index = _activeCardIndex.value;
    _watch
        .showing(index >= 0 && index < events.length ? events[index].id : null);
  }

  @override
  void initState() {
    super.initState();
    _resolveSwipeHint();
    _loadMyUserId();
    _fetchInitial();
    // After the first frame: cached events can already be in state here, and
    // that is a card on screen being watched.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWatch();
    });
    // NOTE: deliberately NOT auto-focusing the feed on web. Grabbing focus on
    // load captured the browser's keyboard/input focus, which then blocked the
    // sidebar search field (it lives above the Navigator in its own overlay)
    // from ever receiving keystrokes — typing there did nothing. The feed's
    // j/k/space shortcuts still work once the user clicks/scrolls the feed.
  }

  @override
  void didUpdateWidget(EventsFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newEvents = widget.discoveryState.events;
    final oldEvents = oldWidget.discoveryState.events;

    // Before the early returns below: a refresh can replace the list without
    // changing its length, and the card under the reader is then a different
    // event. That is a new view, and the end of the previous one.
    _syncWatch();

    if (newEvents.length == oldEvents.length) return;
    // initState already called _fetchInitial for the very first population.
    if (oldEvents.isEmpty) return;

    final firstChanged =
        newEvents.isNotEmpty && newEvents.first.id != oldEvents.first.id;

    if (firstChanged) {
      // Full refresh: discard stale ad/request state and fetch fresh.
      setState(_promos.reset);
      _fetchInitial();
    } else if (newEvents.length > oldEvents.length) {
      // Load-more: events were appended, fetch next ad + request page.
      _fetchMore();
    }
  }

  // ── Data fetching ─────────────────────────────────────────────────────────

  Future<void> _fetchInitial() => _promos.loadInitial(
        contextEventId: widget.discoveryState.events.isNotEmpty
            ? widget.discoveryState.events.first.id
            : null,
      );

  Future<void> _fetchMore() => _promos.loadMore(
        contextEventId: widget.discoveryState.events.isNotEmpty
            ? widget.discoveryState.events.last.id
            : null,
      );

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void dispose() {
    // Leaving the feed ends the look that was in progress; without this the
    // last card of every session goes unreported.
    _watch.hidden();
    _activeCardIndex.dispose();
    _pageCtrl.dispose();
    _feedFocusNode.dispose();
    _promos.dispose();
    super.dispose();
  }

  // ── Page tracking ──────────────────────────────────────────────────────────

  /// Swipe-up hint over the first card — same affordance as the guest feed,
  /// and the same device-level flag, so someone who learned the gesture as a
  /// guest is not taught it again after signing up.
  bool _showSwipeHint = false;

  Future<void> _resolveSwipeHint() async {
    if (await sl<AuthService>().getHasSeenSwipeHint()) return;
    if (mounted) setState(() => _showSwipeHint = true);
  }

  void _dismissSwipeHint() {
    if (!_showSwipeHint) return;
    setState(() => _showSwipeHint = false);
    sl<AuthService>().setHasSeenSwipeHint();
  }

  void _onPageChanged(List<_FeedItem> virtualItems, int pageIndex) {
    _dismissSwipeHint();
    final item =
        pageIndex < virtualItems.length ? virtualItems[pageIndex] : null;
    _activeCardIndex.value = item is _EventItem ? item.eventIndex : -1;
    // An ad or a request slot is not an event being watched, and the index
    // above says so — the watch closes the previous card out either way.
    _syncWatch();

    if (item is _AdItem) _promos.fireImpression(item.adIndex);

    // Kept as a backstop. The drag-time check below usually gets there first,
    // but a page reached without a drag — a keyboard shortcut, a jump — never
    // produces a scroll update worth acting on.
    _maybeLoadMore(virtualItems, pageIndex.toDouble());

    // The next event's opening frame, decoded while this one is being read.
    // Scanned forward rather than taken at pageIndex + 1, because the slot
    // below may be an ad or a request — those load themselves, and the event
    // after them is the thing a swipe is actually heading for.
    final below = _eventsAfter(virtualItems, pageIndex);
    warmEventFirstFrames(below);

    // And their soundtracks, onto the disk. The events *below* only: the card
    // in front is already claiming the player, and a download racing its own
    // stream is two transfers competing for one connection.
    //
    // Safe to call on every page a thumb flies past — each call supersedes the
    // last rather than adding to it, so a flick costs the one fetch in flight
    // and not one per card. See [warmFeedSoundtracks].
    warmFeedSoundtracks(below);
  }

  /// The next [kFeedWarmAhead] events below [pageIndex], ads and requests
  /// skipped.
  List<EventDiscovery> _eventsAfter(List<_FeedItem> virtualItems, int pageIndex) {
    final out = <EventDiscovery>[];
    for (var i = pageIndex + 1;
        i < virtualItems.length && out.length < prefetch.kFeedWarmAhead;
        i++) {
      final item = virtualItems[i];
      if (item is _EventItem) out.add(item.event);
    }
    return out;
  }

  void warmEventFirstFrames(List<EventDiscovery> events) {
    if (events.isEmpty) return;
    prefetch.warmEventFirstFrames(context, events);
  }

  /// Ask for another page while the drag is still moving.
  ///
  /// `onPageChanged` fires when a swipe has *settled*, so the request used to
  /// go out a full card after the reader's intent was obvious. A drag that is
  /// part-way to the next card already says the one after it is wanted, and on
  /// a slow connection that head start is the difference between a seamless
  /// feed and a spinner.
  void _maybeLoadMore(List<_FeedItem> virtualItems, double leadingEdge) {
    // The trailing spinner is not somewhere the reader can go, and counting it
    // would have the feed asking for more because of a widget that exists only
    // because it already did.
    final scrollable =
        virtualItems.where((item) => item is! _LoadingItem).length;

    if (prefetch.shouldLoadMore(
      leadingEdge: leadingEdge,
      itemCount: scrollable,
      hasMore: widget.discoveryState.hasMore,
      isLoading: widget.discoveryState.isLoadingMore,
    )) {
      widget.onLoadMore();
    }
  }

  // ── Event card hide ───────────────────────────────────────────────────────

  void _onHide(String eventId) {
    final bloc = context.read<DiscoveryBloc>();
    bloc.add(DiscoveryEventHideRequested(eventId));

    AppSnackBar.withAction(
      context,
      'Post hidden',
      actionLabel: 'Undo',
      onAction: () => bloc.add(const DiscoveryEventHideUndone()),
    ).then((reason) {
      if (reason != SnackBarClosedReason.action && !bloc.isClosed) {
        bloc.add(DiscoveryEventHideCommitted(eventId));
      }
    });
  }

  // ── Requests ──────────────────────────────────────────────────────────────

  Future<void> _loadMyUserId() async {
    final id = await sl<AuthService>().getUserId();
    if (mounted) setState(() => _myUserId = id);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = widget.discoveryState;
    // Drop ad/request slots with no confirmed content — _buildVirtualList
    // reserves a slot as soon as an interval is reached (or the batch is
    // shorter than the interval), before the async ad/request fetch for
    // that slot has resolved or is known to be empty. Rendering those as a
    // PageView page produces a swipeable blank screen; skipping them here
    // means the feed only ever shows a page once there's something on it.
    final virtualItems = _buildVirtualList(
      state.events,
      state.isLoadingMore,
      _promos,
    ).where((item) {
      if (item is _AdItem) return _promos.adForSlot(item.adIndex) != null;
      if (item is _RequestItem) {
        return _promos.requestForSlot(item.requestIndex) != null;
      }
      return true;
    }).toList();

    return Focus(
      focusNode: _feedFocusNode,
      child: Padding(
        padding: EdgeInsets.only(top: widget.topPadding),
        child: Stack(
          children: [
            NotificationListener<ScrollUpdateNotification>(
              onNotification: (_) {
                // `page` is null until the controller is attached and laid out.
                final edge = _pageCtrl.hasClients ? _pageCtrl.page : null;
                if (edge != null) _maybeLoadMore(virtualItems, edge);
                // Never swallowed: the swipe hint and the nav bar listen for
                // these too.
                return false;
              },
              child: PageView.builder(
              controller: _pageCtrl,
              scrollDirection: Axis.vertical,
              itemCount: virtualItems.length,
              onPageChanged: (i) => _onPageChanged(virtualItems, i),
              itemBuilder: (context, index) {
                final item = virtualItems[index];

                // ── Loading spinner ───────────────────────────────────────────
                if (item is _LoadingItem) {
                  return const Center(child: CircularProgressIndicator());
                }

                // ── Injected ad ───────────────────────────────────────────────
                if (item is _AdItem) {
                  final adIdx = item.adIndex;
                  final ad = _promos.adForSlot(adIdx);
                  if (ad == null) return const SizedBox.shrink();

                  // Not scaled into a card any more: a campaign is a page of
                  // this feed like any other, and it fills one.
                  return FeedItemCard(
                    key: ValueKey('ad_$adIdx'),
                    data: FeedItemData.fromAd(
                      ad,
                      onCtaTap: () => _promos.trackClick(ad, adIdx),
                    ),
                    onHide: () => _promos.hideAd(adIdx),
                  );
                }

                // ── Injected request ──────────────────────────────────────────
                if (item is _RequestItem) {
                  final req = _promos.requestForSlot(item.requestIndex);
                  if (req == null) return const SizedBox.shrink();
                  return FeedItemCard(
                    // The slot is in the key as well as the request: a boosted
                    // one holds more than one slot, and two pages of the same
                    // pager cannot share a key.
                    key: ValueKey('req_${item.requestIndex}_${req.id}'),
                    data: FeedItemData.fromRequest(
                      req,
                      onAnswerTap: req.requesterId == _myUserId
                          ? null
                          : () => _promos.answer(context, req),
                    ),
                    onHide: () => _promos.hideRequest(req.id),
                  );
                }

                // ── Event card ────────────────────────────────────────────────
                final eventItem = item as _EventItem;
                final event = eventItem.event;

                return FullBleedEventCard(
                  key: ValueKey('event_${event.id}'),
                  event: event,
                  cardIndex: eventItem.eventIndex,
                  activeCardIndex: _activeCardIndex,
                  onTap: () => widget.onCardTap(event),
                  onHide: () => _onHide(event.id),
                );
              },
              ),
            ),
            // Swipe-up hint — first card, first time on this device. Below the
            // feed's own overlays and pointer-transparent, so it never
            // intercepts the gesture it is asking for.
            if (_showSwipeHint)
              Positioned(
                left: 0,
                right: 0,
                bottom: 24.h,
                child: const Center(child: SwipeUpHint(label: '')),
              ),
          ],
        ),
      ),
    );
  }
}
