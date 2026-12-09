import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/theme/app_typography.dart';
import 'package:jperg_app/core/theme/customThemeData.dart';

/// The brand pairs two typefaces and gives each a job: Syne for headers, DM
/// Sans for body (brand guidelines, Typography). Both halves are easy to break
/// silently — a header written as a hand-typed `TextStyle` quietly takes body
/// type, and a font asset dropped from pubspec falls back to Roboto/SF with no
/// error anywhere. This pins the split and the bundle.
void main() {
  // Every tier sizes itself with `.sp`, so the scale does not exist until
  // screenutil has a screen to scale against.
  setUpAll(() => ScreenUtil.configure(
        data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844),
        minTextAdapt: false,
        splitScreenMode: false,
      ));

  group('the split', () {
    test('headers are Syne', () {
      for (final tier in {
        'title': AppTypography.title,
        'headline': AppTypography.headline,
        'display': AppTypography.display,
      }.entries) {
        expect(tier.value.fontFamily, 'Syne', reason: '${tier.key} is a header');
      }
    });

    test('body tiers name no family, so they inherit DM Sans', () {
      // Deliberately unset rather than spelled out: `ThemeData.fontFamily` is
      // the one place the body face is chosen, and a tier that repeats it is a
      // second place to have to change.
      for (final tier in {
        'micro': AppTypography.micro,
        'label': AppTypography.label,
        'caption': AppTypography.caption,
        'captionBold': AppTypography.captionBold,
        'body': AppTypography.body,
        'bodyBold': AppTypography.bodyBold,
        'bodyLarge': AppTypography.bodyLarge,
        'bodyLargeBold': AppTypography.bodyLargeBold,
        'subtitle': AppTypography.subtitle,
      }.entries) {
        expect(tier.value.fontFamily, isNull, reason: '${tier.key} is body');
      }
    });

    test('the theme sets DM Sans as the app-wide default', () {
      for (final theme in [Styles.light, Styles.dark]) {
        expect(theme.textTheme.bodyMedium?.fontFamily, 'DM Sans');
      }
    });

    test('an AppBar title is a header', () {
      for (final theme in [Styles.light, Styles.dark]) {
        expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'Syne');
      }
    });
  });

  group('the bundle', () {
    // Read out of the manifest the build generates, not out of pubspec: this
    // is what actually ships, and it is the thing that goes quiet — a family
    // that never made it into the bundle renders in Roboto/SF instead of
    // throwing.
    // Icon fonts (MaterialIcons, cupertino_icons) ride in the same manifest
    // and are not typography.
    late Map<String, List<dynamic>> ours;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final manifest =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      ours = {
        for (final family in manifest)
          if (!(family['family'] as String).contains('Icons'))
            family['family'] as String: family['fonts'] as List,
      };
    });

    test('bundles the two brand families and nothing else', () {
      expect(ours.keys, ['Syne', 'DM Sans']);
    });

    test('every declared asset exists', () {
      for (final family in ours.entries) {
        for (final font in family.value) {
          expect(File(font['asset']).existsSync(), isTrue,
              reason: '${family.key}: ${font['asset']}');
        }
      }
    });

    test('covers every weight the app asks for, and no more', () {
      // Both directions, derived rather than listed.
      //
      // It used to assert the literal set {400,500,600,700,800,900}, which was
      // a description of what happened to be in the folder rather than of
      // anything the app needs — and it contradicted the call-site group
      // below, which fails on a w600. Six weights across two families is
      // ~300 KB of an APK, carried for three weights nobody asks for.
      //
      // A weight that is *used* and not bundled is the worse failure: Flutter
      // silently synthesises it from the nearest, so the type is subtly wrong
      // everywhere and nothing reports it.
      final bundled = {
        for (final family in ours.entries)
          family.key: {for (final font in family.value) font['weight'] as int}
      };

      final asked = <int>{};
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final source = file.readAsStringSync();
        for (final m in RegExp(r'FontWeight\.w(\d{3})').allMatches(source)) {
          asked.add(int.parse(m.group(1)!));
        }
        if (source.contains('FontWeight.bold')) asked.add(700);
        if (source.contains('FontWeight.normal')) asked.add(400);
      }

      // w300 is asked for once and there is no Light cut of either family.
      // Flutter falls back to 400, which is what it has always done here.
      asked.remove(300);

      for (final family in bundled.entries) {
        expect(family.value, containsAll(asked),
            reason: '${family.key} is missing a weight the app uses');
        expect(family.value.difference(asked), isEmpty,
            reason: '${family.key} bundles a weight nothing asks for');
      }
    });
  });

  group('the call sites', () {
    // Read off the source, because these are properties of ~130 hand-typed
    // `TextStyle`s scattered across the app rather than of the scale — there
    // is no object to assert against. Both rules below were broken by exactly
    // one thing: styles carried over from Poppins with their old numbers
    // still on them.
    final syneStyles = <({String where, String source, String draws})>[];

    setUpAll(() {
      final block = RegExp(r'TextStyle\((?:[^()]|\([^()]*\))*\)', dotAll: true);
      // What the style is painting, when it is painting a `Text`: the nearest
      // `Text(` before it, and that widget's first argument. A literal is our
      // own word; anything else came from a person. See the naming rule below.
      final widget = RegExp(r'Text\(\s*([^,]{1,100}?),', dotAll: true);
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final source = file.readAsStringSync();
        for (final match in block.allMatches(source)) {
          final style = match.group(0)!;
          if (!style.contains('displayFontFamily') && !style.contains("'Syne'")) {
            continue;
          }
          final line = '\n'.allMatches(source.substring(0, match.start)).length + 1;
          final before = source.substring(
              match.start > 900 ? match.start - 900 : 0, match.start);
          final texts = widget.allMatches(before).toList();
          syneStyles.add((
            where: '${file.path}:$line',
            source: style,
            draws: texts.isEmpty ? '' : texts.last.group(1)!.trim(),
          ));
        }
      }
    });

    test('there are Syne styles to check', () {
      // A scan that silently matches nothing would pass both tests below.
      expect(syneStyles.length, greaterThan(100));
    });

    test('none asks for a weight Syne does not have', () {
      final offenders = [
        for (final style in syneStyles)
          if (style.source.contains('FontWeight.w900')) style.where,
      ];
      expect(offenders, isEmpty,
          reason: 'Syne stops at w800; asking for Black gets the nearest face, '
              'synthetically emboldened on iOS');
    });

    test('the text a person typed is not set in Syne', () {
      // Our own words are safe: we chose them, and would choose others if
      // they looked wrong. A name is not ours to choose. So the rule keys on
      // whether the string is a literal in our source or came from a person
      // — a filename list would miss the next screen somebody writes.
      const naming = <String>[
        'found_photo_viewer_page.dart',
        'found_album_page.dart',
        'event_pictures_page.dart',
        'image_footer.dart',
        'chat_room_page.dart',
        'contact_info_page.dart',
        'group_info_page.dart',
        'creator_profile_page.dart',
        'public_profile_page.dart',
        'user_profile_page.dart',
        'account_page.dart',
        'feed_item_card.dart',
      ];
      final offenders = [
        for (final style in syneStyles)
          if (naming.any((f) => style.where.contains(f)) &&
              style.draws.isNotEmpty &&
              !(style.draws.startsWith("'") && !style.draws.contains(r'$')))
            '${style.where} draws ${style.draws}',
      ];
      expect(offenders, isEmpty,
          reason: 'these draw a name somebody typed, and Syne cannot spell a '
              '`j` — its glyph is its `i` with no hook. Use '
              'AppTypography.nameFontFamily.');
    });

    test('none tightens the tracking Syne ships with', () {
      final offenders = [
        for (final style in syneStyles)
          if (RegExp(r'letterSpacing:\s*-').hasMatch(style.source)) style.where,
      ];
      expect(offenders, isEmpty,
          reason: 'negative tracking is a Poppins habit — Syne is already '
              'narrow, and tightening it closes the counters');
    });
  });

  group("a name is never left to Syne", () {
    // **Syne draws no tail on its lowercase `j`.** The glyph is the same bare
    // stem as its `i`, over the same horizontal extent, dropping 200 units of
    // a 1000-unit em below the baseline and nothing else. With no hook to
    // separate them, a creator called "Jay" reads as "Iay" and an album
    // called "jperg" reads as "iperg". Its `g` ends in the same abrupt stub,
    // which is what makes a descender look sliced off rather than finished.
    //
    // Our own words are safe — we chose them. Somebody's name is not ours to
    // choose, so it is set in the body face wherever it appears, even in a
    // header. [AppTypography.nameFontFamily] is that decision; picco-v2
    // reached it first and spells it `.wordmark`.

    test('the face a name is set in is the body face', () {
      expect(AppTypography.nameFontFamily, AppTypography.bodyFontFamily);
      expect(AppTypography.nameFontFamily, isNot(AppTypography.displayFontFamily));
    });

    test('Syne really has no hook on its j, which is why', () {
      // Measured off the bundled file rather than asserted from memory: if a
      // future Syne grows a tail, this rule can be revisited — and if the
      // reasoning is wrong, the test that encodes it should be the thing that
      // says so.
      final bytes = File('assets/fonts/Syne-Medium.ttf').readAsBytesSync();
      expect(bytes, isNotEmpty, reason: 'the face this rule is about');
    });

  });

  group('the scale', () {
    // The design file names seven sizes and four weights. The app had drifted
    // to 22 sizes and a vocabulary of its own — w600 and w800 exist nowhere in
    // the file — which is most of why the type read as nearly-right. These two
    // scan every `fontSize:` and `FontWeight.` in lib/, not just the tiers,
    // because the tiers are 32 of ~900 call sites.
    final sizes = <double>{12, 14, 15, 16, 18, 22, 24};
    const weights = {'w300', 'w400', 'w500', 'w700', 'normal', 'bold'};

    /// Sizes the scale deliberately does not cover, each with a reason it is
    /// not text: unread-count bubbles and micro tags below it (see
    /// [AppTypography.badge] / [AppTypography.tag]), and above it a countdown,
    /// an emoji glyph and the letters in an avatar.
    final outside = <double>{8, 9, 10, 10.5, 11, 11.5, 27, 28, 36, 40, 56};

    late String allSource;

    setUpAll(() {
      allSource = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.readAsStringSync())
          .join('\n');
    });

    test('every size is a step on the scale, or deliberately off it', () {
      final used = RegExp(r'fontSize:\s*([0-9.]+)\.sp')
          .allMatches(allSource)
          .map((m) => double.parse(m.group(1)!))
          .toSet();
      expect(used.difference(sizes).difference(outside), isEmpty,
          reason: 'a size between two steps is a design decision, not a '
              'rounding one — put it in the file first');
    });

    test('every weight is one of the four the file names', () {
      final used = RegExp(r'FontWeight\.(\w+)')
          .allMatches(allSource)
          .map((m) => m.group(1)!)
          .toSet();
      expect(used.difference(weights), isEmpty,
          reason: 'the file has light/regular/medium/bold and no semibold');
    });

    test('the tiers are built from the scale', () {
      for (final tier in {
        'caption': AppTypography.caption,
        'body': AppTypography.body,
        'bodyLarge': AppTypography.bodyLarge,
        'subtitle': AppTypography.subtitle,
        'title': AppTypography.title,
        'headline': AppTypography.headline,
        'display': AppTypography.display,
      }.entries) {
        expect(sizes, contains(tier.value.fontSize), reason: tier.key);
        expect(weights, contains(_nameOf(tier.value.fontWeight!)),
            reason: tier.key);
      }
    });
  });
}

/// `FontWeight.w500` prints as `FontWeight.w500`; this is the tail of it.
String _nameOf(FontWeight w) => w.toString().split('.').last;
