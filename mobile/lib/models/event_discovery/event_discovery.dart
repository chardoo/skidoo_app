import 'package:jperg_app/core/utils/media_transform.dart';
import 'package:jperg_app/features/music/domain/entities/music_track.dart';

enum MediaType { photo, video }

class EventPicture {
  final String id;
  final String url;
  final String imageId;
  /// In whole currency units, with the pesewas kept.
  ///
  /// Was an `int`, and this is a money path: it becomes `Photo.price`, which
  /// decides whether a photo is bought or saved for nothing. Truncating turned
  /// a photo priced 0.50 into 0 — free, given away — and undercharged 6.27 by
  /// the 27 pesewas.
  final double price;

  /// What this costs on an iPhone, in US cents, when its album has an App
  /// Store price — null when it has not. See `Photo.iosPriceCents`, and read
  /// it through `IosDisplayPrice` rather than here.
  final int? iosPriceCents;

  /// The App Store product that charges it, as the server named it — never
  /// built from the cents here. See `Photo.iosProductId`.
  final String? iosProductId;
  final MediaType mediaType;
  final bool owner;
  final int likeCount;
  final int commentCount;
  final bool isLikedByUser;
  final bool commentsEnabled;

  /// Already bought by whoever is looking. The feed's grid shows no price, but
  /// the viewer it opens into does — so this has to travel with the picture or
  /// the viewer offers to sell something already owned.
  final bool isPurchased;

  /// Server-side pixel dimensions. Null for legacy records that pre-date
  /// backend dimension extraction. The card falls back to a 4:5 default
  /// when these are absent.
  final int? width;
  final int? height;

  /// Duration in seconds for video assets. Null for photos.
  final double? durationSeconds;

  /// Which rendering of the pre-sized copies exists for this photo, and the
  /// stand-in to paint until one of them arrives. Both null for a Cloudinary
  /// asset, a video, or a row the backfill has not reached — see [ladder].
  final int? derivativesVersion;
  final String? blurhash;

  const EventPicture({
    required this.id,
    required this.url,
    required this.imageId,
    required this.price,
    this.iosPriceCents,
    this.iosProductId,
    this.isPurchased = false,
    this.mediaType = MediaType.photo,
    this.owner = false,
    this.likeCount = 0,
    this.commentCount = 0,
    this.isLikedByUser = false,
    this.commentsEnabled = true,
    this.width,
    this.height,
    this.durationSeconds,
    this.derivativesVersion,
    this.blurhash,
  });

  /// Same fallback as `Photo.isVideo`: the url settles it when the record
  /// carries no `media_type`.
  bool get isVideo =>
      mediaType == MediaType.video || MediaTransform.isVideoUrl(url);

  /// What to hand [MediaTransform.image] so it can pick a stored rung instead
  /// of fetching the full-resolution original. The width is half the answer —
  /// see [ImageLadder].
  ImageLadder get ladder =>
      ImageLadder(version: derivativesVersion, sourceWidth: width);

  /// Aspect ratio (width ÷ height). Returns null when dimensions are unknown.
  double? get aspectRatio =>
      (width != null && height != null && height! > 0) ? width! / height! : null;

  Map<String, dynamic> toMap() => {
        'id': id,
        'url': url,
        'imageId': imageId,
        'price': price,
        // Round-trips through the session cache with everything else: a
        // cached card that lost this would start drawing the old grossed-up
        // figure next to one that kept it.
        if (iosPriceCents != null) 'iosPriceCents': iosPriceCents,
        if (iosProductId != null) 'iosProductId': iosProductId,
        'mediaType': isVideo ? 'video' : 'photo',
        'owner': owner,
        'like_count': likeCount,
        'comment_count': commentCount,
        'isLikedByUser': isLikedByUser,
        'comments_enabled': commentsEnabled,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (durationSeconds != null) 'duration_seconds': durationSeconds,
        // Round-trip through the session cache, or a cached card loses its
        // ladder and starts fetching originals again on the way back to it.
        if (derivativesVersion != null)
          'derivativesVersion': derivativesVersion,
        if (blurhash != null) 'blurhash': blurhash,
      };

  factory EventPicture.fromMap(Map<String, dynamic> json) {
    final typeRaw = json['mediaType']?.toString().toLowerCase() ?? 'photo';
    int parseInt(String a, String b) =>
        (json[a] as num?)?.toInt() ?? (json[b] as num?)?.toInt() ?? 0;
    return EventPicture(
      id: json['id']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      imageId: json['imageId']?.toString() ?? '',
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      iosPriceCents: (json['iosPriceCents'] as num?)?.toInt(),
      iosProductId: json['iosProductId']?.toString(),
      mediaType: typeRaw == 'video' ? MediaType.video : MediaType.photo,
      owner: json['owner'] == true,
      isPurchased:
          json['isPurchased'] == true || json['is_purchased'] == true,
      likeCount: parseInt('likeCount', 'like_count'),
      commentCount: parseInt('commentCount', 'comment_count'),
      isLikedByUser: json['isLikedByUser'] == true || json['is_liked_by_user'] == true,
      commentsEnabled: json['comments_enabled'] as bool? ?? true,
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      durationSeconds:
          ((json['durationSeconds'] ?? json['duration_seconds']) as num?)
              ?.toDouble(),
      derivativesVersion:
          ((json['derivativesVersion'] ?? json['derivatives_version']) as num?)
              ?.toInt(),
      blurhash: json['blurhash']?.toString(),
    );
  }
}

/// The one comment on a post that people are visibly reacting to.
///
/// Null on nearly every card, and that is the feature rather than a gap: the
/// server only sends one when a comment clears both a floor and a margin over
/// the runner-up, so a card with something to say is rare enough to be worth
/// looking at. See `TOP_COMMENT_FLOOR` in main's feed_repository.
class TopComment {
  const TopComment({
    required this.id,
    required this.authorName,
    required this.content,
    this.authorAvatarUrl,
    this.likeCount = 0,
    this.replyCount = 0,
  });

  final String id;
  final String authorName;
  final String content;

  /// The commenter's picture, for the avatar beside the text. Null for an
  /// author with no photo, and for a comment whose author no longer exists —
  /// the card draws an initial instead.
  final String? authorAvatarUrl;

  final int likeCount;
  final int replyCount;

  /// An empty avatar URL is no avatar. The server sends null for an author
  /// with no picture, but a blank string is just as common in stored rows and
  /// would send the image loader after nothing.
  static String? _trimmedOrNull(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static TopComment? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final content = raw['content']?.toString() ?? '';
    // Both are load-bearing: a comment with no id cannot be opened, and one
    // with no text has nothing to show. Either way there is no card to draw.
    if (id.isEmpty || content.trim().isEmpty) return null;
    return TopComment(
      id: id,
      authorName: raw['authorName']?.toString() ??
          raw['author_name']?.toString() ??
          '',
      content: content,
      authorAvatarUrl: _trimmedOrNull(
          raw['authorAvatarUrl'] ?? raw['author_avatar_url']),
      likeCount: (raw['likeCount'] as num?)?.toInt() ??
          (raw['like_count'] as num?)?.toInt() ??
          0,
      replyCount: (raw['replyCount'] as num?)?.toInt() ??
          (raw['reply_count'] as num?)?.toInt() ??
          0,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'authorName': authorName,
        'authorAvatarUrl': authorAvatarUrl,
        'content': content,
        'likeCount': likeCount,
        'replyCount': replyCount,
      };
}


class EventDiscovery {
  final String id;
  final String eventName;
  final String photographerName;

  /// Their handle — `yawmensah4821` — which is what every screen but their
  /// own profile prints. Empty for an account that has none; see
  /// `core/identity/creator_label.dart`, which is what turns the pair into a
  /// line and is the only thing that should.
  final String photographerUsername;

  final String photographerId;

  /// The photographer's personal avatar — canonical field is `profile_url`
  /// on the nested user/photographer object (same field used everywhere
  /// else a creator's photo appears: listing, search, suggested). Null
  /// when the photographer has no avatar set.
  final String? photographerProfileUrl;

  /// Whether this creator carries the verified badge, so the card can draw the
  /// tick beside their name without asking per card — the feed renders dozens
  /// of names, and a lookup each would be dozens of round trips. Comes from
  /// `verified_by_admin` on the nested user object.
  final bool photographerVerified;

  /// Which kind of verification, and so which mark goes beside the name.
  ///
  /// The category slug an admin assigned. Null is the plain tick, which is
  /// what every verified creator wore before categories existed — see
  /// `VerificationBadges`.
  final String? photographerVerificationCategory;

  final List<EventPicture> pictures;
  final int likes;
  final int dislikes;
  final int commentCount;
  final bool commentsEnabled;

  /// The authenticated user's current reaction: 'like', 'dislike', or null.
  final String? userReaction;

  /// True when the current user already follows this photographer.
  /// Sourced directly from event.user.is_followed in the feed response.
  final bool isFollowed;

  /// Backend-supplied content tags (e.g. ["wedding", "photography", "ghana"]).
  /// Shown as hashtags beneath the event name in the caption area. Always
  /// present (at least `[]`) per `docs/FRONTEND_EVENT_DESCRIPTION_TAGS.md`.
  final List<String> contentTags;

  /// Backend-supplied caption text, max 2000 chars. Always present (at
  /// least `''`) per `docs/FRONTEND_EVENT_DESCRIPTION_TAGS.md` — shown as
  /// the caption body beneath the event name, above the content tags.
  final String description;

  /// The soundtrack the photographer scored this event with, in the order
  /// they chose — the feed plays it in that order.
  ///
  /// Whole track objects rather than ids, which is the backend's deliberate
  /// design (see the note on `Event.music`): the feed can start playing
  /// without resolving anything, and an event scored under one music provider
  /// keeps playing after a move to another.
  ///
  /// Empty for every event nobody scored, which is most of them — an empty
  /// soundtrack is the normal case, not a missing one.
  final List<MusicTrack> music;

  /// The standout comment, when there is one. Null is the ordinary case — see
  /// [TopComment].
  final TopComment? topComment;

  const EventDiscovery({
    required this.id,
    required this.eventName,
    required this.photographerName,
    this.photographerUsername = '',
    required this.photographerId,
    this.photographerProfileUrl,
    this.photographerVerified = false,
    this.photographerVerificationCategory,
    required this.pictures,
    this.likes = 0,
    this.dislikes = 0,
    this.commentCount = 0,
    this.commentsEnabled = true,
    this.userReaction,
    this.isFollowed = false,
    this.contentTags = const [],
    this.description = '',
    this.music = const [],
    this.topComment,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'eventName': eventName,
        'user': {
          'id': photographerId,
          'name': photographerName,
          'username': photographerUsername,
          'is_followed': isFollowed,
          if (photographerProfileUrl != null) 'profile_url': photographerProfileUrl,
          'verified': photographerVerified,
          if (photographerVerificationCategory != null)
            'verification': photographerVerificationCategory,
        },
        'pictures': pictures.map((p) => p.toMap()).toList(),
        'likes': likes,
        'dislikes': dislikes,
        'comment_count': commentCount,
        'comments_enabled': commentsEnabled,
        'content_tags': contentTags,
        'description': description,
        'music': music.map((t) => t.toMap()).toList(),
        if (topComment != null) 'topComment': topComment!.toMap(),
      };

  EventDiscovery copyWith({
    List<EventPicture>? pictures,
    int? likes,
    int? dislikes,
    int? commentCount,
    bool? commentsEnabled,
    String? userReaction,
    bool clearReaction = false,
    bool? isFollowed,
    List<String>? contentTags,
    String? description,
    List<MusicTrack>? music,
    TopComment? topComment,
  }) {
    return EventDiscovery(
      id: id,
      eventName: eventName,
      photographerName: photographerName,
      photographerUsername: photographerUsername,
      photographerId: photographerId,
      photographerProfileUrl: photographerProfileUrl,
      photographerVerified: photographerVerified,
      photographerVerificationCategory: photographerVerificationCategory,
      pictures: pictures ?? this.pictures,
      likes: likes ?? this.likes,
      dislikes: dislikes ?? this.dislikes,
      commentCount: commentCount ?? this.commentCount,
      commentsEnabled: commentsEnabled ?? this.commentsEnabled,
      userReaction:
          clearReaction ? null : (userReaction ?? this.userReaction),
      isFollowed: isFollowed ?? this.isFollowed,
      contentTags: contentTags ?? this.contentTags,
      description: description ?? this.description,
      music: music ?? this.music,
      topComment: topComment ?? this.topComment,
    );
  }

  factory EventDiscovery.fromMap(Map<String, dynamic> json) {
    // Support both wrapped { "event": {...} } and flat item shapes.
    final Map<String, dynamic> event =
        json['event'] is Map<String, dynamic>
            ? json['event'] as Map<String, dynamic>
            : json;
    // User/photographer can be nested under 'user' or 'photographer'.
    final user = (event['user'] as Map<String, dynamic>?) ??
        (event['photographer'] as Map<String, dynamic>?) ??
        {};
    // Pictures can be under 'pictures' or 'images'.
    final rawPics = (event['pictures'] as List<dynamic>?) ??
        (event['images'] as List<dynamic>?) ??
        [];
    final pics = rawPics
        .map((p) => EventPicture.fromMap(p as Map<String, dynamic>))
        .toList();
    final isFollowed = user['is_followed'] == true;
    final rawTags = event['content_tags'] ?? event['contentTags'];
    final contentTags = rawTags is List
        ? rawTags.map((t) => t.toString()).where((t) => t.isNotEmpty).toList()
        : <String>[];
    return EventDiscovery(
      id: event['id']?.toString() ?? '',
      // Event name can be 'eventName' or 'name'.
      eventName: event['eventName']?.toString() ??
          event['name']?.toString() ?? '',
      photographerName: user['name']?.toString() ?? '',
      photographerUsername: user['username']?.toString() ?? '',
      photographerId: user['id']?.toString() ?? '',
      photographerProfileUrl: (user['profile_url'] as String?)?.isNotEmpty == true
          ? user['profile_url'] as String
          : null,
      // `verified` is what the feed sends; `verified_by_admin` is the column's
      // own name and what the profile endpoints answer with. Either is read,
      // so a card built from a profile payload keeps its badge.
      photographerVerified: user['verified'] == true ||
          user['verified_by_admin'] == true,
      photographerVerificationCategory: user['verification']?.toString(),
      pictures: pics,
      likes: (event['likes'] as num?)?.toInt() ?? 0,
      dislikes: (event['dislikes'] as num?)?.toInt() ?? 0,
      commentCount: (event['commentCount'] as num?)?.toInt() ??
          (event['comment_count'] as num?)?.toInt() ?? 0,
      commentsEnabled: event['comments_enabled'] as bool? ?? true,
      isFollowed: isFollowed,
      contentTags: contentTags,
      description: event['description']?.toString() ?? '',
      // Absent on any endpoint that has not been taught to send it, and on
      // every cached feed written before it existed — both parse to empty,
      // which is the same as an unscored event and needs no special case.
      music: MusicTrack.listFrom(event['music']),
      // Absent on most cards by design, and on any cached feed written before
      // this existed. Both parse to null, which is "nothing to show" — the
      // same case the card already handles.
      topComment: TopComment.fromMap(event['topComment'] ?? event['top_comment']),
    );
  }
}
