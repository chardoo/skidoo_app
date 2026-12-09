import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jperg_app/components/media/media_rail_action.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/utils/responsive.dart';
import 'package:jperg_app/features/gallery/data/saved_photos.dart';
import 'package:jperg_app/features/gallery/presentation/found/widgets/found_photo_meta_bar.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// Where the download sits across the bottom of the viewer.
///
/// It reads as the bottom of the column of reactions down the right-hand edge,
/// and it is not one: the reactions are bare 24-point glyphs and the download
/// is a 24-point glyph centred in a 44-point tap target. Both ends are flush
/// with the same inset, so the padding that makes the download pressable also
/// held its arrow ten points inside the glyphs above it — far enough to look
/// untidy, not far enough to look like a bug, which is why it survived.
///
/// The fix moves the control right by its own dead space. These pin the result
/// rather than the method: what has to be true is that the *glyphs* line up and
/// the *target* stays finger-sized.
Widget host(Widget child) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        theme: ThemeData.dark()
            .copyWith(extensions: const [AppThemeExtension.dark]),
        home: Scaffold(
          // The viewer's stage: the rail pinned to the right edge of the
          // photo, the meta bar across the bottom of it. Same insets as
          // `found_photo_stage.dart`, which is what makes this comparable.
          body: Stack(
            children: [
              Positioned(
                right: AppSpacing.md.w,
                top: 0,
                child: MediaRailAction(
                  icon: Icons.favorite_border,
                  semanticLabel: 'Like',
                  onTap: () {},
                ),
              ),
              Positioned(left: 0, right: 0, bottom: 0, child: child),
            ],
          ),
        ),
      ),
    );

/// A photo the viewer has bought, which is what earns the download outside
/// Found you — see [FoundPhotoActions.unrestricted].
Photo photo() => Photo.fromMap({
      'id': 'pic-1',
      'url': 'https://cdn.example.com/pic-1.jpg',
      'price': 20,
      'isPurchased': true,
      'public': true,
      'comments_enabled': true,
      'event': const {'id': 'evt-1', 'eventName': 'Praise Reloaded 2026'},
    });

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(390 * 3, 844 * 3);
    view.devicePixelRatio = 3;
    GetIt.I.registerSingleton<SavedPhotos>(SavedPhotos(_EmptyStore()));
  });

  tearDown(GetIt.I.reset);

  testWidgets('the download glyph sits on the same axis as a reaction',
      (tester) async {
    await tester.pumpWidget(host(FoundPhotoMetaBar(photo: photo())));
    await tester.pump();

    final reaction = tester.getCenter(find.byIcon(Icons.favorite_border));
    final download = tester.getCenter(find.byIcon(Icons.download_outlined));

    // Half a logical pixel, because the glyph size is rounded and the
    // overhang is half of a difference — not because a point of drift would
    // be acceptable.
    expect(download.dx, closeTo(reaction.dx, 0.5));
  });

  testWidgets('and keeps a finger-sized target while it does', (tester) async {
    // The whole reason the two did not line up. Shrinking this control to its
    // glyph would align it and leave a 26-point button, which is the trade
    // the nudge exists to avoid.
    await tester.pumpWidget(host(FoundPhotoMetaBar(photo: photo())));
    await tester.pump();

    final size = tester.getSize(
      find.ancestor(
        of: find.byIcon(Icons.download_outlined),
        matching: find.byType(SizedBox),
      ).first,
    );
    expect(size.width, greaterThanOrEqualTo(kMinTapTarget));
    expect(size.height, greaterThanOrEqualTo(kMinTapTarget));
  });

  testWidgets('it does not run off the right-hand edge', (tester) async {
    // The nudge is outward. A control that aligned by leaving the screen
    // would be a worse answer than the misalignment.
    await tester.pumpWidget(host(FoundPhotoMetaBar(photo: photo())));
    await tester.pump();

    final box = tester.getRect(find.byIcon(Icons.download_outlined));
    expect(box.right, lessThan(390));
  });

  group('the arithmetic behind it', () {
    test('a control with no tap target is exactly its glyph', () {
      // Which is what the vertical rail draws, and why the rail needs no
      // correction of its own.
      expect(MediaRailAction.overhang(), 0);
    });

    test('a padded control overhangs by half its dead space', () {
      // 44 around a 24-point glyph: ten either side.
      expect(
        MediaRailAction.overhang(tapTargetSize: 44, iconSize: 24),
        closeTo((44 - MediaRailAction.glyphSize(24)) / 2, 0.001),
      );
    });

    test('a tap target smaller than a finger is floored before measuring', () {
      // `tapTargetSize: 40` becomes 44 inside the control, so the overhang
      // has to be measured from 44 or the glyph lands short.
      expect(
        MediaRailAction.overhang(tapTargetSize: 40, iconSize: 24),
        MediaRailAction.overhang(tapTargetSize: kMinTapTarget, iconSize: 24),
      );
    });

    test('a glyph larger than its target never pulls the control left', () {
      expect(MediaRailAction.overhang(tapTargetSize: 44, iconSize: 80), 0);
    });
  });
}

class _EmptyStore implements SavedPhotoStore {
  @override
  Future<List<String>> savedIds() async => const [];
  @override
  Future<void> save(String pictureId) async {}
  @override
  Future<void> unsave(String pictureId) async {}
}
