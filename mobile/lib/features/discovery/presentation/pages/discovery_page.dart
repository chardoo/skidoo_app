import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jperg_app/l10n/app_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/common/widgets/app_widgets.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/utils/snackbar_utils.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/theme/dark_media_surface.dart';
import 'package:jperg_app/features/auth/presentation/widgets/login_bottom_sheet.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/full_bleed_event_card.dart';
import 'package:jperg_app/features/discovery/presentation/utils/feed_prefetch.dart';
import 'package:jperg_app/features/music/presentation/feed_music_controller.dart';
import 'package:jperg_app/features/music/presentation/feed_music_warmup.dart';
import 'package:jperg_app/features/home/presentation/pages/home_page.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/utils/video_pause_notifier.dart';
import 'package:jperg_app/features/gallery/presentation/found/found_access.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_join_prompt.dart';
import 'package:jperg_app/features/home/presentation/pages/search_results_page.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/swipe_up_hint.dart';
import 'package:jperg_app/services/auth_service.dart';
import 'package:jperg_app/features/home/presentation/pages/home_navigation_page.dart';
import 'package:jperg_app/core/theme/app_icons.dart';

class DiscoveryPage extends StatelessWidget {
  static const routeName = '/discovery';
  const DiscoveryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<DiscoveryBloc>()..add(const DiscoveryLoadRequested()),
      child: const _DiscoveryView(),
    );
  }
}

// ── Stateful view ─────────────────────────────────────────────────────────────

class _DiscoveryView extends StatefulWidget {
  const _DiscoveryView();

  @override
  State<_DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends State<_DiscoveryView> {
  final _pageCtrl = PageController();
  final _activeCardIndex = ValueNotifier<int>(0);
  final _feedFocusNode = FocusNode();

  /// 0 = Found, 1 = Explore. Guests land on Explore — Found has nothing to
  /// show until they have an account and a face on file, so opening there
  /// would greet a first-time visitor with a gate instead of the feed.
  int _selectedTab = 1;

  static const _tabs = ['Found', 'Explore'];

  void _selectTab(int index) {
    if (index == _selectedTab) return;
    // The Explore feed autoplays video; leaving it running behind the Found
    // tab would play audio over a screen that shows no video at all.
    VideoPauseNotifier.pauseAll();
    setState(() => _selectedTab = index);
  }

  /// Leaves the guest shell once an account exists.
  ///
  /// This page is guest-only: its Found tab always renders the *signed-out*
  /// gate, sign-in link and all. Simply rebuilding after sign-up would leave a
  /// now-authenticated user staring at "Already have an account? Sign in",
  /// because nothing else moves them off the page.
  ///
  /// Handing them to /home also puts them on the real Found tab, which asks
  /// for a face (and only a face) if they still have none.
  void _onGateResolved() {
    if (!mounted) return;
    HomeNavigationPage.pillTabRequest.value = 0;
    Navigator.of(context)
        .pushNamedAndRemoveUntil(HomePage.routeName, (route) => false);
  }

  /// Whether to show the swipe-up hint over the first card. Starts false so a
  /// returning visitor never sees it flash before the stored flag resolves.
  bool _showSwipeHint = false;

  Future<void> _resolveSwipeHint() async {
    if (await sl<AuthService>().getHasSeenSwipeHint()) return;
    if (mounted) setState(() => _showSwipeHint = true);
  }

  /// Retires the hint the moment the gesture is performed — and remembers it,
  /// so it teaches once rather than nagging on every cold start.
  void _dismissSwipeHint() {
    if (!_showSwipeHint) return;
    setState(() => _showSwipeHint = false);
    sl<AuthService>().setHasSeenSwipeHint();
  }

  @override
  void initState() {
    super.initState();
    _resolveSwipeHint();
    // NOTE: deliberately NOT auto-focusing the feed on web — grabbing focus on
    // load captured the browser's input focus and blocked the sidebar search
    // field (above the Navigator) from receiving keystrokes. The j/k/space
    // shortcuts still work once the user clicks/scrolls the feed.
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _activeCardIndex.dispose();
    _feedFocusNode.dispose();
    super.dispose();
  }

  void _onPageChanged(List<EventDiscovery> events, int index) {
    _activeCardIndex.value = index;
    // They've found the gesture — the hint has done its job.
    _dismissSwipeHint();
    // Backstop for the drag-time check — a card reached without a drag never
    // produces a scroll update.
    _maybeLoadMore(events.length, index.toDouble());
    // The next card's opening frame, decoded while this one is being read.
    warmNextCards(context, events, index);
    // And its soundtrack, onto the disk. Told here, where the next card is
    // known; fetched only once *this* card is actually playing, so a flick
    // still costs one download rather than one per card — see
    // [FeedMusicController.prefetchNext].
    if (sl.isRegistered<FeedMusicController>() && index + 1 < events.length) {
      sl<FeedMusicController>().prefetchNext(events[index + 1].music);
    }
    // The cards below, warmed without waiting for this one to start sounding.
    // The two overlap by design and cannot conflict: both are idempotent
    // warm-ups over one cache, so whichever gets there first is the only one
    // that fetches. This is the half that still works when the card in front
    // has no music of its own to sound first.
    warmFeedSoundtracks(events.skip(index + 1));
  }

  /// Ask for another page while the drag is still moving.
  ///
  /// `onPageChanged` fires once a swipe has settled, a whole card after the
  /// reader's intent was plain — and on a slow connection that card is the
  /// difference between the next one being there and a spinner.
  void _maybeLoadMore(int itemCount, double leadingEdge) {
    final bloc = context.read<DiscoveryBloc>();
    if (shouldLoadMore(
      leadingEdge: leadingEdge,
      itemCount: itemCount,
      hasMore: bloc.state.hasMore,
      isLoading: bloc.state.isLoadingMore,
    )) {
      bloc.add(const DiscoveryLoadMoreRequested());
    }
  }

  void _onCardTap(BuildContext context, EventDiscovery event) {
    showLoginSheet(
      context,
      onLoginSuccess: () => Navigator.of(context)
          .pushNamedAndRemoveUntil(HomePage.routeName, (route) => false),
    );
  }

  void _onHide(String eventId) {
    // Capture the bloc before any async gap so the closure stays valid
    // even if the widget is later unmounted.
    final bloc = context.read<DiscoveryBloc>();
    bloc.add(DiscoveryEventHideRequested(eventId));

    AppSnackBar.withAction(
      context,
      AppLocalizations.of(context)!.discoveryContentHidden,
      actionLabel: AppLocalizations.of(context)!.discoveryUndo,
      onAction: () => bloc.add(const DiscoveryEventHideUndone()),
    ).then((reason) {
      // Snackbar dismissed without Undo → commit (remove from list + persist).
      if (reason != SnackBarClosedReason.action && !bloc.isClosed) {
        bloc.add(DiscoveryEventHideCommitted(eventId));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;

    // Explore is a full-bleed media feed and is dark whatever the app's theme
    // is, exactly as the signed-in Feed tab is — see [DarkMediaSurface]. The
    // background is switched here as well as inside the wrapper so no light
    // band shows through the safe-area insets while the feed paints.
    final onFeed = _selectedTab == 1;

    final page = Scaffold(
      backgroundColor:
          onFeed ? AppThemeExtension.dark.homeBackground : ext.homeBackground,
      body: Focus(
        focusNode: _feedFocusNode,
        onKeyEvent: null,
        child: Stack(
          children: [
            // ── Found — the face gate. Guests have no account and therefore
            // no face on file, so this is always the signed-out variant; the
            // signed-in "no face yet" case lives on the authenticated feed.
            if (_selectedTab == 0)
              Positioned.fill(
                child: ColoredBox(
                  color: ext.homeBackground,
                  child: SafeArea(
                    child: Padding(
                      // Clears the floating tab bar above it.
                      padding: EdgeInsets.only(top: 56.h),
                      // A guest has no account, so there is nothing to list
                      // and nothing to search — easy search reads who you are
                      // from the token. An account is the only thing worth
                      // offering, and asking for a selfie first (as the old
                      // face panel did) put the second step before the first.
                      child: FoundJoinPrompt(
                        onJoin: () => promptSignUp(
                          context,
                          onAuthenticated: _onGateResolved,
                        ),
                        onSignIn: () => openSignIn(
                          context,
                          onAuthenticated: _onGateResolved,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // ── Explore — fills the entire screen; the app bar floats on top,
            // matching the logged-in Home feed (no solid bar pushing it down).
            //
            // Wrapped in [DarkMediaSurface] for the same reason the signed-in
            // feed is: the card's letterbox and backdrop are themed, so under a
            // light theme the surround came out cream while the overlays drawn
            // on top of it — white captions, white counts, white hashtags — kept
            // assuming a dark ground and became unreadable. Signing in is not
            // what makes a photo feed dark; being a photo feed is.
            if (_selectedTab == 1)
              Positioned.fill(
                child: DarkMediaSurface(
                  child: BlocBuilder<DiscoveryBloc, DiscoveryState>(
                    // Exclude savedEventIds/savedItemRecordIds/hiddenEventIds —
                    // they're handled by inner BlocBuilders inside each card,
                    // so they must not trigger a full ListView rebuild mid-scroll.
                    buildWhen: (prev, next) =>
                        prev.events != next.events ||
                        prev.isLoading != next.isLoading ||
                        prev.isLoadingMore != next.isLoadingMore ||
                        prev.errorMessage != next.errorMessage ||
                        prev.hasMore != next.hasMore ||
                        prev.currentUserId != next.currentUserId,
                    builder: (context, state) {
                      if (state.isLoading) return const AppLoadingIndicator();

                      if (state.errorMessage != null && state.events.isEmpty) {
                        return AppErrorView(
                          message: state.errorMessage!,
                          icon: Icons.cloud_off_outlined,
                          onRetry: () => context
                              .read<DiscoveryBloc>()
                              .add(const DiscoveryLoadRequested(
                                  userInitiated: true)),
                        );
                      }

                      if (state.events.isEmpty) {
                        return const AppEmptyState(
                          icon: AppIcons.camera,
                          message: 'No events yet',
                          hint: 'New work from creators lands here.',
                        );
                      }

                      // Same full-bleed TikTok-style vertical PageView the
                      // logged-in Home feed uses — FullBleedEventCard runs in
                      // guest mode here (isAuthenticated: false), so every
                      // reaction prompts login via onTap instead of acting.
                      return NotificationListener<ScrollUpdateNotification>(
                        onNotification: (_) {
                          // `page` is null until the controller is attached
                          // and laid out.
                          final edge =
                              _pageCtrl.hasClients ? _pageCtrl.page : null;
                          if (edge != null) {
                            _maybeLoadMore(state.events.length, edge);
                          }
                          return false;
                        },
                        child: PageView.builder(
                        controller: _pageCtrl,
                        scrollDirection: Axis.vertical,
                        itemCount: state.events.length,
                        onPageChanged: (i) => _onPageChanged(state.events, i),
                        itemBuilder: (context, index) {
                          final ev = state.events[index];
                          return FullBleedEventCard(
                            key: ValueKey('discovery_${ev.id}'),
                            event: ev,
                            cardIndex: index,
                            activeCardIndex: _activeCardIndex,
                            onTap: () => _onCardTap(context, ev),
                            onHide: () => _onHide(ev.id),
                            isAuthenticated: false,
                          );
                        },
                        ),
                      );
                    },
                  ),
                ),
              ),

            // ── Swipe-up hint — first card only, first session only. Sits
            // above the feed but below the tab bar, and ignores pointers so
            // it never eats the swipe it asks for.
            if (_selectedTab == 1 && _showSwipeHint)
              Positioned(
                left: 0,
                right: 0,
                // Clear of the card's title/photographer cluster, which the
                // design puts just below it.
                bottom: 24.h,
                child: const Center(child: SwipeUpHint(label: '')),
              ),

            // ── Tab bar — floats on top ─────────────────────────────────
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: _GuestTabBar(
                  ext: ext,
                  tabs: _tabs,
                  selected: _selectedTab,
                  onTabChanged: _selectTab,
                  // Found sits on the page background rather than over the
                  // feed's media, so its labels need the theme's colours —
                  // white would vanish in light mode.
                  onSolid: _selectedTab == 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return page;
  }
}

// ── Guest tab bar ────────────────────────────────────────────────────────────

/// The guest feed's top bar: centred Found / Explore tabs with a search icon,
/// per the guest designs.
///
/// This replaces the old logo + "Sign up / Log in" bar. Those CTAs moved into
/// the Found tab, which asks for an account in context ("Add my face", plus an
/// "Already have an account? Sign in" line) rather than as permanent chrome
/// over the feed.
///
/// It mirrors the signed-in [FeedTopBar] deliberately — same 15sp labels, same
/// 16dp underline, same 18dp gap — so switching from guest to member doesn't
/// visibly move the header.
class _GuestTabBar extends StatelessWidget {
  const _GuestTabBar({
    required this.ext,
    required this.tabs,
    required this.selected,
    required this.onTabChanged,
    required this.onSolid,
  });

  final AppThemeExtension ext;
  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onTabChanged;

  /// True when the bar sits on the page background (the Found tab) rather than
  /// over the feed's full-bleed media.
  final bool onSolid;

  static const _shadows = [Shadow(blurRadius: 10, color: Colors.black87)];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: AppSpacing.lg.w, vertical: 10.h),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < tabs.length; i++) ...[
                if (i > 0) SizedBox(width: 18.w),
                _GuestTab(
                  label: tabs[i],
                  active: selected == i,
                  ext: ext,
                  onSolid: onSolid,
                  onTap: () => onTabChanged(i),
                ),
              ],
            ],
          ),
          Positioned(
            right: 0,
            child: Semantics(
              button: true,
              label: 'Search',
              child: GestureDetector(
                onTap: () => Navigator.of(context)
                    .pushNamed(SearchResultsPage.routeName),
                child: AppSvgIcon(
                  AppIcons.search,
                  color: onSolid ? ext.greetingColor : Colors.white,
                  size: 24.sp,
                  shadows: onSolid ? null : _shadows,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestTab extends StatelessWidget {
  const _GuestTab({
    required this.label,
    required this.active,
    required this.ext,
    required this.onSolid,
    required this.onTap,
  });

  final String label;
  final bool active;
  final AppThemeExtension ext;
  final bool onSolid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = onSolid
        ? (active ? ext.greetingColor : ext.searchHintColor)
        : (active ? Colors.white : Colors.white60);

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: 15.sp,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                shadows: onSolid ? null : _GuestTabBar._shadows,
              ),
            ),
            SizedBox(height: AppSpacing.xs.h),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: active ? 16.w : 0,
              height: 2,
              decoration: BoxDecoration(
                color: onSolid ? ext.greetingColor : Colors.white,
                borderRadius: BorderRadius.circular(1.r),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
