import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:jperg_app/core/cache/platform_http_client.dart';

/// The disk cache the feed's music is played from.
///
/// Audiomack bills per API request, and the feed is the one place that would
/// otherwise generate them without limit: every card that scrolls into view
/// asks for its soundtrack, and each ask is a signed-URL resolution upstream.
/// A viewer scrolling fifty scored events is fifty billed calls, every session,
/// for audio they may have heard four times already — the same handful of
/// popular tracks recur across events, because photographers pick from a
/// picker rather than the whole catalogue.
///
/// So the audio is kept on the device. A track heard once is played from disk
/// afterwards, and the upstream call happens only the first time a given phone
/// meets a given track. Audiomack have confirmed this is acceptable.
///
/// **Cached by our own URL, not theirs.** `Event.music` stores
/// `/api/music/{id}/stream`, which never changes; the signed link it redirects
/// to lasts about ten seconds. Keying on the stable URL is what makes a hit
/// possible at all — the URL actually carrying the bytes is different every
/// time and would never match twice.
///
/// The numbers, and why:
///
///  * **200 tracks.** A 30-second preview is roughly 300–500 KB, so this is
///    ~80 MB at worst. It lives in the OS cache directory, which the system
///    reclaims under storage pressure. LRU eviction means what survives is
///    what actually recurs, and the working set is likely far smaller than the
///    cap.
///  * **20 days.** Long enough that a returning viewer keeps their library
///    across a fortnight of use; short enough that a withdrawn track cannot
///    play on indefinitely.
class JpergMusicCache {
  const JpergMusicCache._();

  static const _key = 'jpergMusicCache';

  /// Held rather than inlined, so the index choice can be asserted — see
  /// [JpergImageCache.config].
  static final Config config = Config(
    _key,
    stalePeriod: const Duration(days: 20),
    maxNrOfCacheObjects: 200,
    // In memory rather than in sqflite, for the same reason the image cache
    // is — see `JpergImageCache`, which has the measurements. It matters
    // here too and not only there: a lookup happens for every scored card
    // that scrolls into view, so this shares the platform channel with the
    // image cache at exactly the moment the channel is busiest. At 200
    // objects the whole index is a ~60 KB file.
    repo: JsonCacheInfoRepository(databaseName: _key),
    fileService: _MusicFileService(),
  );

  static final CacheManager instance = CacheManager(config);
}

/// Downloads audio and tells the cache to keep it, whatever the origin said.
///
/// This override is the difference between the cache working and silently
/// doing nothing. `flutter_cache_manager`'s default service reads
/// `Cache-Control` off the response to decide how long a file is valid — and
/// what answers here is a signed link that expires in about ten seconds, so it
/// will very reasonably say `no-cache` or a max-age of seconds. Honouring that
/// would re-download the audio on every single play and we would have built an
/// elaborate no-op.
///
/// The distinction the headers cannot express is the one that matters: the
/// *URL* is short-lived, the *audio* is not. A track's bytes are the same
/// today as in a fortnight. So the response headers are ignored and the
/// lifetime from [JpergMusicCache]'s config is applied instead.
class _MusicFileService extends HttpFileService {
  /// Over the platform's HTTP stack, like the images — see
  /// [PlatformHttpClient]. Audio is the other thing this app streams while
  /// somebody is scrolling, and a stalled TCP stream is a track that never
  /// starts.
  _MusicFileService() : super(httpClient: PlatformHttpClient.instance);

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final response = await super.get(url, headers: headers);
    return _KeepFor(response, const Duration(days: 20));
  }
}

/// Wraps a response and rewrites only its expiry.
class _KeepFor implements FileServiceResponse {
  _KeepFor(this._inner, this._keep);

  final FileServiceResponse _inner;
  final Duration _keep;

  @override
  DateTime get validTill => DateTime.now().add(_keep);

  // Everything else is the real response. `eTag` is passed through so a
  // revalidation after the file *does* expire can still come back 304 and cost
  // nothing but a round trip.
  @override
  int get statusCode => _inner.statusCode;

  @override
  Stream<List<int>> get content => _inner.content;

  @override
  int? get contentLength => _inner.contentLength;

  @override
  String? get eTag => _inner.eTag;

  @override
  String get fileExtension {
    // Delegated, deliberately. An earlier version forced `.mp3` whenever this
    // came back empty, which would have named AAC data as MP3 — Audiomack
    // serves `audio/mp4` as well as `audio/mpeg`. The package already derives
    // this from the Content-Type header, which is the right answer for both.
    return _inner.fileExtension;
  }
}

/// URLs being fetched right now, so a card revisited mid-download does not
/// start a second fetch of the same track.
final Set<String> _warming = <String>{};

/// The track's audio **only if it is already on this device**.
///
/// Never downloads. That is the whole point: the caller uses this to decide
/// between playing a local file and streaming, and a version that fetched on
/// a miss would make that decision by doing the very thing it is deciding
/// about.
Future<File?> cachedAudioFileIfPresent(String streamUrl) async {
  if (streamUrl.isEmpty) return null;
  try {
    final info = await JpergMusicCache.instance.getFileFromCache(streamUrl);
    return info?.file;
  } catch (e) {
    debugPrint('[music] could not read the audio cache: $e');
    return null;
  }
}

/// Fetch this track into the cache for next time, without making anyone wait.
///
/// Fire and forget, and deliberately not awaited by playback. A preview is
/// roughly half a megabyte; downloading it before the first note means the
/// card sits silent for as long as that takes on a slow connection, which is
/// the opposite of what the cache is for. The network copy plays immediately
/// while this runs, and every later encounter with the track comes off the
/// disk.
Future<void> warmAudioCache(String streamUrl) async {
  if (streamUrl.isEmpty) return;
  if (!_warming.add(streamUrl)) return;
  try {
    await JpergMusicCache.instance.downloadFile(streamUrl);
  } catch (e) {
    // Nothing is waiting on this. The track played from the network, and the
    // next encounter will simply try again.
    debugPrint('[music] could not cache $streamUrl: $e');
  } finally {
    _warming.remove(streamUrl);
  }
}

// ── Warming a page of soundtracks as it lands ───────────────────────────────

/// How many of a landing page's soundtracks are put on the disk up front.
///
/// Three. The card the feed opens on, plus the two a swipe can reach while the
/// first is being looked at.
///
/// Images are warmed fourteen cards deep and that depth is affordable because
/// a capped feed rung is ~204 KB. A preview track is ~300–500 KB and each miss
/// is a billed resolution upstream, so the audio runway is shallow on purpose
/// — see [JpergMusicCache]. Three is also all the depth the complaint needed:
/// what was late was the card in front of the reader, not the tenth one down.
const int kSoundtrackWarmAhead = 3;

/// How long the first warm-up of an idle burst holds back.
///
/// A soundtrack warm-up starts at the same moment as the photograph on the
/// card it belongs to — that is the whole point of starting it when the page
/// lands — and `dart:io`'s HTTP/1.1 client cannot multiplex, so the two open
/// separate sockets and compete. Half a megabyte of audio winning that race
/// against 204 KB of photograph would trade a late soundtrack for a late
/// picture, which is the worse of the two.
///
/// So the picture gets a head start. 400 ms is comfortably past a feed rung
/// off a warm edge (~0.15 s, measured — see `feed_prefetch.dart`) and still
/// far inside the time a card takes to settle and ask for sound.
///
/// Only the *first* fetch of a burst waits. Once audio is on the wire the head
/// start has been served, so the rest chain straight on.
const Duration _soundtrackHeadStart = Duration(milliseconds: 400);

/// What is waiting to be fetched. Replaced wholesale rather than appended to —
/// see [warmSoundtracksAhead].
var _soundtrackQueue = <String>[];
Timer? _soundtrackTimer;
var _soundtrackActive = false;

/// Put the soundtracks a feed is about to reach onto the disk.
///
/// **Newest intent wins.** Each call *replaces* what was queued instead of
/// adding to it, which is what makes this safe to call on every page a thumb
/// flies past: a flick through fifteen cards supersedes its own warm-ups
/// fourteen times and costs the one fetch in flight plus the three where it
/// lands, not fifteen. Appending would have turned the one path that generates
/// billed upstream resolutions into exactly the unbounded one
/// [JpergMusicCache] exists to prevent.
///
/// Fire and forget, one at a time, and silent on failure: a warm-up that does
/// not finish leaves the card to stream on arrival, exactly as it did before
/// any of this existed.
///
/// An empty [streamUrls] is a no-op rather than a clear. A page with no scored
/// events says nothing about where the reader is heading, and dropping a
/// pending warm-up on account of it would un-warm the card below for no
/// reason.
void warmSoundtracksAhead(
  Iterable<String> streamUrls, {
  int ahead = kSoundtrackWarmAhead,
}) {
  final targets = <String>[];
  for (final url in streamUrls) {
    if (url.isEmpty || targets.contains(url)) continue;
    // Already on the wire — through here or through [warmAudioCache] — so
    // queueing it would be a second transfer of the same bytes.
    if (_warming.contains(url)) continue;
    targets.add(url);
    if (targets.length >= ahead) break;
  }
  if (targets.isEmpty) return;

  _soundtrackQueue = targets;
  if (_soundtrackActive || _soundtrackTimer != null) return;
  _soundtrackTimer = Timer(_soundtrackHeadStart, () {
    _soundtrackTimer = null;
    _pumpSoundtracks();
  });
}

void _pumpSoundtracks() {
  if (_soundtrackActive || _soundtrackQueue.isEmpty) return;
  final url = _soundtrackQueue.removeAt(0);
  _soundtrackActive = true;
  unawaited(_warmOneSoundtrack(url));
}

Future<void> _warmOneSoundtrack(String url) async {
  try {
    // Look before fetching. `downloadFile` goes to the network whatever is on
    // disk, so without this the recurring popular tracks — the ones the cache
    // exists for — would be re-fetched, and re-billed, on every page.
    if (await cachedAudioFileIfPresent(url) == null) {
      await warmAudioCache(url);
    }
  } catch (_) {
    // See warmAudioCache: nothing waited on this.
  } finally {
    _soundtrackActive = false;
    // Straight on — the head start above is spent once audio is on the wire.
    _pumpSoundtracks();
  }
}

/// What is queued but not yet started, for tests.
///
/// The head start means a test can assert on what a burst *will* fetch without
/// a disk or a network — which is the half of this worth pinning, since the
/// fetch itself wants both.
@visibleForTesting
List<String> get pendingSoundtrackWarmups =>
    List<String>.unmodifiable(_soundtrackQueue);

/// Forget what is queued, for tests — the queue is process-wide state.
@visibleForTesting
void resetSoundtrackWarmQueue() {
  _soundtrackTimer?.cancel();
  _soundtrackTimer = null;
  _soundtrackQueue = <String>[];
  _soundtrackActive = false;
  _warming.clear();
}
