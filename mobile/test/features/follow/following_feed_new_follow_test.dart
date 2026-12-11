import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/follow/data/follow_repository.dart';
import 'package:jperg_app/features/follow/presentation/widgets/following_feed.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

EventDiscovery event(String id, {String creator = 'c1'}) => EventDiscovery(
      id: id,
      eventName: 'Event $id',
      photographerName: 'Creator $creator',
      photographerId: creator,
      pictures: const [],
    );

class _StubDiscoveryBloc extends Bloc<DiscoveryEvent, DiscoveryState>
    implements DiscoveryBloc {
  _StubDiscoveryBloc() : super(const DiscoveryState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Counts the fetches so a test can say "and it went and asked again".
class _Loader {
  _Loader(this._pages);

  final List<List<EventDiscovery>> _pages;
  int calls = 0;

  Future<({List<EventDiscovery> events, bool hasMore})> call(
      int page, int limit) async {
    final answer = _pages[calls.clamp(0, _pages.length - 1)];
    calls++;
    return (events: page == 1 ? answer : <EventDiscovery>[], hasMore: false);
  }
}

Widget host(_Loader loader) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        theme: ThemeData.dark()
            .copyWith(extensions: const [AppThemeExtension.dark]),
        home: Scaffold(
          body: BlocProvider<DiscoveryBloc>(
            create: (_) => _StubDiscoveryBloc(),
            child: FollowingFeed(
              loadFeed: loader.call,
              loadSuggestions: (limit) async =>
                  const <SuggestedPhotographer>[],
            ),
          ),
        ),
      ),
    );

/// Following somebody fills this tab, now, without restarting the app.
///
/// The feed listened to [FollowRepository.followedRevision] and asked it one
/// question: did the last follow just go? It cleared itself for that and
/// ignored every other change — so the journey the tab is built around, open
/// it empty and tap Follow on a suggested creator, did nothing at all. The
/// posts were a round trip away and nothing went to fetch them, so the only
/// way to see them was to close the app and come back.
void main() {
  setUp(FollowRepository.debugClearFollowed);
  tearDown(FollowRepository.debugClearFollowed);

  testWidgets('following the first creator fetches their posts', (t) async {
    // **The report.** Nobody followed, the tab is empty, and then a follow.
    final loader = _Loader([<EventDiscovery>[], [event('e1')]]);
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();

    expect(loader.calls, 1, reason: 'the first load, with nobody followed');

    FollowRepository.debugSetFollowed({'c1'});
    await t.pumpAndSettle();

    expect(loader.calls, 2, reason: 'the follow has to send it back for posts');
  });

  testWidgets('following a second creator fetches again', (t) async {
    // Already following somebody, so the feed has posts and no empty state —
    // and a new creator's work still has to turn up without a restart.
    FollowRepository.debugSetFollowed({'c1'});
    final loader = _Loader([
      [event('e1')],
      [event('e1'), event('e2', creator: 'c2')],
    ]);
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    expect(loader.calls, 1);

    FollowRepository.debugSetFollowed({'c1', 'c2'});
    await t.pumpAndSettle();

    expect(loader.calls, 2);
  });

  testWidgets('unfollowing one of several asks for nothing', (t) async {
    // The rest of the feed is still right, and whoever left takes their posts
    // with them. Refetching would throw away a scroll position to be handed
    // back a list that is mostly the same.
    FollowRepository.debugSetFollowed({'c1', 'c2'});
    final loader = _Loader([
      [event('e1'), event('e2', creator: 'c2')],
    ]);
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    expect(loader.calls, 1);

    FollowRepository.debugSetFollowed({'c1'});
    await t.pumpAndSettle();

    expect(loader.calls, 1, reason: 'no request — the answer is already here');
  });

  testWidgets('unfollowing the last creator asks for nothing either',
      (t) async {
    // Unchanged behaviour, pinned because the branch moved: the empty state
    // is the answer, and the posts of nobody are not worth a round trip.
    FollowRepository.debugSetFollowed({'c1'});
    final loader = _Loader([
      [event('e1')],
    ]);
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    expect(loader.calls, 1);

    FollowRepository.debugSetFollowed(<String>{});
    await t.pumpAndSettle();

    expect(loader.calls, 1);
  });

  testWidgets('a revision bump that changes nobody is not a refetch',
      (t) async {
    // `followedRevision` is bumped from several places — a profile load, a
    // list page, an optimistic follow and its revert. A notification that
    // leaves the same people followed must not cost a request.
    FollowRepository.debugSetFollowed({'c1'});
    final loader = _Loader([
      [event('e1')],
    ]);
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    expect(loader.calls, 1);

    FollowRepository.debugSetFollowed({'c1'});
    await t.pumpAndSettle();

    expect(loader.calls, 1);
  });
}
