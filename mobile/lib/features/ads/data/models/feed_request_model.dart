import 'package:jperg_app/features/ads/models/ad_media.dart';
import 'package:jperg_app/features/location/data/models/place.dart';

class FeedRequestModel {
  const FeedRequestModel({
    required this.id,
    required this.requesterId,
    required this.requesterName,
    required this.requesterType,
    this.premiumOnly = false,
    required this.title,
    required this.description,
    required this.eventType,
    required this.location,
    required this.currency,
    required this.status,
    
    this.budgetAmount,
    this.eventDate,
    this.eventTime,
    this.coverageKind,
    this.coverageHours,
    this.coverageNote,
    this.budgetMin,
    this.budgetMax,
    this.requesterPhoto,
    this.visibleTo,
    this.targetLocations = const [],
    this.targetLocationsLabel = 'Everywhere',
    this.promotedCampaignId,
    this.isBoosted = false,
    this.boostedUntil,
    this.boostDays,
    this.boostDaysRemaining,
    this.assetUrl,
    this.assetType,
    this.createdAt,
    this.expiresAt,
    this.commentsEnabled = true,
    this.commentCount = 0,
    this.media = const [],
    this.interestedCount = 0,
    this.interested = const [],
    this.viewerInterested = false,
    this.viewerMessage,
  });

  final String id;
  final String requesterId;
  final String requesterName;

  /// "client" | "photographer"
  final String requesterType;

  /// The requester asked for a creator who has promised a delivery window, so
  /// only members can see or answer this.
  ///
  /// What the card says depends on it — a request for somebody under a promise
  /// is a different offer from an ordinary one, and calling both "Photographer
  /// Request" hides the only part a member is being shown it for.
  ///
  /// Goes false when the board gives up waiting and opens the request to
  /// everybody, so the card stops making a claim that is no longer true.
  final bool premiumOnly;
  final String title;
  final String description;
  final String eventType;
  final String location;
  final double? budgetAmount;

  /// When the shoot is — what the card shows, and the thing a photographer
  /// needs before answering. Not the day it was posted.
  final DateTime? eventDate;

  /// What time it starts, as "HH:MM" at the venue. Deliberately not folded
  /// into [eventDate]: ten in the morning at a Labadi Beach wedding is ten in
  /// the morning whatever timezone the reader's phone is set to, and a
  /// DateTime invites something downstream to helpfully convert it.
  final String? eventTime;

  /// How much of the day is being asked for: half_day | full_day | multi_day |
  /// hourly | other. Null on every request posted before the field existed,
  /// and on any where the requester did not say.
  final String? coverageKind;

  /// The number of hours, for hourly coverage.
  final int? coverageHours;

  /// What they wrote, for coverage that fits none of the choices. Shown as
  /// written.
  final String? coverageNote;

  /// The card's coverage line — "Full Day Coverage (~8 hrs)".
  ///
  /// Worded here rather than on the server so the wording can change without a
  /// deploy of a service; the server stores the choice, which is the part that
  /// has to stay stable.
  String? get coverageLabel {
    switch (coverageKind) {
      case 'half_day':
        return 'Half Day Coverage (~4 hrs)';
      case 'full_day':
        return 'Full Day Coverage (~8 hrs)';
      case 'multi_day':
        return 'Multi-Day Coverage';
      case 'hourly':
        final hours = coverageHours;
        if (hours == null) return null;
        return 'Hourly Coverage (~$hours ${hours == 1 ? 'hr' : 'hrs'})';
      case 'other':
        final note = coverageNote?.trim();
        return (note == null || note.isEmpty) ? null : note;
      default:
        return null;
    }
  }

  /// What it pays, as a range. budgetAmount holds the midpoint for anything
  /// that still reads a single figure.
  final double? budgetMin;
  final double? budgetMax;
  final String currency;
  final String? requesterPhoto;

  /// Who can see this request: "photographers" | "clients"
  final String? visibleTo;

  /// Where it is aimed, as resolved places. Empty means everywhere, which is
  /// what every request posted before the picker existed means.
  final List<Place> targetLocations;

  /// The same thing as one line — "Accra, Kumasi", or "Everywhere" — for a
  /// card with no room to list them.
  final String targetLocationsLabel;
  final String? promotedCampaignId;

  /// "pending_review" | "open" | "promoted" | "filled" | "closed" | "rejected"
  final String status;

  /// Cloudinary URL for the attached media asset (legacy)
  final String? assetUrl;

  /// "image" | "video" (legacy)
  final String? assetType;
  final DateTime? createdAt;

  /// When it drops off the board. Requests are only live for a window — the
  /// board filters on this — so a request can be "open" and invisible to
  /// everyone at the same time, which is what the card has to say.
  final DateTime? expiresAt;

  final bool commentsEnabled;
  final int commentCount;
  final List<AdMedia> media;

  /// "GHS 5,000 - GHS 8,000", or one figure, or nothing.
  String? get budgetLabel {
    String money(double v) => '$currency ${v.toStringAsFixed(0)}';
    if (budgetMin != null && budgetMax != null && budgetMin != budgetMax) {
      return '${money(budgetMin!)} - ${money(budgetMax!)}';
    }
    final single = budgetMin ?? budgetMax ?? budgetAmount;
    return single == null ? null : money(single);
  }

  /// Off the board, whatever the status says. The two are independent: nothing
  /// rewrites `status` when the window closes, so a request sits at "open"
  /// while nobody can see it.
  bool get isExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// Whether photographers can still answer it.
  bool get isLive => (status == 'open' || status == 'promoted') && !isExpired;

  /// Whether republishing would be accepted.
  ///
  /// Mirrors the server's rule, because offering the action where the server
  /// refuses it is just a button that returns 400: a request that ran out of
  /// time or was closed can go back on the board; one already on it has
  /// nowhere to go, one awaiting review was never published, and one that
  /// became a campaign is not a request any more.
  bool get canRepublish =>
      status == 'closed' ||
      status == 'filled' ||
      (isExpired && status == 'open');

  /// Photographers who answered this request — the card's "4 interested".
  final int interestedCount;

  /// The first few of them, for the stacked avatars. Never longer than the
  /// count; when there are more, the row shows a "+N" after these.
  final List<RequestInterest> interested;

  /// Whether the signed-in viewer is one of them, so the button on the board
  /// reads "Interested" rather than offering it again.
  final bool viewerInterested;

  /// The note the viewer sent with their own answer, so answering again opens
  /// on what they wrote instead of a blank box.
  final String? viewerMessage;

  // ── Boost ─────────────────────────────────────────────────────────────
  //
  // Whether the paid-for reach is live *now*. Decided by the server, not by
  // comparing [boostedUntil] here: a device with a skewed clock would badge a
  // boost that had already lapsed, and the countdown would be wrong by the
  // same amount.
  final bool isBoosted;

  /// When the boost runs out. Non-null for a request that has ever been
  /// boosted, including one whose boost has since lapsed.
  final DateTime? boostedUntil;

  /// The length of the whole run, so the details bar can say "5 of 7 days".
  final int? boostDays;

  /// Days left, rounded up — a boost with hours left still reads as 1.
  final int? boostDaysRemaining;

  /// Whether the card should offer the Boost button: an active request that
  /// is not already boosted. A closed or expired one has nothing to promote,
  /// and the server refuses it.
  bool get canBoost => isLive && !isBoosted;

  factory FeedRequestModel.fromJson(Map<String, dynamic> json) {
    final rawMedia = (json['media'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(AdMedia.fromJson)
        .toList();
    final legacyUrl = (json['asset_url'] ?? json['media_url']) as String?;
    final legacyType =
        (json['asset_type'] ?? json['media_type']) as String? ?? 'image';
    final media = rawMedia.isNotEmpty
        ? rawMedia
        : (legacyUrl != null && legacyUrl.isNotEmpty
            ? [AdMedia(id: '', url: legacyUrl, mediaType: legacyType)]
            : <AdMedia>[]);

    return FeedRequestModel(
      id: json['id'] as String? ?? '',
      requesterId: json['requester_id'] as String? ?? '',
      requesterName: json['requester_name'] as String? ??
          json['requester_username'] as String? ??
          '',
      requesterType: json['requester_type'] as String? ?? 'client',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      eventType: json['event_type'] as String? ?? '',
      location: json['location'] as String? ?? '',
      budgetAmount: (json['budget_amount'] as num?)?.toDouble(),
      eventDate: json['event_date'] != null
          ? DateTime.tryParse(json['event_date'] as String)
          : null,
      budgetMin: (json['budget_min'] as num?)?.toDouble(),
      budgetMax: (json['budget_max'] as num?)?.toDouble(),
      currency: json['currency'] as String? ?? 'USD',
      eventTime: json['event_time'] as String?,
      coverageKind: json['coverage_kind'] as String?,
      coverageHours: (json['coverage_hours'] as num?)?.toInt(),
      coverageNote: json['coverage_note'] as String?,
      requesterPhoto: json['requester_photo'] as String?,
      visibleTo: json['visible_to'] as String?,
      targetLocations: (json['target_locations'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(Place.fromJson)
          .toList(),
      targetLocationsLabel:
          json['target_locations_label'] as String? ?? 'Everywhere',
      promotedCampaignId: json['promoted_campaign_id'] as String?,
      isBoosted: json['is_boosted'] == true,
      boostedUntil: json['boosted_until'] != null
          ? DateTime.tryParse(json['boosted_until'] as String)
          : null,
      boostDays: (json['boost_days'] as num?)?.toInt(),
      boostDaysRemaining: (json['boost_days_remaining'] as num?)?.toInt(),
      status: json['status'] as String? ?? 'open',
      assetUrl: legacyUrl,
      assetType: legacyType,
      commentsEnabled: json['comments_enabled'] as bool? ?? true,
      commentCount: (json['comment_count'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'] as String)
          : null,
      media: media,
      interestedCount: (json['interested_count'] as num?)?.toInt() ?? 0,
      interested: (json['interested'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(RequestInterest.fromJson)
          .toList(),
      viewerInterested: json['viewer_interested'] as bool? ?? false,
      viewerMessage: json['viewer_message'] as String?,
      premiumOnly: json['premium_only'] as bool? ?? false,
    );
  }

  FeedRequestModel copyWith({
    String? status,
    int? interestedCount,
    bool? viewerInterested,
    String? viewerMessage,
    bool? isBoosted,
    DateTime? boostedUntil,
    int? boostDays,
    int? boostDaysRemaining,
  }) {
    return FeedRequestModel(
      id: id,
      requesterId: requesterId,
      requesterName: requesterName,
      requesterType: requesterType,
      premiumOnly: premiumOnly,
      title: title,
      description: description,
      eventType: eventType,
      location: location,
      currency: currency,
      status: status ?? this.status,
      budgetAmount: budgetAmount,
      eventDate: eventDate,
      eventTime: eventTime,
      coverageKind: coverageKind,
      coverageHours: coverageHours,
      coverageNote: coverageNote,
      budgetMin: budgetMin,
      budgetMax: budgetMax,
      requesterPhoto: requesterPhoto,
      visibleTo: visibleTo,
      targetLocations: targetLocations,
      targetLocationsLabel: targetLocationsLabel,
      promotedCampaignId: promotedCampaignId,
      isBoosted: isBoosted ?? this.isBoosted,
      boostedUntil: boostedUntil ?? this.boostedUntil,
      boostDays: boostDays ?? this.boostDays,
      boostDaysRemaining: boostDaysRemaining ?? this.boostDaysRemaining,
      assetUrl: assetUrl,
      assetType: assetType,
      createdAt: createdAt,
      expiresAt: expiresAt,
      commentsEnabled: commentsEnabled,
      commentCount: commentCount,
      media: media,
      interestedCount: interestedCount ?? this.interestedCount,
      interested: interested,
      viewerInterested: viewerInterested ?? this.viewerInterested,
      viewerMessage: viewerMessage ?? this.viewerMessage,
    );
  }
}

/// Someone who answered a request. `message` is only ever filled in on the
/// requester's own list — the card and the board carry the face and name.
class RequestInterest {
  const RequestInterest({
    required this.id,
    this.name,
    this.profileUrl,
    this.message,
    this.createdAt,
    this.bio,
    this.studioImageUrl,
    this.specialties = const [],
    this.location,
    this.followerCount = 0,
    this.eventCount = 0,
    this.rating,
    this.ratingCount = 0,
    this.verified = false,
    this.verificationCategory,
    this.portfolio = const [],
    this.viewed = false,
    this.selected = false,
  });

  final String id;
  final String? name;
  final String? profileUrl;

  /// The note they sent with their answer — "Additional Message" on their
  /// profile. Only ever filled in on the requester's own list.
  final String? message;
  final DateTime? createdAt;

  final String? bio;

  /// The banner behind their avatar, and the chips beside the bio.
  final String? studioImageUrl;
  final List<String> specialties;

  /// The line under the name: "Accra | 1.2K followers | 4.7".
  final String? location;
  final int followerCount;
  final int eventCount;
  final double? rating;
  final int ratingCount;
  final bool verified;

  /// Which kind of verification, and so which mark they wear.
  ///
  /// The category slug an admin assigned. Null is the plain tick — see
  /// `VerificationBadges`.
  final String? verificationCategory;

  /// Their sample shots.
  final List<AdMedia> portfolio;

  /// Whether the requester has opened this profile — Pending versus Viewed.
  final bool viewed;

  /// Patch a single field locally. Opening someone's profile moves them from
  /// Pending to Viewed, and that is the whole change — refetching the list to
  /// learn it costs a request and a spinner for one boolean.
  RequestInterest copyWithFlags({bool? viewed, bool? selected}) =>
      RequestInterest(
        id: id,
        name: name,
        profileUrl: profileUrl,
        message: message,
        createdAt: createdAt,
        bio: bio,
        studioImageUrl: studioImageUrl,
        specialties: specialties,
        location: location,
        followerCount: followerCount,
        eventCount: eventCount,
        rating: rating,
        ratingCount: ratingCount,
        verified: verified,
        portfolio: portfolio,
        viewed: viewed ?? this.viewed,
        selected: selected ?? this.selected,
      );

  /// Whether this is the one they chose.
  final bool selected;

  factory RequestInterest.fromJson(Map<String, dynamic> json) {
    return RequestInterest(
      id: json['id'] as String? ?? '',
      name: json['name'] as String?,
      profileUrl: json['profile_url'] as String?,
      message: json['message'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
      bio: json['bio'] as String?,
      studioImageUrl: json['studio_image_url'] as String?,
      specialties: (json['specialties'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
      location: json['location'] as String?,
      followerCount: (json['follower_count'] as num?)?.toInt() ?? 0,
      eventCount: (json['event_count'] as num?)?.toInt() ?? 0,
      rating: (json['rating'] as num?)?.toDouble(),
      ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
      verified: json['verified_by_admin'] as bool? ?? false,
      verificationCategory: json['verification']?.toString(),
      portfolio: (json['portfolio'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((m) => AdMedia(
                id: m['id'] as String? ?? '',
                url: m['url'] as String? ?? '',
                mediaType: 'image',
                width: (m['width'] as num?)?.toInt(),
                height: (m['height'] as num?)?.toInt(),
              ))
          .toList(),
      viewed: json['viewed'] as bool? ?? false,
      selected: json['selected'] as bool? ?? false,
    );
  }
}
