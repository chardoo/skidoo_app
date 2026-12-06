import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/cache/comment_counts.dart';
import 'package:jperg_app/core/navigation/feed_chrome.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/widgets/media_backdrop.dart';
import 'package:jperg_app/core/widgets/video_player/jperg_video_player.dart';
import 'package:jperg_app/features/admin/data/models/app_config.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';
import 'package:jperg_app/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/card_photo_preview.dart';
import 'package:jperg_app/features/discovery/presentation/widgets/full_bleed_event_card.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

/// The feed card is filled edge to edge, and **the clip is not what fills it.**
///
/// Two requirements that sound opposed and are not:
///
/// * nothing of the clip is cut, and
/// * no dark bands — the card looks full-bleed.
///
/// `cover` buys the second by breaking the first: covering a 19.5:9 card with
/// the 9:16 a phone records scales the clip up by about a fifth and throws
/// away the sides, so whoever stood at the edge of the shot is gone. It was
/// tried, reported as "some parts are cut" on the Feed and Following tabs —
/// one report, one bug, since both tabs build the same [FullBleedEventCard] —
/// and reverted.
///
/// So the clip is contained and [MediaBackdrop] fills the card with a blurred,
/// scaled copy of the clip's own first frame. **When that copy is missing the
/// bands go dark, and that is the real defect behind "the video has dark
/// edges"** — not the fit. [MediaTransform.videoPoster] returns null for a
/// clip it cannot derive a frame from, and the slot then falls through to a
/// flat placeholder under the veil. The blurhash is the floor under that: the
/// row's own colours, decoded locally, with no poster pipeline involved.
///
/// Pinned at the card, because the card is where the fit travels from — two
/// wrappers to reach the player — and because the blurhash has to be threaded
/// by hand at every slide that wants it.
const _videoUrl = 'https://res.cloudinary.com/demo/video/upload/clip.mp4';

/// A real hash shape — this is only ever compared, never decoded here.
const _blurhash = 'LEHV6nWB2yk8pyo0adR*.7kCMdnj';

EventDiscovery _eventWithVideo() => const EventDiscovery(
      id: 'e1',
      eventName: 'University Graduation',
      photographerName: 'Kwame Studios',
      photographerId: 'p1',
      pictures: [
        EventPicture(
          id: 'pic0',
          url: _videoUrl,
          imageId: 'img0',
          price: 0,
          mediaType: MediaType.video,
          // Portrait, the shape a phone records in — and never the shape of
          // the screen it plays back on.
          width: 1080,
          height: 1920,
          blurhash: _blurhash,
        ),
      ],
    );

class _StubDiscoveryBloc extends Bloc<DiscoveryEvent, DiscoveryState>
    implements DiscoveryBloc {
  _StubDiscoveryBloc() : super(const DiscoveryState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(390 * 3, 844 * 3);
    view.devicePixelRatio = 3;

    // Nothing may slide while this is measured: the auto-advance would carry
    // the carousel off the slide under test.
    AppConfigRepository.current = const AppConfig(feedSlideIntervalSeconds: 0);
    CommentCounts.instance.clear();
    FeedChrome.hide();
  });

  tearDown(() {
    AppConfigRepository.current = const AppConfig();
    CommentCounts.instance.clear();
  });

  Future<void> pumpCard(WidgetTester t) async {
    await t.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: [AppThemeExtension.dark]),
        home: Scaffold(
          body: BlocProvider<DiscoveryBloc>(
            create: (_) => _StubDiscoveryBloc(),
            child: PageView(
              scrollDirection: Axis.vertical,
              children: [
                FullBleedEventCard(
                  event: _eventWithVideo(),
                  cardIndex: 0,
                  activeCardIndex: ValueNotifier<int>(0),
                  onTap: () {},
                  onHide: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await t.pump();
  }

  testWidgets('the feed card asks for the whole clip, not a crop', (t) async {
    await pumpCard(t);

    final carousel =
        t.widget<PostPhotoCarousel>(find.byType(PostPhotoCarousel));
    expect(carousel.videoFit, BoxFit.contain,
        reason: 'cover crops the sides off a vertical clip');
  });

  testWidgets('and the fit survives the trip down to the player', (t) async {
    // Two wrappers in between — the carousel and its slide. A fit dropped by
    // either leaves the player on its own default, which is the right answer
    // here by luck rather than by wiring, and would hide the next regression.
    await pumpCard(t);

    expect(
      t.widget<JpergVideoPlayer>(find.byType(JpergVideoPlayer)).fit,
      BoxFit.contain,
    );
  });

  testWidgets('the bands are made from the clip, not from a flat fill',
      (t) async {
    // What makes a contained clip acceptable on a feed people arrive at
    // expecting full-bleed media. Without this the fit trades a crop for two
    // dark strips, which is the complaint it was supposed to answer.
    await pumpCard(t);

    final backdrop = t.widget<MediaBackdrop>(find.byType(MediaBackdrop));
    expect(backdrop.url, _videoUrl);
  });

  testWidgets('the clip\'s blurhash reaches the backdrop', (t) async {
    // The floor under the bands, and the actual fix for "dark edges".
    //
    // A poster frame cannot always be derived — a clip on another host, or an
    // R2 upload the backfill has not reached — and the slot then falls to a
    // flat placeholder under the veil. The hash is on the row either way, so
    // the only thing that can lose it is this call site forgetting to pass it,
    // which is exactly what had happened.
    await pumpCard(t);

    final backdrop = t.widget<MediaBackdrop>(find.byType(MediaBackdrop));
    expect(backdrop.blurhash, _blurhash,
        reason: 'without it the bands are dark for every unposterable clip');
  });

  testWidgets('a carousel that says nothing still shows the whole clip',
      (t) async {
    // The default, which the feed relies on rather than overrides. Flipping it
    // to `cover` would silently crop every use that does not spell out a fit
    // — the smaller discovery card among them — with no call site to point at.
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [AppThemeExtension.dark]),
      home: Scaffold(
        body: PostPhotoCarousel(
          pics: _eventWithVideo().pictures,
          pageController: PageController(),
          showBlur: false,
          onDoubleTap: () {},
          onTap: () {},
        ),
      ),
    ));
    await t.pump();

    expect(
      t.widget<JpergVideoPlayer>(find.byType(JpergVideoPlayer)).fit,
      BoxFit.contain,
    );
  });

  testWidgets('a thumbnail may still crop', (t) async {
    // The carousel keeps [videoFit] a parameter for this: a grid tile is a
    // crop by definition, and the default must not be mistaken for a rule
    // against ever cropping anywhere.
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [AppThemeExtension.dark]),
      home: Scaffold(
        body: PostPhotoCarousel(
          pics: _eventWithVideo().pictures,
          pageController: PageController(),
          showBlur: false,
          onDoubleTap: () {},
          onTap: () {},
          videoFit: BoxFit.cover,
        ),
      ),
    ));
    await t.pump();

    expect(
      t.widget<JpergVideoPlayer>(find.byType(JpergVideoPlayer)).fit,
      BoxFit.cover,
    );
  });
}
