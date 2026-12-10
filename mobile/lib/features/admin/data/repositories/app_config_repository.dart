import 'package:jperg_app/core/common/widgets/verification_badges.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:jperg_app/api/dio_client_service.dart';
import 'package:jperg_app/features/admin/data/models/app_config.dart';
import 'package:jperg_app/features/admin/data/models/exchange_rates.dart';

class AppConfigRepository {
  AppConfigRepository(Api api) : _dio = api.dio;

  final Dio _dio;

  /// Reactive config — subscribe to rebuild widgets when flags change after
  /// the initial async fetch completes.
  static final notifier = ValueNotifier<AppConfig>(const AppConfig());

  /// Cached feature-flag config — safe to read before first fetch (returns defaults).
  static AppConfig get current => notifier.value;
  static set current(AppConfig v) => notifier.value = v;

  /// Cached exchange rates — safe to read before first fetch (returns empty defaults).
  static ExchangeRates rates = const ExchangeRates();

  // ── Public read endpoint (all users) ─────────────────────────────────────────

  Future<AppConfig> fetch() async {
    debugPrint('[AppConfig] GET /config');
    try {
      final resp = await _dio.get('/config');
      debugPrint('[AppConfig] fetch ← status=${resp.statusCode}');
      final config = AppConfig.fromJson(
        resp.data is Map<String, dynamic> ? resp.data as Map<String, dynamic> : {},
      );
      current = config;
      // The badge registry travels with the config, and the widget that
      // draws a mark reads it from a static rather than from a provider —
      // it is drawn in grids, dozens at a time, by widgets with no reason to
      // know a network call is involved.
      VerificationBadges.set(config.verificationBadges);
      debugPrint(
        '[AppConfig] loaded — '
        'adsEnabled=${config.adsEnabled} '
        'adsEveryNEvents=${config.adsEveryNEvents} '
        'requestsEnabled=${config.requestsEnabled} '
        'requestsEveryNEvents=${config.requestsEveryNEvents} '
        'commentsEnabled=${config.commentsEnabled} '
        'minCampaignBudgetGhs=${config.minCampaignBudgetGhs}',
      );
      return config;
    } on DioException catch (e) {
      debugPrint('[AppConfig] fetch ERROR ${e.response?.statusCode} ${e.response?.data}');
      return current;
    }
  }

  Future<ExchangeRates> fetchRates() async {
    debugPrint('[AppConfig] GET /config/rates');
    try {
      final resp = await _dio.get('/config/rates');
      debugPrint('[AppConfig] fetchRates ← status=${resp.statusCode} data=${resp.data}');
      final r = ExchangeRates.fromJson(
        resp.data is Map<String, dynamic> ? resp.data as Map<String, dynamic> : {},
      );
      rates = r;
      return r;
    } on DioException catch (e) {
      debugPrint('[AppConfig] fetchRates ERROR ${e.response?.statusCode} ${e.response?.data}');
      return rates;
    }
  }

  // ── Admin-only write endpoint ─────────────────────────────────────────────────

  Future<AppConfig> update(AppConfig config) async {
    debugPrint('[AppConfig] PATCH /admin/app-config ${config.toJson()}');
    try {
      final resp = await _dio.patch('/admin/app-config', data: config.toJson());
      debugPrint('[AppConfig] update ← status=${resp.statusCode}');
      final updated = AppConfig.fromJson(
        resp.data is Map<String, dynamic>
            ? resp.data as Map<String, dynamic>
            : config.toJson(),
      );
      current = updated;
      VerificationBadges.set(updated.verificationBadges);
      return updated;
    } on DioException catch (e) {
      debugPrint('[AppConfig] update ERROR ${e.response?.statusCode} ${e.response?.data}');
      throw Exception('Failed to update config: ${e.response?.data ?? e.message}');
    }
  }
}
