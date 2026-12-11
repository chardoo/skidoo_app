import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/cache/jperg_music_cache.dart';
import 'package:jperg_app/features/music/domain/entities/music_track.dart';
import 'package:jperg_app/features/music/presentation/feed_music_warmup.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

MusicTrack track(String id, {String? streamUrl}) => MusicTrack(
      id: id,
      title: 'Track $id',
      artist: 'Someone',
      streamUrl: streamUrl ?? 'https://api.example/music/$id/stream',
    );

EventDiscovery event(String id, {List<MusicTrack> music = const []}) =>
    EventDiscovery(
      id: id,
      eventName: 'Event $id',
      photographerName: 'Ama',
      photographerId: 'p1',
      pictures: const [],
      music: music,
    );

void main() {
  setUp(resetSoundtrackWarmQueue);
  tearDown(resetSoundtrackWarmQueue);

  group('what a landing page warms', () {
    test('the first playable track of each event, in order', () {
      expect(
        soundtracksToWarm([
          event('a', music: [track('a1'), track('a2')]),
          event('b', music: [track('b1')]),
        ]),
        [
          'https://api.example/music/a1/stream',
          'https://api.example/music/b1/stream',
        ],
      );
    });

    test('an unscored event costs nothing from the runway', () {
      // Three tracks still come back, from four events, because the depth is
      // how many soundtracks are worth fetching — not how far down they were
      // found.
      final urls = soundtracksToWarm([
        event('a'),
        event('b', music: [track('b1')]),
        event('c', music: [track('c1')]),
        event('d', music: [track('d1')]),
      ]);
      expect(urls, hasLength(3));
      expect(urls.first, 'https://api.example/music/b1/stream');
    });

    test('a track with nowhere to stream from is skipped', () {
      expect(
        soundtracksToWarm([
          event('a', music: [track('a1', streamUrl: ''), track('a2')]),
        ]),
        ['https://api.example/music/a2/stream'],
      );
    });

    test('never deeper than the runway', () {
      expect(
        soundtracksToWarm([
          for (var i = 0; i < 10; i++) event('e$i', music: [track('t$i')]),
        ]),
        hasLength(kSoundtrackWarmAhead),
      );
    });

    test('the same track scoring two events is fetched once', () {
      final shared = track('shared');
      expect(
        soundtracksToWarm([
          event('a', music: [shared]),
          event('b', music: [shared]),
          event('c', music: [track('c1')]),
        ]),
        [
          'https://api.example/music/shared/stream',
          'https://api.example/music/c1/stream',
        ],
      );
    });
  });

  group('the queue', () {
    test('holds what a landing page asked for', () {
      warmFeedSoundtracks([event('a', music: [track('a1')])]);
      expect(pendingSoundtrackWarmups, ['https://api.example/music/a1/stream']);
    });

    test('newest intent wins — a flick does not accumulate fifteen fetches',
        () {
      // Fifteen cards flying past under a thumb. Each page change supersedes
      // the last, so what is left to fetch is where the flick landed and not
      // everything it passed on the way.
      for (var i = 0; i < 15; i++) {
        warmFeedSoundtracks([event('e$i', music: [track('t$i')])]);
      }
      expect(pendingSoundtrackWarmups, ['https://api.example/music/t14/stream']);
    });

    test('an empty page leaves a pending warm-up alone', () {
      warmFeedSoundtracks([event('a', music: [track('a1')])]);
      // A run of unscored cards says nothing about where the reader is
      // heading, and must not un-warm the card below.
      warmFeedSoundtracks([event('b'), event('c')]);
      expect(pendingSoundtrackWarmups, ['https://api.example/music/a1/stream']);
    });
  });
}
