import 'package:flutter/material.dart';

/// Content for a single onboarding carousel slide.
class OnboardingSlide {
  const OnboardingSlide({
    required this.slot,
    required this.image,
    required this.fallbackIcon,
    required this.title,
    required this.subtitle,
  });

  /// The name an admin's replacement photograph is stored under.
  ///
  /// Matches `SITE_IMAGE_SLOTS` on the server. The bundled [image] below is
  /// the fallback and is never removed — see `SiteImages`.
  final String slot;

  /// The artwork that ships with the app, used until an admin sets one and
  /// whenever the registry cannot be read.
  final String image;
  final IconData fallbackIcon;
  final String title;
  final String subtitle;
}

const kOnboardingSlides = [
  OnboardingSlide(
    slot: 'app_onboarding_1',
    image: 'assets/Images/Welcome01.jpeg',
    fallbackIcon: Icons.groups_rounded,
    title: 'Find yourself',
    subtitle:
        "Every smile. Every laugh. Every photo you're in, all in one place.",
  ),
  OnboardingSlide(
    slot: 'app_onboarding_2',
    image: 'assets/Images/Welcome04.jpeg',
    fallbackIcon: Icons.public_rounded,
    title: "Discover creators you'll love",
    subtitle:
        'Connect with professionals and creatives who capture unforgettable moments.',
  ),
  OnboardingSlide(
    slot: 'app_onboarding_3',
    image: 'assets/Images/Welcome03.jpeg',
    fallbackIcon: Icons.photo_library_rounded,
    title: 'Browse what you love',
    subtitle:
        'Explore stunning photos, events and creators tailored to your interests.',
  ),
];
