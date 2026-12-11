import 'package:flutter/material.dart';

import 'package:jperg_app/core/theme/app_theme_extension.dart';

/// What each kind of verified creator's mark looks like.
///
/// The platform had one tick for every kind of verification it does, which
/// said that an ID checked against a Ghana Card and a studio under contract
/// are the same claim. They are not, so verification has **categories**: an
/// admin defines them, assigns a creator to one, and the category decides the
/// mark.
///
/// A creator in a payload carries only their category's slug. The registry
/// comes from `/config`, once, rather than the same label and colour being
/// repeated beside all forty names in a feed — and so that an admin changing
/// a colour changes what is already on somebody's screen.
///
/// **A slug this build does not know still draws something.** It falls back
/// to the plain tick, because a badge that vanishes when a phone is a version
/// behind the server is worse than one that is the wrong shape for a day.
/// Same rule as the server's `resolve`; see
/// `main/app/utils/verification_badges.py`.
class VerificationBadge {
  const VerificationBadge({
    required this.slug,
    required this.label,
    required this.icon,
    required this.color,
  });

  final String slug;

  /// What a screen reader says. The category's own name — "Press", "Studio" —
  /// rather than "Verified" for all of them, which is the whole point of
  /// having categories.
  final String label;

  /// The mark's name in the server's vocabulary, not a glyph. See [glyphFor].
  final String icon;

  /// The colour's name, likewise. See [colorFor].
  final String color;

  static const VerificationBadge fallback = VerificationBadge(
    slug: 'verified',
    label: 'Verified',
    icon: 'check',
    color: 'accent',
  );

  factory VerificationBadge.fromJson(Map<String, dynamic> json) {
    return VerificationBadge(
      slug: json['slug']?.toString() ?? fallback.slug,
      label: (json['label']?.toString().trim().isNotEmpty ?? false)
          ? json['label'].toString()
          : fallback.label,
      icon: json['icon']?.toString() ?? fallback.icon,
      color: json['color']?.toString() ?? fallback.color,
    );
  }

  /// This build's glyph for a mark name.
  ///
  /// The server's vocabulary is deliberately not Flutter's — a web icon font
  /// does not spell these the same way — so each client keeps a map. A name
  /// this build does not have falls back to the tick rather than to a blank,
  /// which is what makes it safe for the server to add a mark before the app
  /// ships one.
  static IconData glyphFor(String? icon) {
    switch (icon) {
      case 'shield':
        return Icons.verified_user_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'crown':
        return Icons.workspace_premium_rounded;
      case 'rosette':
        return Icons.military_tech_rounded;
      case 'badge':
        return Icons.badge_rounded;
      case 'camera':
        return Icons.camera_alt_rounded;
      case 'briefcase':
        return Icons.business_center_rounded;
      case 'building':
        return Icons.apartment_rounded;
      case 'bolt':
        return Icons.bolt_rounded;
      case 'heart':
        return Icons.favorite_rounded;
      case 'diamond':
        return Icons.diamond_rounded;
      case 'check':
      default:
        return Icons.verified_rounded;
    }
  }

  /// Whether this glyph is already a badge shape, or a plain pictogram that
  /// needs a ground under it.
  ///
  /// `Icons.verified_rounded` is the scalloped seal everybody recognises: the
  /// colour is the shape and the tick is knocked out of it, so it reads as a
  /// badge on its own. Every other mark in [glyphFor] is an ordinary
  /// pictogram — a camera, a star, a briefcase — and drawn bare it reads as a
  /// stray icon that happens to sit after a name rather than as a claim the
  /// platform is making. Those get the circle; see `VerifiedBadge`.
  static bool isSelfContained(String? icon) =>
      icon == null || icon == 'check';

  /// This build's colour for a colour name, resolved against the ground.
  ///
  /// `accent` is the brand green and is the only one that changes with the
  /// ground: the lighter green does not carry on a light page, which is what
  /// `accentOnGround` is for. The rest are chosen to hold on both, since a
  /// badge sits over a photograph as often as over a page.
  static Color colorFor(String? name, AppThemeExtension ext,
      {bool onImage = false}) {
    switch (name) {
      case 'blue':
        return const Color(0xFF1D9BF0);
      case 'gold':
        return const Color(0xFFD4A017);
      case 'purple':
        return const Color(0xFF8B5CF6);
      case 'red':
        return const Color(0xFFDC2626);
      case 'slate':
        return const Color(0xFF64748B);
      case 'accent':
      default:
        return onImage ? ext.accentGold : ext.accentOnGround;
    }
  }
}

/// The registry, as this app last read it from `/config`.
///
/// A plain holder rather than anything listening: `/config` is fetched at
/// launch and on resume, and a category's colour arriving a few minutes late
/// is a cost nobody can perceive. Empty until the first read, which means
/// every verified creator wears the plain tick — the documented fallback
/// rather than a surprise.
class VerificationBadges {
  const VerificationBadges._();

  static Map<String, VerificationBadge> _bySlug = const {};

  static void set(List<VerificationBadge> badges) {
    _bySlug = {for (final b in badges) b.slug: b};
  }

  /// The mark a creator wears, or null when they wear none.
  ///
  /// `verified` is the only thing that decides whether there is a badge at
  /// all. A verified creator with no category, or one this build has never
  /// heard of, gets the plain tick.
  static VerificationBadge? of({required bool verified, String? category}) {
    if (!verified) return null;
    if (category != null && _bySlug.containsKey(category)) {
      return _bySlug[category];
    }
    return VerificationBadge.fallback;
  }
}
