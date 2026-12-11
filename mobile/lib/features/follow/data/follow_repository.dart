import 'dart:async';

import 'package:dio/dio.dart';
import 'package:jperg_app/core/cache/disk_cache.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:flutter/foundation.dart';
import 'package:jperg_app/api/dio_client_service.dart';
import 'package:jperg_app/models/event_discovery/event_discovery.dart';

const _tag = '[FollowRepository]';

class FollowStats {
  final int followers;
  final int following;
  const FollowStats({required this.followers, required this.following});

  factory FollowStats.fromJson(Map<String, dynamic> json) => FollowStats(
        followers: (json['followers'] as num?)?.toInt() ?? 0,
        following: (json['following'] as num?)?.toInt() ?? 0,
      );
}

/// A single account in a following/followers list.
/// [notify] is only present in the *following* list (the follower's own
/// per-account push setting); it is null for followers entries.
class FollowEntry {
  final String id;
  final String type; // "photographer" | "client"
  final String name;

  /// Their handle. A Following row prints this rather than the name — their
  /// name is for their own profile. Empty for an account that has none; see
  /// `core/identity/creator_label.dart`.
  final String username;

  final String? profileUrl;
  final bool? notify;
  final DateTime? followedAt;

  /// Whether this account carries the verified badge, so a following list
  /// draws the same tick beside the name that search and the profile do.
  final bool isVerified;

  /// Which kind of verification, and so which mark they wear.
  ///
  /// The category slug an admin assigned. Null is the plain tick — see
  /// `VerificationBadges`.
  final String? verificationCategory;

  const FollowEntry({
    required this.id,
    required this.type,
    required this.name,
    this.username = '',
    this.profileUrl,
    this.notify,
    this.followedAt,
    this.isVerified = false,
    this.verificationCategory,
  });

  bool get isPhotographer => type == 'photographer';

  FollowEntry copyWith({bool? notify}) => FollowEntry(
        id: id,
        type: type,
        name: name,
        username: username,
        profileUrl: profileUrl,
        notify: notify ?? this.notify,
        followedAt: followedAt,
        isVerified: isVerified,
      );

  factory FollowEntry.fromJson(Map<String, dynamic> json) {
    DateTime? parsedAt;
    final rawAt = json['followedAt'] ?? json['followed_at'];
    if (rawAt is String && rawAt.isNotEmpty) {
      parsedAt = DateTime.tryParse(rawAt)?.toLocal();
    }
    return FollowEntry(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      profileUrl: (json['profile_url'] as String?)?.isNotEmpty == true
          ? json['profile_url'] as String
          : null,
      notify: json['notify'] is bool ? json['notify'] as bool : null,
      followedAt: parsedAt,
      isVerified:
          json['verified_by_admin'] == true || json['verified'] == true,
      verificationCategory: json['verification']?.toString(),
    );
  }
}

/// A recommended-to-follow creator returned by
/// `GET /client/photographers/suggested`, best-match first.
/// [matchScore] is 0–1, or null when the recommender has no personalised
/// signal yet for this user (not an error — the endpoint still 200s).
class SuggestedPhotographer {
  final String id;
  final String name;
  final String contact;
  final String email;
  final int followerCount;
  final double? matchScore;
  final String? profileUrl;

  /// Whether this creator carries the verified badge. The endpoint has always
  /// sent `verified_by_admin`; the model simply dropped it, so the suggestion
  /// rows were the one creator list with no tick on them.
  final bool isVerified;

  /// Which kind of verification, and so which mark they wear.
  ///
  /// The category slug an admin assigned. Null is the plain tick — see
  /// `VerificationBadges`.
  final String? verificationCategory;

  /// What this creator shoots — "Events & Nature". Shown beside the follower
  /// count.
  ///
  /// The server builds it from the first two `specialties` joined with " & ",
  /// and sends null — never "" — for a creator with none, in which case the
  /// suggestion row reads as the follower count alone. Two is the cap on
  /// purpose: a third speciality pushes the follower count off the row.
  final String? category;

  const SuggestedPhotographer({
    required this.id,
    required this.name,
    required this.contact,
    required this.email,
    required this.followerCount,
    this.matchScore,
    this.profileUrl,
    this.category,
    this.isVerified = false,
    this.verificationCategory,
  });

  /// The creator's category line, in the order the payload is worth reading.
  ///
  /// `category` is the server-built line and wins outright. The rest is for
  /// deploys that predate it: the **arrays** come next, because `specialties`
  /// carries the same two-speciality line this joins itself, whereas the
  /// singular `specialty` is only ever the first one — reading it earlier
  /// would settle for "Events" while "Events & Nature" was sitting in the
  /// same payload.
  static String? _categoryOf(Map<String, dynamic> json) {
    final category = json['category'];
    if (category is String && category.trim().isNotEmpty) {
      return category.trim();
    }

    for (final key in const [
      'specialties',
      'categories',
      'tags',
      'specializations',
    ]) {
      final value = json[key];
      if (value is List && value.isNotEmpty) {
        final parts = value
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            // Same cap the server applies: a third would push the follower
            // count off the row.
            .take(2)
            .toList();
        if (parts.isNotEmpty) return parts.join(' & ');
      }
    }

    for (final key in const ['specialty', 'specialization', 'speciality']) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  factory SuggestedPhotographer.fromJson(Map<String, dynamic> json) {
    // `profile_url` is the canonical field name across the backend (see
    // main's Profile Image URLs doc) — same key FollowEntry above reads.
    final rawUrl = json['profile_url'];
    return SuggestedPhotographer(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      contact: (json['contact'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      followerCount: (json['follower_count'] as num?)?.toInt() ?? 0,
      matchScore: (json['match_score'] as num?)?.toDouble(),
      profileUrl: rawUrl is String && rawUrl.isNotEmpty ? rawUrl : null,
      category: _categoryOf(json),
      isVerified:
          json['verified_by_admin'] == true || json['verified'] == true,
      verificationCategory: json['verification']?.toString(),
    );
  }
}

/// One page of a follow list plus its pagination metadata.
class FollowPage {
  final List<FollowEntry> data;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const FollowPage({
    required this.data,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  bool get hasMore => page < totalPages;

  static const empty =
      FollowPage(data: [], page: 1, limit: 20, total: 0, totalPages: 0);
}

/// Wraps all /follow/photographer/* endpoints.
///
/// Maintains a session-local in-memory set of followed photographer IDs so
/// the main feed can pass [followedIds] to the recommender for boosting.
class FollowRepository {
  FollowRepository() {
    _dio = Api().dio;
  }

  late final Dio _dio;

  // In-memory cache for the session — updated optimistically on follow/unfollow.
  static final Set<String> _followedIds = {};

  /// Read-only snapshot of the currently followed photographer IDs.
  static Set<String> get followedIds => Set.unmodifiable(_followedIds);

  /// Bumped on every change to [followedIds], from anywhere in the app.
  ///
  /// The set is session state that several screens write to — a profile
  /// page, the following list, the suggestion rows — and the Following feed
  /// has to react to it: unfollowing the last creator empties that feed, and
  /// it should say so at once rather than the next time it is rebuilt.
  static final ValueNotifier<int> followedRevision = ValueNotifier<int>(0);

  static void _followedChanged() => followedRevision.value++;

  /// Seed the cache from feed responses that include is_followed.
  /// Safe to call multiple times — merges into the existing set.
  static void seedFollowed(Iterable<String> photographerIds) {
    final before = _followedIds.length;
    _followedIds.addAll(photographerIds);
    if (_followedIds.length != before) _followedChanged();
  }

  /// Empties the session cache.
  ///
  /// Who you follow is the signed-in account's, and this set is static, so
  /// without clearing it on sign-out the next person to use the phone saw
  /// their predecessor's creators already marked as followed — Follow buttons
  /// reading "Following" for people they had never heard of, and the Following
  /// tab believing it had somebody to show.
  ///
  /// Registered with [SessionReset] in the service locator.
  static void clearSession() {
    _followedIds.clear();
    _followedChanged();
  }

  /// The same thing, named for tests: the cache is static, so a test that
  /// seeds it would otherwise leak follows into every test after it.
  @visibleForTesting
  static void debugClearFollowed() => clearSession();

  /// Replaces the session cache in one go, notifying once.
  ///
  /// A test dropping one of two follows has to land in a single step, the way
  /// [unfollow] does — clearing and re-seeding would pass through empty, which
  /// is exactly the transition the Following feed watches for.
  @visibleForTesting
  static void debugSetFollowed(Iterable<String> photographerIds) {
    _followedIds
      ..clear()
      ..addAll(photographerIds);
    _followedChanged();
  }

  // ── Follow / Unfollow ─────────────────────────────────────────────────────

  /// POST /follow/photographer/{id} — also auto-subscribes to notifications.
  Future<void> follow(String photographerId) async {
    if (photographerId.isEmpty) return;
    debugPrint('$_tag follow → photographerId=$photographerId');
    _followedIds.add(photographerId); // optimistic
    _followedChanged();
    try {
      final resp = await _dio.post('/follow/photographer/$photographerId');
      debugPrint('$_tag follow ← status=${resp.statusCode}');
    } catch (e, st) {
      debugPrint('$_tag follow ERROR: $e\n$st');
      _followedIds.remove(photographerId); // revert
      _followedChanged();
      rethrow;
    }
  }

  /// DELETE /follow/photographer/{id}
  Future<void> unfollow(String photographerId) async {
    if (photographerId.isEmpty) return;
    debugPrint('$_tag unfollow → photographerId=$photographerId');
    _followedIds.remove(photographerId); // optimistic
    _followedChanged();
    try {
      final resp = await _dio.delete('/follow/photographer/$photographerId');
      debugPrint('$_tag unfollow ← status=${resp.statusCode}');
    } catch (e, st) {
      debugPrint('$_tag unfollow ERROR: $e\n$st');
      _followedIds.add(photographerId); // revert
      _followedChanged();
      rethrow;
    }
  }

  // ── Following somebody who is not a creator ──────────────────────────────
  //
  // Same two endpoints under a different type segment, and deliberately *not*
  // routed through [follow] / [unfollow] above: those maintain [_followedIds],
  // which is the set of creators the feed hands the recommender to boost with.
  // A person you follow is not a creator whose events should float up the feed,
  // and putting their id in that set would ask the recommender to boost events
  // they do not have.
  //
  // So these have no session cache, and the profile screen holds the button's
  // state itself — the server already told it `isFollowedByMe` when it opened.

  /// POST /follow/client/{id} — follow an app user who is not a creator.
  Future<void> followClient(String userId) async {
    if (userId.isEmpty) return;
    debugPrint('$_tag followClient → userId=$userId');
    final resp = await _dio.post('/follow/client/$userId');
    debugPrint('$_tag followClient ← status=${resp.statusCode}');
  }

  /// DELETE /follow/client/{id}
  Future<void> unfollowClient(String userId) async {
    if (userId.isEmpty) return;
    debugPrint('$_tag unfollowClient → userId=$userId');
    final resp = await _dio.delete('/follow/client/$userId');
    debugPrint('$_tag unfollowClient ← status=${resp.statusCode}');
  }

  // ── Suggested creators ───────────────────────────────────────────────────

  /// GET /client/photographers/suggested — recommended creators to follow,
  /// best-match first. Note this lives under `/client/`, not `/follow/`.
  Future<List<SuggestedPhotographer>> getSuggestedPhotographers(
      {int limit = 20}) async {
    debugPrint('$_tag getSuggestedPhotographers → limit=$limit');
    try {
      final resp = await _dio.get(
        '/client/photographers/suggested',
        queryParameters: {'limit': limit},
      );
      debugPrint(
          '$_tag getSuggestedPhotographers ← status=${resp.statusCode}');
      final raw = resp.data;
      final List<dynamic> list;
      if (raw is List) {
        list = raw;
      } else if (raw is Map<String, dynamic> && raw['data'] is List) {
        list = raw['data'] as List<dynamic>;
      } else {
        list = const [];
      }
      final result = <SuggestedPhotographer>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          try {
            result.add(SuggestedPhotographer.fromJson(item));
          } catch (e) {
            debugPrint('$_tag getSuggestedPhotographers parse error: $e');
          }
        }
      }
      // A row shows "Events & Nature · 12 followers" only when the creator has
      // a category; otherwise the count stands alone, by design. That makes an
      // absent line ambiguous from the outside — a creator with no specialties
      // on record looks exactly like a payload that isn't carrying the field
      // yet. This says which.
      final withCategory = result.where((p) => p.category != null).length;
      debugPrint('$_tag getSuggestedPhotographers ← ${result.length} creators, '
          '$withCategory with a category');
      return result;
    } catch (e, st) {
      debugPrint('$_tag getSuggestedPhotographers ERROR: $e\n$st');
      rethrow;
    }
  }

  // ── Notification preference ───────────────────────────────────────────────

  /// PATCH /follow/photographer/{id}/notify?notify={value}
  Future<void> setNotify(String photographerId, {required bool notify}) async {
    if (photographerId.isEmpty) return;
    debugPrint('$_tag setNotify → photographerId=$photographerId notify=$notify');
    try {
      final resp = await _dio.patch(
        '/follow/photographer/$photographerId/notify',
        queryParameters: {'notify': notify},
      );
      debugPrint('$_tag setNotify ← status=${resp.statusCode}');
    } catch (e, st) {
      debugPrint('$_tag setNotify ERROR: $e\n$st');
    }
  }

  // ── Profile stats ─────────────────────────────────────────────────────────

  /// GET /follow/photographer/{id}/stats → { followers, following }
  Future<FollowStats> getStats(String photographerId) async {
    if (photographerId.isEmpty) {
      return const FollowStats(followers: 0, following: 0);
    }
    debugPrint('$_tag getStats → photographerId=$photographerId');
    try {
      final resp = await _dio.get('/follow/photographer/$photographerId/stats');
      debugPrint('$_tag getStats ← status=${resp.statusCode}');
      final raw = resp.data;
      final Map<String, dynamic> data;
      if (raw is Map<String, dynamic> && raw['data'] is Map<String, dynamic>) {
        data = raw['data'] as Map<String, dynamic>;
      } else if (raw is Map<String, dynamic>) {
        data = raw;
      } else {
        data = {};
      }
      return FollowStats.fromJson(data);
    } catch (e, st) {
      debugPrint('$_tag getStats ERROR: $e\n$st');
      return const FollowStats(followers: 0, following: 0);
    }
  }

  // ── Following / followers lists (current user) ────────────────────────────

  /// GET /follow/following — accounts the current user follows (newest first).
  Future<FollowPage> getFollowing({int page = 1, int limit = 20}) =>
      _getList('/follow/following', page: page, limit: limit);

  /// GET /follow/followers — accounts following the current user (newest first).
  Future<FollowPage> getFollowers({int page = 1, int limit = 20}) =>
      _getList('/follow/followers', page: page, limit: limit);

  Future<FollowPage> _getList(String path,
      {required int page, required int limit}) async {
    debugPrint('$_tag getList $path → page=$page limit=$limit');
    try {
      final resp = await _dio.get(path, queryParameters: {
        'page': page,
        'limit': limit,
      });
      debugPrint('$_tag getList $path ← status=${resp.statusCode}');
      final raw = resp.data;
      Map<String, dynamic> body;
      if (raw is Map<String, dynamic> && raw['data'] is Map<String, dynamic>) {
        // Some gateways double-wrap in { success, data: { data, pagination } }.
        body = raw['data'] as Map<String, dynamic>;
      } else if (raw is Map<String, dynamic>) {
        body = raw;
      } else {
        body = {};
      }

      final list = body['data'] is List ? body['data'] as List<dynamic> : const [];
      final entries = <FollowEntry>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          try {
            entries.add(FollowEntry.fromJson(item));
          } catch (e) {
            debugPrint('$_tag getList parse error: $e');
          }
        }
      }

      final pag = body['pagination'] is Map<String, dynamic>
          ? body['pagination'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final total = (pag['total'] as num?)?.toInt() ?? entries.length;
      final totalPages = (pag['totalPages'] as num?)?.toInt() ??
          (limit > 0 ? ((total + limit - 1) ~/ limit) : 1);

      return FollowPage(
        data: entries,
        page: (pag['page'] as num?)?.toInt() ?? page,
        limit: (pag['limit'] as num?)?.toInt() ?? limit,
        total: total,
        totalPages: totalPages,
      );
    } catch (e, st) {
      debugPrint('$_tag getList $path ERROR: $e\n$st');
      rethrow;
    }
  }

  /// PATCH /follow/{type}/{id}/notify — toggle per-account push for any type.
  Future<void> setNotifyFor(String type, String id,
      {required bool notify}) async {
    if (id.isEmpty) return;
    debugPrint('$_tag setNotifyFor → $type/$id notify=$notify');
    try {
      await _dio.patch('/follow/$type/$id/notify',
          queryParameters: {'notify': notify});
    } catch (e, st) {
      debugPrint('$_tag setNotifyFor ERROR: $e\n$st');
      rethrow;
    }
  }

  // ── Following feed ────────────────────────────────────────────────────────

  /// GET /follow/feed — chronological events from followed creators.
  ///
  /// Returns the parsed event list and a [hasMore] flag. The flag is derived
  /// from the server's own metadata when available (`hasMore`, `has_more`,
  /// or a `total` count), otherwise falls back to `events.length == limit`.
  Future<({List<EventDiscovery> events, bool hasMore})> getFollowFeed({
    int page = 1,
    int limit = 20,
  }) async {
    debugPrint('$_tag getFollowFeed → page=$page limit=$limit');
    try {
      final resp = await _dio.get('/follow/feed', queryParameters: {
        'page': page,
        'limit': limit,
      });
      debugPrint('$_tag getFollowFeed ← status=${resp.statusCode}');
      final raw = resp.data;

      // ── Extract the list ──────────────────────────────────────────────────
      final List<dynamic> list;
      Map<String, dynamic>? meta;
      if (raw is Map<String, dynamic>) {
        meta = raw;
        if (raw['data'] is List) {
          list = raw['data'] as List<dynamic>;
        } else {
          // Try other common wrapper keys.
          List<dynamic>? found;
          for (final key in ['events', 'results', 'items']) {
            if (raw[key] is List) {
              found = raw[key] as List<dynamic>;
              break;
            }
          }
          list = found ?? [];
        }
      } else if (raw is List) {
        list = raw;
      } else {
        list = [];
      }

      // ── Parse events ──────────────────────────────────────────────────────
      final events = <EventDiscovery>[];
      for (final item in list) {
        try {
          events.add(EventDiscovery.fromMap(item as Map<String, dynamic>));
        } catch (e) {
          debugPrint('$_tag getFollowFeed parse error: $e');
        }
      }

      // ── Resolve hasMore ───────────────────────────────────────────────────
      bool hasMore;
      if (meta != null) {
        // Prefer explicit boolean flags from the server.
        final serverFlag = meta['hasMore'] ?? meta['has_more'];
        if (serverFlag is bool) {
          hasMore = serverFlag;
        } else {
          // Fall back to total count when present.
          final total = (meta['total'] as num?)?.toInt() ??
              (meta['pagination'] is Map
                  ? (meta['pagination']['total'] as num?)?.toInt()
                  : null);
          if (total != null) {
            hasMore = (page * limit) < total;
          } else {
            hasMore = events.length == limit;
          }
        }
      } else {
        hasMore = events.length == limit;
      }

      // Record this page so the tab can open to it next launch, with or
      // without a connection. Page 1 replaces the cache and later pages append,
      // so what is restored is as far as the reader had actually scrolled.
      unawaited(sl<DiskCache>(instanceName: kFollowingFeedCache)
          .save(list, page: page, hasMore: hasMore));

      debugPrint(
          '$_tag getFollowFeed — ${events.length} events, hasMore=$hasMore');
      return (events: events, hasMore: hasMore);
    } catch (e, st) {
      debugPrint('$_tag getFollowFeed ERROR: $e\n$st');
      rethrow;
    }
  }
}
