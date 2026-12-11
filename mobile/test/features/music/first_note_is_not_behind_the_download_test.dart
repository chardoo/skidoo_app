import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Nothing slow sits between a card arriving and its first note.
///
/// The soundtrack is preloaded so the buffer fills early — and the preload
/// was then **awaited**, which does the opposite of what preloading is for.
/// `setAudioSource(preload: true)` resolves once the platform has loaded and
/// *prepared* the source: it returns the track's duration, which it cannot
/// know without fetching enough of the file to read it. Awaiting it put the
/// whole chain — DNS, the redirect to the signed URL, the connection, the
/// first chunks — in front of the seek, the volume reset and `play()`, with
/// the card on screen and silent throughout. The delay was moved, not
/// removed, which is why it was still reported after the preload landed.
///
/// `play()` against a source that is still preparing is not an error on
/// either platform; both queue it and begin the moment the buffer allows. So
/// the load is left in flight and the rest of the chain overlaps it.
///
/// Asserted against the source because the behaviour belongs to `just_audio`
/// and the controller's tests drive a fake player — a fake cannot reproduce
/// a platform call that waits on a network. What *can* be checked, and is
/// the thing that regressed, is whether the call is awaited.
void main() {
  final player = File(
    'lib/features/music/presentation/feed_music_player.dart',
  ).readAsStringSync();

  group('the source load', () {
    test('is not awaited', () {
      // `await _player.setAudioSource(` is the regression, in one line.
      expect(
        RegExp(r'await\s+_player\s*\.?\s*setAudioSource').hasMatch(player),
        isFalse,
        reason: 'awaiting setAudioSource(preload: true) waits for the source '
            'to be prepared — the download lands in front of the first note. '
            'Leave it in flight; play() queues against a preparing source.',
      );
    });

    test('still preloads', () {
      // The other half. Not awaiting a load that never starts filling the
      // buffer would be slower than either.
      expect(player, contains('preload: true'));
    });

    test('has somewhere for its failure to land', () {
      // An un-awaited future with no catch is an unhandled async error
      // rather than a card that is quietly silent — and music is decoration
      // on a feed, so silence is the right outcome and a crash is not.
      expect(player, contains('catchError'));
    });
  });

  group('the rest of the start chain', () {
    test('the loop mode is not awaited either', () {
      // A property, which the source does not depend on. Awaiting it put a
      // second platform round trip in front of every card.
      expect(
        RegExp(r'await\s+_player\s*\.?\s*setLoopMode').hasMatch(player),
        isFalse,
        reason: 'setLoopMode is a property and nothing waits on it',
      );
    });

    test('play is not awaited to completion', () {
      // Pinned already elsewhere and restated here because this file is
      // about everything between the card and the sound: `play()` resolves
      // when playback *finishes*, and this player loops forever.
      expect(
        RegExp(r'await\s+_player\s*\.?\s*play\(').hasMatch(player),
        isFalse,
        reason: 'play() resolves when playback ends, which under LoopMode.all '
            'never happens — awaiting it strands the fade at volume zero',
      );
    });
  });

  group('the controller', () {
    final controller = File(
      'lib/features/music/presentation/feed_music_controller.dart',
    ).readAsStringSync();

    test('still silences before it plays', () {
      // The one await that has to stay: playing at the previous card's
      // volume for even a frame is audible, and a fade that starts from full
      // volume is not a fade.
      expect(controller, contains('await _player.setVolume(0)'));
    });

    test('warms the network only after sound has started', () {
      // Prefetching the next card's audio is the right thing to do and the
      // wrong thing to do *first* — it competes for the connection at the
      // one moment that decides whether the card feels instant.
      final play = controller.indexOf('_player.play()');
      final warmCurrent = controller.indexOf('_warmCurrentSoundtrack(generation');
      final warmNext = controller.indexOf('_warmNextSoundtrack(generation');
      expect(play, greaterThan(0));
      expect(warmCurrent, greaterThan(play));
      expect(warmNext, greaterThan(play));
    });
  });
}
