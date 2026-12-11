import 'package:flutter/material.dart';

import 'package:jperg_app/core/branding/site_images.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/features/onboarding/presentation/widgets/onboarding_hero_fallback.dart';
import 'package:jperg_app/features/onboarding/presentation/widgets/onboarding_page_indicator.dart';

/// Full-bleed hero image for a single onboarding slide, with the page
/// progress dots overlaid near the bottom edge of the photo.
class OnboardingHeroSection extends StatelessWidget {
  const OnboardingHeroSection({
    super.key,
    required this.image,
    this.slot,
    required this.fallbackIcon,
    required this.slideCount,
    required this.activeIndex,
    required this.accentColor,
    required this.backgroundColor,
  });

  final String image;

  /// The registry name an admin's replacement is stored under, when this
  /// picture is one they may replace. Null for a hero that is not.
  final String? slot;
  final IconData fallbackIcon;
  final int slideCount;
  final int activeIndex;
  final Color accentColor;
  final Color backgroundColor;

  /// The bundled artwork, which is also what every failure falls back to.
  Widget _bundled() => Image.asset(
        image,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => OnboardingHeroFallback(
          icon: fallbackIcon,
          accentColor: accentColor,
          backgroundColor: backgroundColor,
        ),
      );

  Widget _hero(BuildContext context) {
    final url = slot == null ? null : SiteImages.urlFor(slot!);
    if (url == null) return _bundled();
    return Image.network(
      url,
      fit: BoxFit.cover,
      // No spinner. A welcome screen that opens on a blank rectangle while
      // somebody's connection decides is worse than one that opens on the
      // shipped photograph and swaps — so the bundled asset holds the frame
      // until the real one has decoded.
      frameBuilder: (context, child, frame, wasSync) =>
          (wasSync || frame != null) ? child : _bundled(),
      errorBuilder: (context, error, stack) => _bundled(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // The admin's photograph if they have set one, the bundled artwork
        // otherwise — and the bundled one again if theirs cannot be loaded.
        //
        // Rebuilt on `SiteImages.revision` because this is the first screen
        // of a cold start and the registry usually lands *after* it: without
        // the listener a new install would see the shipped picture once and
        // the admin's choice only on the second launch.
        ValueListenableBuilder<int>(
          valueListenable: SiteImages.revision,
          builder: (context, _, __) => _hero(context),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 20.h,
          child: Center(
            child: OnboardingPageIndicator(
              count: slideCount,
              activeIndex: activeIndex,
              activeColor: accentColor,
              inactiveColor: Colors.white54,
            ),
          ),
        ),
      ],
    );
  }
}
