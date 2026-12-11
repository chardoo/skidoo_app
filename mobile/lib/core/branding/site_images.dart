import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:jperg_app/api/dio_client_service.dart';

/// The photographs an admin may replace, without an App Store release.
///
/// The app ships artwork for its welcome screens and that artwork is a
/// guess: whoever is running the platform knows which photographs sell it
/// and we do not, and the picture somebody chooses in Accra should not wait
/// on a build, a review and a staged rollout to reach a phone.
///
/// So the same registry the website reads answers for the app too —
/// `AppConfig.site_images` on the server, `main/app/utils/site_images.py`,
/// slot names like `app_onboarding_1`. One list of replaceable photographs
/// rather than two mechanisms with two places to forget.
///
/// **The bundled asset is never removed.** An unset slot, an unreachable
/// API, a cleared slot and a cold start before the first fetch all land on
/// the same picture, so no screen ever waits on this and none shows a hole —
/// the same rule picco-v2's `useSiteImage` follows. See [urlFor], which is
/// the only way anything reads this.
class SiteImages {
  SiteImages(Api api) : _dio = api.dio;

  final Dio _dio;

  /// Bumped whenever the map changes, so a screen already on display swaps
  /// to the admin's picture rather than waiting to be rebuilt for some other
  /// reason. The welcome carousel is the first thing shown on a cold start
  /// and the fetch usually lands after it — without this, a new install sees
  /// the bundled artwork once and the admin's choice only on the second run.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Map<String, String> _urls = const {};

  /// The admin's photograph for `slot`, or null when there is none.
  ///
  /// Null rather than a placeholder: the caller holds the bundled asset and
  /// is the only thing that knows what this slot's picture *is*.
  static String? urlFor(String slot) {
    final url = _urls[slot];
    return (url != null && url.isNotEmpty) ? url : null;
  }

  /// Test seam, and the one way to set these without a network.
  @visibleForTesting
  static void setForTest(Map<String, String> urls) {
    _urls = Map.unmodifiable(urls);
    revision.value++;
  }

  /// Read the registry. Safe to call on every launch and every resume.
  ///
  /// Never throws and never clears what is already held: a failed refresh
  /// leaves the last known good map in place, which is the difference
  /// between a brief network blip and every welcome screen reverting to the
  /// bundled artwork mid-session.
  Future<void> fetch() async {
    try {
      final resp = await _dio.get('/site-images');
      final body = resp.data;
      final data = body is Map && body['data'] is Map
          ? body['data'] as Map
          : const {};
      final raw = data['site_images'];
      if (raw is! Map) return;

      final next = <String, String>{};
      for (final entry in raw.entries) {
        final value = entry.value;
        // `{slot: {url, width, height}}`, and a slot the server knows about
        // but nobody has set is null. Both shapes are ordinary.
        if (value is Map && value['url'] is String) {
          final url = value['url'] as String;
          if (url.isNotEmpty) next[entry.key.toString()] = url;
        }
      }

      if (mapEquals(next, _urls)) return;
      _urls = Map.unmodifiable(next);
      revision.value++;
      debugPrint('[SiteImages] ${next.length} slot(s) set by an admin');
    } on DioException catch (e) {
      debugPrint('[SiteImages] fetch failed (${e.response?.statusCode}) — '
          'keeping ${_urls.length} slot(s)');
    } catch (e) {
      debugPrint('[SiteImages] fetch failed: $e');
    }
  }
}
