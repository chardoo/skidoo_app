import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/widgets/image_aspect.dart';

/// Boxing a clip to its real shape, which a photograph's route cannot do.
///
/// [ResolvedAspect] measures by resolving the media through an image provider.
/// That is what makes a wrong stored shape self-correcting for a photograph —
/// and it is useless for a video: an `.mp4` is not a decodable image, so the
/// resolve fails and the fallback is simply kept.
///
/// The bug that came out of it: a vertical clip the server had no dimensions
/// for was handed the 4:3 fallback, boxed landscape, and then drawn with a
/// filling fit to reach the box's edges — which threw away the top and bottom
/// of the frame, on every play, with nothing on screen to suggest it.
const _video = 'https://cdn.example.com/events/clip.mp4';
const _photo = 'https://cdn.example.com/events/still.jpg';

/// 1080x1920, the shape a phone records.
const _portrait = 1080 / 1920;
const _landscape = 16 / 9;
const _fallback = 4 / 3;

/// Pumps a [ResolvedMediaAspect] and exposes both what it handed the builder
/// and the callback the builder was given to answer with.
class _Harness {
  /// What the builder was last handed.
  double? aspect;
  ValueChanged<double>? report;
}

Future<_Harness> _pumpMedia(
  WidgetTester t, {
  required String url,
  required bool isVideo,
  required double? knownAspect,
}) async {
  final h = _Harness();
  await t.pumpWidget(MaterialApp(
    home: ResolvedMediaAspect(
      url: url,
      isVideo: isVideo,
      knownAspect: knownAspect,
      fallback: _fallback,
      builder: (_, aspect, report) {
        h.aspect = aspect;
        h.report = report;
        return const SizedBox();
      },
    ),
  ));
  await t.pump();
  return h;
}

void main() {
  setUp(ImageAspectCache.clear);
  tearDown(ImageAspectCache.clear);

  testWidgets('an unmeasured clip starts on the fallback, as it must',
      (t) async {
    // Nothing knows the shape yet. The fallback is the only answer available —
    // the point is what happens next, not this.
    final h = await _pumpMedia(
        t, url: _video, isVideo: true, knownAspect: null);
    expect(h.aspect, closeTo(_fallback, 0.001));
  });

  testWidgets('the player\'s shape replaces the fallback', (t) async {
    // The fix. Before this the 4:3 box was final and the clip was cropped into
    // it; now the box becomes the clip's own shape and nothing is lost.
    final h = await _pumpMedia(
        t, url: _video, isVideo: true, knownAspect: null);
    h.report!(_portrait);
    await t.pump();
    expect(h.aspect, closeTo(_portrait, 0.001));
  });

  testWidgets('the player beats the server, which has been wrong before',
      (t) async {
    // Same class of bug as the transposed EXIF rows that made
    // ResolvedAspect measure photographs in the first place.
    final h = await _pumpMedia(
        t, url: _video, isVideo: true, knownAspect: _landscape);
    expect(h.aspect, closeTo(_landscape, 0.001));
    h.report!(_portrait);
    await t.pump();
    expect(h.aspect, closeTo(_portrait, 0.001));
  });

  testWidgets('the server\'s shape is used until the player speaks',
      (t) async {
    // So the box does not jump on a record that does have dimensions.
    final h = await _pumpMedia(
        t, url: _video, isVideo: true, knownAspect: _portrait);
    expect(h.aspect, closeTo(_portrait, 0.001));
  });

  testWidgets('a nonsense shape from either source is refused', (t) async {
    final h = await _pumpMedia(t, url: _video, isVideo: true, knownAspect: 0);
    expect(h.aspect, closeTo(_fallback, 0.001),
        reason: 'a zero ratio would be an infinitely wide box');
    h.report!(0);
    await t.pump();
    expect(h.aspect, closeTo(_fallback, 0.001));
    h.report!(-2);
    await t.pump();
    expect(h.aspect, closeTo(_fallback, 0.001));
  });

  testWidgets('a recycled slide forgets the last clip\'s shape', (t) async {
    // A PageView reuses the element. Carrying the previous clip's shape over
    // would box a landscape video portrait for as long as it took the new
    // player to report — and that is the window the crop happened in.
    late ValueChanged<double> report;
    Widget stage(String url) => MaterialApp(
          home: ResolvedMediaAspect(
            url: url,
            isVideo: true,
            knownAspect: null,
            fallback: _fallback,
            builder: (_, aspect, r) {
              report = r;
              return SizedBox(key: ValueKey(aspect));
            },
          ),
        );

    await t.pumpWidget(stage(_video));
    report(_portrait);
    await t.pump();
    expect(
        (t.widget<SizedBox>(find.byType(SizedBox)).key as ValueKey).value,
        closeTo(_portrait, 0.001));

    await t.pumpWidget(stage('https://cdn.example.com/events/other.mp4'));
    await t.pump();
    expect(
        (t.widget<SizedBox>(find.byType(SizedBox)).key as ValueKey).value,
        closeTo(_fallback, 0.001));
  });

  testWidgets('a photograph still measures itself, unchanged', (t) async {
    // The other half: this must not have become a worse ResolvedAspect for
    // stills. A seeded measurement is what a decoded photo produces.
    ImageAspectCache.seed(_photo, _portrait);
    final h = await _pumpMedia(
        t, url: _photo, isVideo: false, knownAspect: _landscape);
    expect(h.aspect, closeTo(_portrait, 0.001),
        reason: 'the photo itself beats a transposed stored row');
  });
}
