import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/features/music/domain/entities/music_track.dart';
import 'package:jperg_app/features/music/presentation/feed_music_controller.dart';
import 'package:jperg_app/features/music/presentation/feed_music_player.dart';

/// Records what the engine was asked to do, so the rules can be asserted
/// without a platform channel.
class FakePlayer implements FeedMusicPlayer {
  final List<List<String>> loads = [];
  final List<double> volumes = [];

  /// Every seek asked for, in order — how the resume rules are asserted.
  final List<({Duration position, int index})> seeks = [];
  int plays = 0;
  int pauses = 0;
  bool disposed = false;

  /// Whether sound is running right now. Tracked as state rather than derived
  /// from the counts: a claim pauses before it starts, so plays and pauses
  /// legitimately tie while audible.
  bool _playing = false;

  /// Set to have [load] throw, standing in for a dead URL or an outage.
  Object? loadError;

  /// Have [play] return a Future that never resolves — which is precisely what
  /// the real just_audio player did. Its `play()` completes only when playback
  /// completes, is paused or is stopped, and the feed loops forever, so it
  /// resolved never. See the test that uses this.
  bool playNeverCompletes = false;

  final _index = StreamController<int?>.broadcast();
  final _errors = StreamController<Object>.broadcast();

  bool get isPlaying => _playing;

  /// The volume actually in force — what a listener would hear.
  double get volume => volumes.isEmpty ? 0 : volumes.last;

  @override
  Stream<int?> get currentIndexStream => _index.stream;

  @override
  Stream<Object> get errorStream => _errors.stream;

  void emitIndex(int i) => _index.add(i);

  /// What the platform reports when it cannot play something — a refused
  /// redirect, an unsupported codec, a URL that 404s.
  void emitError(Object error) => _errors.add(error);

  /// An error delivered on the index stream rather than as a value, which is
  /// how just_audio surfaces some failures.
  void emitIndexError(Object error) => _index.addError(error);

  @override
  Duration get position => _position;
  Duration _position = Duration.zero;

  /// Which queue entry the fake is on, moved only by [seek] — the controller
  /// learns about natural advances through [emitIndex] instead.
  int queueIndex = 0;

  /// Stands in for time passing while a card is on screen. Nothing here runs a
  /// clock; tests say where playback has got to.
  void advanceTo(Duration position) => _position = position;

  /// What is queued, so the fake reproduces the real player's most
  /// consequential behaviour for these tests: re-loading the *same* sources is
  /// a no-op and leaves the position alone, while loading anything else starts
  /// a new queue at zero. Without that, resuming would look like it worked
  /// even if the controller never seeked.
  List<String>? _loaded;

  @override
  Future<void> load(List<String> urls) async {
    if (loadError != null) throw loadError!;
    loads.add(List.of(urls));
    if (_loaded != null && _loaded!.length == urls.length) {
      var same = true;
      for (var i = 0; i < urls.length; i++) {
        if (_loaded![i] != urls[i]) same = false;
      }
      if (same) return;
    }
    _loaded = List.of(urls);
    _position = Duration.zero;
    queueIndex = 0;
  }

  @override
  Future<void> seek(Duration position, {int index = 0}) async {
    seeks.add((position: position, index: index));
    _position = position;
    queueIndex = index;
  }

  @override
  Future<void> play() async {
    plays++;
    _playing = true;
    if (playNeverCompletes) await Completer<void>().future;
  }

  @override
  Future<void> pause() async {
    pauses++;
    _playing = false;
  }

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  Future<void> dispose() async {
    disposed = true;
    await _index.close();
  }
}

MusicTrack track(String id, {String url = ''}) => MusicTrack(
      id: id,
      title: 'Track $id',
      artist: 'Artist $id',
      streamUrl: url.isEmpty ? 'https://cdn.test/$id.mp3' : url,
    );

const _settle = Duration(milliseconds: 10);

FeedMusicController build(
  FakePlayer player, {
  List<bool>? persisted,
  Future<String?> Function(String)? resolveSource,
  Future<void> Function(String)? warmSource,
}) =>
    FeedMusicController(
      player: player,
      settleDelay: _settle,
      // Ramping is orthogonal to every rule under test, and stepping a timer
      // through eight slices in each one would only obscure them.
      fadeDuration: Duration.zero,
      // Straight through by default: the real one downloads audio to disk, and
      // none of the rules under test here are about caching. The tests that
      // *are* pass their own.
      resolveSource: resolveSource ?? (url) async => url,
      // Nothing by default. Warming is a background download and the rules
      // under test here are not about it; the tests that *are* pass their own.
      warmSource: warmSource ?? (_) async {},
      persistMuted: persisted == null
          ? null
          : (muted) async => persisted.add(muted),
    );

/// Let the settle timer fire and the async start run to completion.
Future<void> settle(WidgetTester t) async {
  await t.pump(_settle);
  await t.pumpAndSettle();
}

void main() {
  _buildPhaseTests();
  _prefetchTests();
  group('claiming', () {
    testWidgets('a claimed card plays its soundtrack', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.loads, [
        ['https://cdn.test/a.mp3']
      ]);
      expect(player.isPlaying, isTrue);
      expect(music.nowPlaying.value?.eventId, 'event-1');
    });

    testWidgets('the sound comes up even if play() never resolves', (t) async {
      // The bug that shipped, and the reason the feed was silent on device
      // while every test here passed.
      //
      // just_audio's play() completes "when the playback completes or is
      // paused or stopped". The feed loops with LoopMode.all, so it resolved
      // never — and the controller awaited it. Everything after that await was
      // unreachable: the pill never lit, and the fade that takes the volume off
      // zero never ran. The audio was playing perfectly, at volume zero, with
      // no error anywhere to say so.
      //
      // The fake used to resolve immediately, which is why nothing caught it.
      final player = FakePlayer()..playNeverCompletes = true;
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.isPlaying, isTrue);
      expect(player.volume, FeedMusicController.playbackVolume,
          reason: 'the fade must still have run');
      expect(music.nowPlaying.value?.eventId, 'event-1',
          reason: 'the pill must still have lit');
    });

    testWidgets('nothing starts before the card has settled', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      // Mid-flick: the card is in focus but the thumb has not stopped.
      await t.pump(const Duration(milliseconds: 5));

      expect(player.loads, isEmpty, reason: 'must not load until settled');
      expect(player.isPlaying, isFalse);

      await settle(t);
      expect(player.isPlaying, isTrue);
    });

    testWidgets('flicking through cards costs one load, not one per card',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      // Ten cards go by under the settle delay — the debounce this exists for.
      for (var i = 0; i < 10; i++) {
        music.claim(#card, 'event-$i', [track('$i')]);
        await t.pump(const Duration(milliseconds: 2));
      }
      await settle(t);

      expect(player.loads, hasLength(1));
      expect(player.loads.single.single, contains('9'),
          reason: 'the card actually landed on is the one that plays');
    });

    testWidgets('an unscored event plays nothing at all', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', const []);
      await settle(t);

      expect(player.loads, isEmpty);
      expect(player.isPlaying, isFalse);
      expect(music.nowPlaying.value, isNull);
    });

    testWidgets('re-claiming the same event does not restart it', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      final playsAfterFirst = player.plays;

      // What every rebuild does — the card recomputes its desire and pushes it.
      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.plays, playsAfterFirst);
      expect(player.loads, hasLength(1));
    });
  });

  group('releasing', () {
    testWidgets('a released card goes silent', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      expect(player.isPlaying, isTrue);

      music.release(#cardA);
      await t.pumpAndSettle();

      expect(player.isPlaying, isFalse);
      expect(music.nowPlaying.value, isNull);
    });

    testWidgets('an outgoing card cannot silence the incoming one', (t) async {
      // The ordering hazard the ownership guard exists for: swiping A → B
      // fires both cards' handlers, and if A's release lands *after* B's claim
      // an unguarded controller would stop the music B just started — silence
      // on every second swipe.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      music.claim(#cardB, 'event-2', [track('b')]);
      music.release(#cardA); // arrives late, from the card that lost focus
      await settle(t);

      expect(player.isPlaying, isTrue, reason: 'B must still be playing');
      expect(music.nowPlaying.value?.eventId, 'event-2');
    });

    testWidgets('releasing a card that never held the sound changes nothing',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      music.release(#somebodyElse);
      await t.pumpAndSettle();

      expect(player.isPlaying, isTrue);
      expect(music.nowPlaying.value?.eventId, 'event-1');
    });
  });

  group('coming back to an event', () {
    // A feed is scrolled back through as much as forward. A soundtrack that
    // restarts every time its card returns means the first few seconds of a
    // track are the only part anybody ever hears — most sharply on a card
    // carrying a video, where reaching the video slide and swiping back is a
    // release and a claim of the same event seconds apart.

    testWidgets('an event picked back up resumes where it left off', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 12));

      // Away to another scored event, which loads over event-1's queue — this
      // is what makes a seek necessary rather than merely tidy.
      music.claim(#cardB, 'event-2', [track('b')]);
      await settle(t);
      expect(player.position, Duration.zero, reason: 'event-2 starts at its top');

      music.claim(#cardA2, 'event-1', [track('a')]);
      await settle(t);

      expect(player.seeks, [(position: const Duration(seconds: 12), index: 0)]);
      expect(player.isPlaying, isTrue);
    });

    testWidgets('a video slide interrupts the track rather than ending it',
        (t) async {
      // The reported case. Swiping onto a card's video releases the music so
      // the two soundtracks do not overlap; swiping back off it claims the same
      // event again, and that has to land where the track was.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 9));

      music.release(#cardA); // onto the video slide
      await t.pumpAndSettle();
      expect(player.isPlaying, isFalse);

      music.claim(#cardA, 'event-1', [track('a')]); // and back onto a photo
      await settle(t);

      expect(player.seeks.single.position, const Duration(seconds: 9));
      expect(player.isPlaying, isTrue);
    });

    testWidgets('a multi-track soundtrack resumes in the track it was on',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b'), track('c')]);
      await settle(t);
      player.emitIndex(2);
      await t.pumpAndSettle();
      player.advanceTo(const Duration(seconds: 4));

      music.claim(#cardB, 'event-2', [track('z')]);
      await settle(t);
      music.claim(#cardA2, 'event-1', [track('a'), track('b'), track('c')]);
      await settle(t);

      expect(player.seeks.single,
          (position: const Duration(seconds: 4), index: 2));
      expect(music.nowPlaying.value?.track.id, 'c',
          reason: 'the pill names the track being resumed, not the first one');
    });

    testWidgets('a card swiped past before it sounded remembers nothing',
        (t) async {
      // The trap: the player's position belongs to whatever last played. A card
      // claimed and gone inside the settle delay never started, so saving the
      // position under *its* id would drop it into the middle of a track it has
      // never played a note of.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 12));

      // Straight past event-2 without it ever making a sound.
      music.claim(#cardB, 'event-2', [track('b')]);
      music.claim(#cardC, 'event-3', [track('c')]);
      await settle(t);

      music.claim(#cardB2, 'event-2', [track('b')]);
      await settle(t);

      expect(player.seeks, isEmpty,
          reason: 'event-2 has never been heard — it starts at its top');
    });

    testWidgets('returning from the background does not rewind', (t) async {
      // The resume point is spent when it is applied. Left in place it would be
      // re-applied by the next start for the same card — and backgrounding and
      // returning is exactly that — jumping back to wherever the card was when
      // it was last scrolled away from.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 5));
      music.release(#cardA);
      await t.pumpAndSettle();

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      expect(player.seeks.single.position, const Duration(seconds: 5));

      // Played on, then the phone was locked and unlocked.
      player.advanceTo(const Duration(seconds: 20));
      music.didChangeAppLifecycleState(AppLifecycleState.paused);
      await t.pumpAndSettle();
      music.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pumpAndSettle();

      expect(player.seeks, hasLength(1), reason: 'no second seek backwards');
      expect(player.position, const Duration(seconds: 20));
      expect(player.isPlaying, isTrue);
    });

    testWidgets('what was being listened to does not survive sign-out',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 7));

      music.endSession();
      await t.pumpAndSettle();

      music.claim(#cardA2, 'event-1', [track('a')]);
      await settle(t);

      expect(player.seeks, isEmpty,
          reason: 'the next person to sign in starts the track at its top');
    });

    testWidgets('the memory is bounded', (t) async {
      // An infinite feed is exactly where an unbounded map matters.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#card0, 'event-0', [track('0')]);
      await settle(t);
      player.advanceTo(const Duration(seconds: 3));

      for (var i = 1; i <= 40; i++) {
        music.claim(#card, 'event-$i', [track('$i')]);
        await settle(t);
        player.advanceTo(const Duration(seconds: 3));
      }

      player.seeks.clear();
      music.claim(#cardBack, 'event-0', [track('0')]);
      await settle(t);

      expect(player.seeks, isEmpty,
          reason: 'the oldest event has been forgotten');
    });
  });

  group('level', () {
    testWidgets('a card comes in quietly, never at full output', (t) async {
      // What this was reported for: the unmuted level was a bare `1`, so every
      // card that settled came in at the device's full output — startling on
      // speakers, worse on headphones. Music under a feed card is room tone
      // nobody asked for; it has to sit under the app rather than take it over.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.volume, lessThan(0.35),
          reason: 'this is background music, not something anyone chose');
      expect(player.volume, greaterThan(0.05),
          reason: 'too quiet to hear is no better than silent');
    });

    testWidgets('the fade in never overshoots on its way up', (t) async {
      // The ramp walks the volume up in steps, and a step computed against the
      // old full-scale target would peak loud and settle quiet — the startling
      // part would survive the fix and only the sustained level would drop.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.volumes, isNotEmpty);
      for (final v in player.volumes) {
        expect(v, lessThanOrEqualTo(FeedMusicController.playbackVolume),
            reason: 'the ramp passed through $v on the way to its target');
      }
    });
  });

  group('mute', () {
    testWidgets('muting silences without stopping the track', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      expect(player.volume, FeedMusicController.playbackVolume);

      await music.setMuted(true);

      expect(player.volume, 0);
      // The distinction that makes unmuting land where the sound would have
      // been rather than restarting it.
      expect(player.isPlaying, isTrue);
      expect(music.nowPlaying.value, isNotNull,
          reason: 'the pill stays, showing the muted icon');
    });

    testWidgets('mute carries to the next card', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      await music.setMuted(true);

      music.claim(#cardB, 'event-2', [track('b')]);
      await settle(t);

      expect(player.volume, 0, reason: 'a muted feed stays muted');
      expect(player.isPlaying, isTrue);
    });

    testWidgets('the choice is handed to storage once per change', (t) async {
      final player = FakePlayer();
      final persisted = <bool>[];
      final music = build(player, persisted: persisted);
      addTearDown(music.dispose);

      await music.toggleMute();
      await music.toggleMute();
      // Already unmuted — nothing changed, so nothing is written.
      await music.setMuted(false);

      expect(persisted, [true, false]);
    });

    testWidgets('a restored preference applies to the first card', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.restoreMuted(true);
      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(music.muted.value, isTrue);
      expect(player.volume, 0);
    });
  });

  group('multi-track soundtracks', () {
    testWidgets('the whole selection is queued in the creator\'s order',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b'), track('c')]);
      await settle(t);

      expect(player.loads.single, [
        'https://cdn.test/a.mp3',
        'https://cdn.test/b.mp3',
        'https://cdn.test/c.mp3',
      ]);
      expect(music.nowPlaying.value?.track.id, 'a');
    });

    testWidgets('the pill follows the queue as it advances', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b')]);
      await settle(t);
      expect(music.nowPlaying.value?.track.id, 'a');

      player.emitIndex(1);
      await t.pumpAndSettle();

      expect(music.nowPlaying.value?.track.id, 'b');
    });

    testWidgets('a track with no stream URL is dropped, not queued',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [
        const MusicTrack(id: 'x', title: 'T', artist: 'A', streamUrl: ''),
        track('b'),
      ]);
      await settle(t);

      expect(player.loads.single, ['https://cdn.test/b.mp3']);
    });
  });

  group('failure', () {
    testWidgets('an unplayable soundtrack leaves the card quiet, not broken',
        (t) async {
      final player = FakePlayer()..loadError = StateError('404');
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.isPlaying, isFalse);
      // No pill: music is decoration, and there is nothing the viewer asked
      // for or could act on.
      expect(music.nowPlaying.value, isNull);
    });

    testWidgets('a later card still plays after an earlier one failed',
        (t) async {
      final player = FakePlayer()..loadError = StateError('404');
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      player.loadError = null;
      music.claim(#cardB, 'event-2', [track('b')]);
      await settle(t);

      expect(player.isPlaying, isTrue);
      expect(music.nowPlaying.value?.eventId, 'event-2');
    });

    testWidgets('a platform error clears the pill rather than lighting a lie',
        (t) async {
      // A source that loads and then fails to decode reports on the player's
      // error stream, after the pill is already lit — a lit pill over a
      // silent card claims something the card is not doing. (A source that
      // fails to *load* now throws from `load` itself, since it preloads;
      // that path is the test above.)
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      expect(music.nowPlaying.value, isNotNull);

      player.emitError(StateError('ExoPlaybackException'));
      await settle(t);

      expect(music.nowPlaying.value, isNull);
    });

    testWidgets('an error on the index stream does not escape the zone',
        (t) async {
      // A `listen` without `onError` lets a stream error become an unhandled
      // async error — fatal in debug, silent in release. Either way the
      // failure never reaches whoever has to fix it.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      player.emitIndexError(StateError('source error'));
      await settle(t);

      // Reaching here at all is the assertion: an unhandled error would have
      // failed this test.
      expect(music.nowPlaying.value, isNull);
    });
  });

  group('app lifecycle', () {
    testWidgets('backgrounding stops the sound and returning resumes it',
        (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);
      expect(player.isPlaying, isTrue);

      music.didChangeAppLifecycleState(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(player.isPlaying, isFalse);

      music.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(player.isPlaying, isTrue,
          reason: 'the card is still on screen — it should still be playing');
    });

    testWidgets('a transient inactive state is ignored', (t) async {
      // Control centre, a permission sheet. Cutting the music for these and
      // not restoring it reads as a bug.
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      music.didChangeAppLifecycleState(AppLifecycleState.inactive);
      await t.pumpAndSettle();

      expect(player.isPlaying, isTrue);
    });

    testWidgets('nothing starts while the app is backgrounded', (t) async {
      final player = FakePlayer();
      final music = build(player);
      addTearDown(music.dispose);

      music.didChangeAppLifecycleState(AppLifecycleState.paused);
      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.isPlaying, isFalse);
    });
  });

  group('paying for audio', () {
    // Audiomack bills per request, and the feed is the one path that would
    // otherwise generate them without limit: every card scrolled into view asks
    // for its soundtrack. What keeps that bounded is the device cache — a track
    // heard once plays from disk afterwards.
    //
    // The controller's part is small but load-bearing: ask the resolver once
    // per track and hand the player what comes back, so a cache hit genuinely
    // avoids the network rather than merely sitting behind one.

    testWidgets('the player is given what the resolver returned, not the URL',
        (t) async {
      final player = FakePlayer();
      final asked = <String>[];
      final music = build(
        player,
        resolveSource: (url) async {
          asked.add(url);
          return '/cache/${asked.length}.mp3';
        },
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b')]);
      await settle(t);

      expect(asked, ['https://cdn.test/a.mp3', 'https://cdn.test/b.mp3'],
          reason: 'one resolution per track');
      // Local paths, not the network URLs. This is the whole point: handing the
      // player the URL would resolve upstream on every play.
      expect(player.loads.single, ['/cache/1.mp3', '/cache/2.mp3']);
    });

    testWidgets('a track the cache misses falls back to its URL', (t) async {
      // The cache is an optimisation, not a gatekeeper. A track it cannot
      // provide is fetched over the network exactly as it was before any
      // caching existed.
      final player = FakePlayer();
      final music = build(
        player,
        resolveSource: (url) async => url.contains('/b.mp3') ? null : '/disk/b',
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b'), track('c')]);
      await settle(t);

      expect(player.loads.single, [
        '/disk/b',
        'https://cdn.test/b.mp3', // the miss, played from its URL
        '/disk/b',
      ]);
      expect(player.isPlaying, isTrue);
    });

    testWidgets('a cache that cannot store anything still plays', (t) async {
      // The regression this group exists for. The first version dropped every
      // track the cache missed, so a resolver that always fails — which is web,
      // where flutter_cache_manager has no storage — published no pill and no
      // sound. A failure to *save a request* must never become a failure to
      // play.
      final player = FakePlayer();
      final music = build(player, resolveSource: (_) async => null);
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b')]);
      await settle(t);

      expect(player.loads.single,
          ['https://cdn.test/a.mp3', 'https://cdn.test/b.mp3']);
      expect(player.isPlaying, isTrue);
      expect(music.nowPlaying.value?.eventId, 'event-1',
          reason: 'the pill must light even when nothing could be cached');
    });

    testWidgets('sound starts before the download finishes', (t) async {
      // The requirement in one test: a track this phone has never met must not
      // make anybody wait for half a megabyte before the first note.
      //
      // The resolver stands in for a cold cache — it reports "not held" at once
      // and leaves a download running behind it — and playback has to be under
      // way while that download is still in flight.
      final player = FakePlayer();
      final downloadFinished = Completer<void>();
      var downloadsStarted = 0;

      final music = build(
        player,
        resolveSource: (url) async {
          downloadsStarted++;
          // Kept deliberately unawaited, exactly as the real one does.
          unawaited(downloadFinished.future);
          return null; // not on disk — the caller streams it
        },
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.isPlaying, isTrue,
          reason: 'playback waited for the download');
      expect(player.loads.single, ['https://cdn.test/a.mp3'],
          reason: 'a cold track must stream from its URL');
      expect(downloadsStarted, 1, reason: 'the cache should still be warmed');
      expect(downloadFinished.isCompleted, isFalse,
          reason: 'the download is still running — and nothing waited for it');

      downloadFinished.complete();
    });

    testWidgets('a track already on disk plays from the file', (t) async {
      // The other half: once it is held, nothing touches the network.
      final player = FakePlayer();
      final music = build(
        player,
        resolveSource: (url) async => 'file:///cache/a.m4a',
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.loads.single, ['file:///cache/a.m4a']);
      expect(player.isPlaying, isTrue);
    });

    testWidgets('a card swiped away mid-download does not play over its successor',
        (t) async {
      // Downloading is slower than a thumb, so the generation check has to hold
      // across the resolve and not only across the load.
      final player = FakePlayer();
      final gate = Completer<void>();
      final music = build(
        player,
        resolveSource: (url) async {
          if (url.contains('/slow.mp3')) await gate.future;
          return url;
        },
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('slow')]);
      await t.pump(_settle);

      // The thumb moves on before the download finishes.
      music.claim(#cardB, 'event-2', [track('fast')]);
      await settle(t);

      gate.complete();
      await t.pumpAndSettle();

      expect(player.loads.map((l) => l.single), ['https://cdn.test/fast.mp3'],
          reason: 'the abandoned card loaded over its successor');
    });
  });
}

// ── Publishing during build ───────────────────────────────────────────────────

void _buildPhaseTests() {
  testWidgets('claiming during build does not crash the frame', (t) async {
    // The crash that shipped. Cards call claim/release from
    // didChangeDependencies, which runs *during* build, and the controller
    // assigned nowPlaying.value there — notifying every ValueListenableBuilder
    // on the pill synchronously, each of which called setState mid-build:
    //
    //   setState() or markNeedsBuild() called during build.
    //   The widget on which setState() was called was:
    //     ValueListenableBuilder<FeedMusicNowPlaying?>
    //
    // The card being built when it fired then failed to lay out.
    final player = FakePlayer();
    final music = build(player);
    addTearDown(music.dispose);

    // Something is already playing, so the claim below genuinely *changes*
    // nowPlaying. Without this the test is vacuous: ValueNotifier skips
    // notifying when the value is unchanged, so claiming into an already-null
    // pill never reaches the listener that used to blow up.
    music.claim(#cardA, 'event-1', [track('a')]);
    await settle(t);
    expect(music.nowPlaying.value, isNotNull);

    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<FeedMusicNowPlaying?>(
          valueListenable: music.nowPlaying,
          builder: (_, now, __) => _ClaimOnDependencies(
            onDependencies: () =>
                music.claim(#cardB, 'event-2', [track('b')]),
            label: now?.track.title ?? 'nothing',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
  });

  testWidgets('releasing during build does not crash the frame', (t) async {
    // The exact stack from the report: release() → nowPlaying.value = null.
    final player = FakePlayer();
    final music = build(player);
    addTearDown(music.dispose);

    music.claim(#cardA, 'event-1', [track('a')]);
    await settle(t);

    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<FeedMusicNowPlaying?>(
          valueListenable: music.nowPlaying,
          builder: (_, now, __) => _ClaimOnDependencies(
            onDependencies: () => music.release(#cardA),
            label: now?.track.title ?? 'nothing',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
  });

  testWidgets('the pill still updates, just after the frame', (t) async {
    // Deferring must not mean dropping: whoever draws the pill has to end up
    // with the right value.
    final player = FakePlayer();
    final music = build(player);
    addTearDown(music.dispose);

    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<FeedMusicNowPlaying?>(
          valueListenable: music.nowPlaying,
          builder: (_, now, __) => _ClaimOnDependencies(
            onDependencies: () =>
                music.claim(#cardA, 'event-1', [track('a')]),
            label: now?.track.title ?? 'nothing',
          ),
        ),
      ),
    );
    await settle(t);
    await t.pumpAndSettle();

    expect(music.nowPlaying.value?.eventId, 'event-1');
    expect(find.text('Track a'), findsOneWidget);
  });
}

/// Calls back from didChangeDependencies — where the real cards claim and
/// release, and the phase in which the notifier used to explode.
class _ClaimOnDependencies extends StatefulWidget {
  const _ClaimOnDependencies({
    required this.onDependencies,
    required this.label,
  });

  final VoidCallback onDependencies;
  final String label;

  @override
  State<_ClaimOnDependencies> createState() => _ClaimOnDependenciesState();
}

class _ClaimOnDependenciesState extends State<_ClaimOnDependencies> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.onDependencies();
  }

  @override
  Widget build(BuildContext context) => Text(widget.label);
}

/// Getting the card below's soundtrack onto the disk before it is reached.
///
/// **The bug.** A cache hit plays from a local file and starts at once; a miss
/// returns the track's own URL, which redirects to a signed provider link — so
/// the first encounter with a track costs a settle, a load, a redirect and a
/// buffer before a single note. Images were warmed fourteen cards ahead and
/// audio was not warmed at all, and that asymmetry is what "the music plays
/// late" was.
///
/// **The constraint.** Audiomack bills per request, and the settle delay exists
/// so a flick through fifteen cards costs one load rather than fifteen. A
/// prefetch that fires on every card change would undo exactly that, so these
/// pin *when* it fires as carefully as whether it does.
void _prefetchTests() {
  group('warming the next card\'s soundtrack', () {
    testWidgets('fetches it once this card is playing', (t) async {
      final player = FakePlayer();
      final warmed = <String>[];
      final music = build(player, warmSource: (url) async => warmed.add(url));
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      music.prefetchNext([track('b')]);
      await settle(t);

      expect(warmed, contains('https://cdn.test/b.mp3'),
          reason: 'the next card\'s track should be on disk before arrival');
    });

    testWidgets('nothing is downloaded before the first note', (t) async {
      // **The fix.** A cold track used to start its own full-speed download
      // the instant the cache missed, while the player was separately trying
      // to stream the very same bytes — two transfers racing for one
      // connection at exactly the moment that decides whether the card feels
      // instant, and a four-track soundtrack made it five.
      //
      // The download still happens, but only once there is sound to cover it.
      final player = FakePlayer();
      final warmed = <String>[];
      final music = build(
        player,
        // A cold cache: nothing on disk, so every track streams.
        resolveSource: (_) async => null,
        warmSource: (url) async => warmed.add(url),
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a'), track('b')]);

      // Before the settle timer: the card is in focus, nothing has loaded.
      expect(warmed, isEmpty,
          reason: 'a download before the load is a download racing it');

      await settle(t);

      expect(player.isPlaying, isTrue);
      expect(warmed, containsAll(<String>[
        'https://cdn.test/a.mp3',
        'https://cdn.test/b.mp3',
      ]), reason: 'and afterwards it is kept, so a second visit is instant');
    });

    testWidgets('a track already on disk is not fetched again', (t) async {
      // The whole reason the warm is a lookup-then-fetch rather than a
      // download: re-paying a billed request for audio this device already
      // holds, on every card advance, is the cost the cache exists to avoid.
      final player = FakePlayer();
      final warmed = <String>[];
      final music = build(
        player,
        resolveSource: (url) async => 'file:///cache/${url.hashCode}.m4a',
        warmSource: (url) async => warmed.add(url),
      );
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      await settle(t);

      expect(player.isPlaying, isTrue);
      expect(warmed, isEmpty,
          reason: 'it played from the file — there was nothing to fetch');
    });

    testWidgets('a flick warms nothing, because nothing ever settles',
        (t) async {
      // The billing guarantee. Fifteen cards passed through without stopping
      // must cost what one card costs — the prefetch rides the same settle
      // timer the load does, so a card that never plays never warms.
      final player = FakePlayer();
      final asked = <String>[];
      final music = build(player, warmSource: (url) async => asked.add(url));
      addTearDown(music.dispose);

      for (var i = 0; i < 15; i++) {
        music.claim(Object(), 'event-$i', [track('t$i')]);
        music.prefetchNext([track('n$i')]);
      }

      expect(asked, isEmpty, reason: 'no card settled, so nothing was fetched');

      // The fifteenth claim left a settle timer pending — which is the point,
      // it is the load that never happened. Cancelled so the test ends clean.
      music.endSession();
      await t.pumpAndSettle();
    });

    testWidgets('an event with no soundtrack warms nothing after it',
        (t) async {
      final player = FakePlayer();
      final warmed = <String>[];
      final music = build(player, warmSource: (url) async => warmed.add(url));
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      music.prefetchNext(const []);
      await settle(t);

      // The playing card's own track is warmed — it is being streamed, and
      // putting it on disk is what makes coming back to it instant — and
      // nothing follows it.
      expect(warmed, ['https://cdn.test/a.mp3']);
    });

    testWidgets('only the first track of a multi-track next card', (t) async {
      // The later entries are minutes of listening away — far longer than it
      // takes to fetch one once that card is the one playing.
      final player = FakePlayer();
      final asked = <String>[];
      final music = build(player, warmSource: (url) async => asked.add(url));
      addTearDown(music.dispose);

      music.claim(#cardA, 'event-1', [track('a')]);
      music.prefetchNext([track('b'), track('c'), track('d')]);
      await settle(t);

      expect(asked, contains('https://cdn.test/b.mp3'));
      expect(asked, isNot(contains('https://cdn.test/c.mp3')));
      expect(asked, isNot(contains('https://cdn.test/d.mp3')));
    });
  });
}
