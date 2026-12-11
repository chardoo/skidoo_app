import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/common/widgets/verification_badges.dart';
import 'package:jperg_app/core/common/widgets/verified_badge.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';

/// What a verification badge looks like.
///
/// The seal — `Icons.verified_rounded` — is its own container: the colour is
/// the shape and the tick is knocked out of it. Every other mark in the set
/// is an ordinary pictogram, and drawn bare it read as a stray icon sitting
/// after a name rather than as a claim the platform is making. A camera in
/// slate grey beside a creator's handle is what got reported.
Widget host(Widget child) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        theme: ThemeData.dark()
            .copyWith(extensions: const [AppThemeExtension.dark]),
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  setUp(() {
    VerificationBadges.set(const [
      VerificationBadge(
          slug: 'press', label: 'Press', icon: 'camera', color: 'slate'),
    ]);
  });

  testWidgets('a category mark rests in a round container', (t) async {
    await t.pumpWidget(host(const VerifiedBadge(category: 'press')));
    await t.pump();

    final box = t.widget<Container>(find.descendant(
      of: find.byType(VerifiedBadge),
      matching: find.byType(Container),
    ));
    final decoration = box.decoration as BoxDecoration;

    expect(decoration.shape, BoxShape.circle,
        reason: 'round, not a rounded square');
    expect(decoration.color, isNotNull,
        reason: 'the badge colour is the ground, not the glyph');
  });

  testWidgets('and the glyph inside it is white, with room around it',
      (t) async {
    await t.pumpWidget(host(const VerifiedBadge(category: 'press')));
    await t.pump();

    final icon = t.widget<Icon>(find.byType(Icon));
    expect(icon.icon, Icons.camera_alt_rounded);
    expect(icon.color, Colors.white);

    final disc = t.getSize(find.byType(Container).first);
    final glyph = t.getSize(find.byType(Icon));
    expect(glyph.width, lessThan(disc.width),
        reason: 'a glyph touching the edge stops the disc reading as a disc');
    expect(glyph.width, greaterThan(disc.width * 0.5),
        reason: 'and one lost in the middle is a smudge');
  });

  testWidgets('the seal is left alone — it is already a badge', (t) async {
    // Wrapping it would be a badge drawn on top of a badge.
    await t.pumpWidget(host(const VerifiedBadge()));
    await t.pump();

    expect(
      find.descendant(
        of: find.byType(VerifiedBadge),
        matching: find.byType(Container),
      ),
      findsNothing,
    );
    expect(t.widget<Icon>(find.byType(Icon)).icon, Icons.verified_rounded);
  });

  testWidgets('both marks occupy the same space on a name line', (t) async {
    // Otherwise a creator's row reflows when an admin changes their
    // category, and the set reads as marks from two different systems.
    await t.pumpWidget(host(const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        VerifiedBadge(),
        VerifiedBadge(category: 'press'),
      ],
    )));
    await t.pump();

    final sizes = t.widgetList<VerifiedBadge>(find.byType(VerifiedBadge));
    expect(sizes.length, 2);
    final seal = t.getSize(find.byType(VerifiedBadge).first);
    final disc = t.getSize(find.byType(VerifiedBadge).last);
    expect(disc.width, closeTo(seal.width, 0.5));
    expect(disc.height, closeTo(seal.height, 0.5));
  });

  testWidgets('nothing is drawn for an unverified account', (t) async {
    await t.pumpWidget(host(const VerifiedBadge(isVerified: false)));
    await t.pump();
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Container), findsNothing);
  });
}
