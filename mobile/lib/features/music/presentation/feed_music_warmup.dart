/// Starting a feed's soundtracks the moment its page lands.
///
/// **Why the music was late.** Everything a card shows is prepared ahead of
/// being asked for — the opening frame of the next fourteen cards is fetched
/// and the next three decoded, all off the back of a page arriving (see
/// `feed_prefetch.dart`). Audio was the exception: nothing touched a
/// soundtrack until its own card was already on screen, and only then did it
/// cost a settle, a cache miss, a redirect through `/api/music/{id}/stream` to
/// a signed provider link, and a buffer before the first note. A second or
/// more, on the card the reader was looking at, every time.
///
/// So this is the audio half of the same idea: when a page of events lands,
/// the soundtracks at the top of it go onto the disk, and by the time a card
/// settles and asks for sound there is a local file to play.
///
/// **One function, never hand-written at a call site.** Three feeds land pages
/// — Home, Following and the guest Discovery pager — and each of them already
/// knows how to find the next *event* in its own list (Home interleaves ads
/// and requests, Following interleaves creator suggestions). None of them
/// should have to know what a soundtrack is, how deep to go, or that the depth
/// is a billing decision. They hand over events; the depth, the de-duplication
/// and the queue live in [warmSoundtracksAhead].
///
/// This deliberately does **not** go through `FeedMusicController`. That
/// controller is a lazy singleton because constructing it allocates a
/// platform-level audio decoder, and a launch that never reaches a scored
/// event should not pay for one — so a warm-up that touched it would create a
/// decoder on every cold start just to fetch a file.
library;

import 'package:jperg_app/core/cache/jperg_music_cache.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

/// Put the soundtracks of [events] on the disk, in the order given.
///
/// The first playable track of each event only. It is the one the card opens
/// on, and a multi-track soundtrack's later entries are minutes away — far
/// longer than fetching one takes once that card is the one playing, which is
/// when `FeedMusicController` warms the rest of it.
///
/// Call it with the events a swipe is actually heading for: the whole page as
/// it lands, and the events *below* the active card as the reader moves. Not
/// the active card itself once it is playing — the controller is streaming
/// that very URL, and a download racing it is two transfers competing for one
/// connection with the listener waiting on the loser.
void warmFeedSoundtracks(
  Iterable<EventDiscovery> events, {
  int ahead = kSoundtrackWarmAhead,
}) =>
    warmSoundtracksAhead(soundtracksToWarm(events, ahead: ahead), ahead: ahead);

/// Which URLs [warmFeedSoundtracks] would fetch, and in what order.
///
/// Split out and pure because this is where the mistakes are — the same stance
/// `feed_prefetch.dart` takes about its own arithmetic. The fetching itself
/// wants a real HTTP stack and a disk, and is tested by neither.
///
/// Deduplicated: the same track legitimately scores several events — creators
/// pick from a picker, not the whole catalogue — and warming it twice would be
/// one wasted request against a provider that bills per request.
List<String> soundtracksToWarm(
  Iterable<EventDiscovery> events, {
  int ahead = kSoundtrackWarmAhead,
}) {
  final urls = <String>[];
  for (final event in events) {
    for (final track in event.music) {
      if (!track.isPlayable) continue;
      if (!urls.contains(track.streamUrl)) urls.add(track.streamUrl);
      break;
    }
    // Counted in soundtracks, not in events: a run of unscored cards must not
    // use up the runway, because the depth is about how many tracks are worth
    // fetching, not how far down the list they were found.
    if (urls.length >= ahead) break;
  }
  return urls;
}
