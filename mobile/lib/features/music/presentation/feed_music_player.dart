import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// The audio engine, reduced to what the feed actually asks of it.
///
/// Two reasons this is an interface rather than a bare [AudioPlayer]:
///
/// * [FeedMusicController] holds every playback rule worth testing — focus,
///   video slides, mute, lifecycle — and none of them should need a platform
///   channel to exercise. A fake implementing this plays a whole feed in a
///   widget test.
/// * It is the second thing that would change if the audio package ever did,
///   and it keeps that change out of the controller.
abstract class FeedMusicPlayer {
  /// Queue [urls] and make the first one current, without starting playback.
  ///
  /// The list is a soundtrack in the order the photographer chose. Playing
  /// past the end returns to the start — a card held long enough to exhaust
  /// the queue keeps playing rather than falling silent.
  Future<void> load(List<String> urls);

  /// Start playing, and return once playback has **started**.
  ///
  /// Spelled out because the obvious implementation gets it wrong.
  /// `just_audio`'s own `play()` resolves when playback *finishes* — "completes
  /// when the playback completes or is paused or stopped" — and this feed
  /// loops forever, so awaiting that is awaiting something that never happens.
  /// Everything after the await becomes unreachable, including the fade that
  /// takes the volume off zero, and the feed plays perfect silence with no
  /// error anywhere. See [JustAudioFeedMusicPlayer.play].
  Future<void> play();

  Future<void> pause();

  /// 0.0 to 1.0. Set directly rather than ramped — [FeedMusicController] owns
  /// the fade, because it is the thing that knows what a fade is for.
  Future<void> setVolume(double volume);

  /// How far into the current queue entry playback has got.
  ///
  /// Read at the moment a card gives the player up, so the same card can be
  /// put back where it was rather than started again. Zero before anything is
  /// queued.
  Duration get position;

  /// Resume point: entry [index] of the last [load], [position] into it.
  Future<void> seek(Duration position, {int index});

  /// Which entry of the last [load] is playing, so a pill can name it. Null
  /// before anything is queued.
  Stream<int?> get currentIndexStream;

  /// Whatever the platform said when it could not play something.
  ///
  /// Music is decoration and none of this is shown to a viewer, but a failure
  /// that reports nothing anywhere is a failure nobody can fix — and audio is
  /// exactly where the two platforms diverge, so "it works on one of them" is
  /// a report that needs the other one's error to go anywhere.
  Stream<Object> get errorStream;

  Future<void> dispose();
}

/// [FeedMusicPlayer] on top of `just_audio`.
class JustAudioFeedMusicPlayer implements FeedMusicPlayer {
  JustAudioFeedMusicPlayer({AudioPlayer? player})
      : _player = player ?? AudioPlayer();

  final AudioPlayer _player;

  /// What is currently queued, so re-claiming the same event does not tear
  /// down and re-buffer audio that is already loaded and playing.
  List<String>? _loaded;

  @override
  Stream<int?> get currentIndexStream => _player.currentIndexStream;

  /// A source string as a URI the platform players will accept.
  ///
  /// `Uri.parse` on a bare filesystem path — `/var/mobile/…`, which is what a
  /// disk cache hands back — produces a URI with no scheme, and AVPlayer
  /// answers that with `-1002 unsupported URL`. Callers are expected to pass a
  /// proper `file://` URI, but this is the one place that turns a string into
  /// a URI, so it is also the right place to stop a scheme-less one reaching
  /// the platform at all.
  static Uri _toUri(String source) {
    final uri = Uri.parse(source);
    return uri.hasScheme ? uri : Uri.file(source);
  }

  @override
  Future<void> load(List<String> urls) async {
    if (_loaded != null && listEquals(_loaded, urls)) return;

    // LoopMode.all over the whole queue: with one track it repeats that track,
    // with several it cycles them. Either way the card never goes quiet on its
    // own — which matters more than usual here, because the stand-in provider
    // serves 30-second previews and almost every card outlives one.
    //
    // Not awaited: it is a property, the source below does not depend on it,
    // and awaiting it put a platform round trip in front of every card.
    unawaited(_player.setLoopMode(LoopMode.all));

    // **Preloading, and deliberately not waited for.**
    //
    // `setAudioSource` with `preload: true` resolves when the platform has
    // loaded and *prepared* the source — it returns the track's duration,
    // which it cannot know before fetching enough of the file to read it. So
    // awaiting it does the opposite of what preloading is for: the whole
    // network chain lands in front of the seek, the fade and `play()`, with
    // the card on screen and silent the entire time. That is the delay this
    // was meant to remove, moved rather than removed.
    //
    // `play()` on a source still preparing is not an error on either
    // platform — both queue it and begin the moment the buffer allows — so
    // letting the two overlap is what makes the first note arrive as early
    // as the bytes permit.
    //
    // The failure still has to land somewhere, which is what the catch is
    // for: without it an unplayable URL becomes an unhandled async error
    // rather than a card that is quietly silent.
    unawaited(_player
        .setAudioSource(
          ConcatenatingAudioSource(
            children: [
              for (final url in urls) AudioSource.uri(_toUri(url)),
            ],
          ),
          preload: true,
        )
        .catchError((Object error) {
      debugPrint('[Music] source failed to load: $error');
      // Clearing this is what keeps one failure from becoming permanent:
      // the guard at the top of this method is keyed on it, so a soundtrack
      // left recorded as loaded on a player that rejected it would never be
      // attempted again.
      _loaded = null;
      return null;
    }));

    // Recorded now, because the guard at the top of this method has to stop
    // a second card loading the same soundtrack over the first — and that
    // race is live precisely because the load is no longer awaited.
    //
    // A failure clears it, in the catch above. The version that set this
    // *after* a successful await turned one failure into a permanent one:
    // the throw left `_loaded` holding urls the player had never accepted,
    // so every later attempt matched the guard and returned immediately, on
    // a player with no source at all.
    _loaded = List.unmodifiable(urls);
  }

  @override
  Future<void> play() async {
    // Deliberately not awaited. `AudioPlayer.play()` resolves when playback
    // completes, is paused, or is stopped — and this player loops with
    // LoopMode.all, so none of those ever happens. Awaiting it stranded the
    // caller forever: the controller sets the volume to zero before playing so
    // it can fade in afterwards, and the fade sat on the far side of an await
    // that never returned. The feed played, at volume zero, with no error to
    // show for it.
    //
    // Playback is already under way when this returns — `play()` flips the
    // player's `playing` state and sends the platform request before it starts
    // waiting on the completion future, so the interface's contract holds.
    unawaited(_player.play().catchError((Object error) {
      // The only place a start failure can surface now. Music is decoration on
      // a feed, so this is a log and nothing more.
      debugPrint('[Music] playback failed: $error');
    }));
  }

  @override
  Stream<Object> get errorStream => _player.playbackEventStream.transform(
        // `playbackEventStream` is where just_audio reports a source that
        // would not load or decode — a bad URL, a refused redirect, an
        // unsupported codec. Now that the source preloads, `setAudioSource`
        // can throw for the same reasons; [load] lets that through to the
        // controller, which already treats a failed load as "no pill and no
        // sound". This stays the place a failure *after* loading surfaces.
        //
        // The transform turns those errors into ordinary values and drops the
        // events themselves. Both halves matter: an error on a stream nobody
        // handles becomes an unhandled async error, which takes out the zone
        // in debug and vanishes in release — which is exactly how a
        // platform-specific playback failure ends up with nothing anywhere
        // saying what went wrong.
        StreamTransformer<PlaybackEvent, Object>.fromHandlers(
          handleData: (_, __) {},
          handleError: (error, _, sink) => sink.add(error),
        ),
      );

  @override
  Future<void> pause() => _player.pause();

  @override
  Duration get position => _player.position;

  @override
  Future<void> seek(Duration position, {int index = 0}) async {
    // Same reasoning as `setVolume`: a seek is issued while a card is settling,
    // and the source underneath it may have failed and torn its platform player
    // down in the meantime. Landing at the wrong point is a worse outcome than
    // the alternative only if the alternative is a crash — it is not, so this
    // logs and plays from wherever the player already was.
    try {
      await _player.seek(position, index: index);
    } catch (error) {
      debugPrint('[Music] could not seek: $error');
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    // Swallowed and logged, like `play()` above, and for a sharper reason than
    // tidiness: the controller fades the volume on a timer, so these calls
    // outlive the thing they are talking to. When a source fails to load the
    // platform player is torn down, the next fade tick finds no method channel,
    // and the MissingPluginException lands as an *unhandled* async error —
    // which is fatal to the zone in debug. A feed that cannot play its music
    // must not take the app down over the volume of the silence.
    try {
      await _player.setVolume(volume);
    } catch (error) {
      debugPrint('[Music] could not set volume: $error');
    }
  }

  @override
  Future<void> dispose() async {
    _loaded = null;
    await _player.dispose();
  }
}
