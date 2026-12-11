/*
{
  id: "",
  eventName: "",
  imageId: "",
  url: "",
  price: "",
  eventDate: "",
  identification: "",
}
*/

import 'package:jperg_app/core/utils/media_transform.dart';

class Photo {
  final String id;
  final String eventId;
  final String eventName;
  final String imageId;
  final String url;
  final String userId;
  final double price;

  /// What kind of number [price] is — the creator's own currency, as the
  /// server stamped it on this photograph when it was uploaded.
  ///
  /// **Never assumed, and that is the whole point.** Every price in this app
  /// was drawn as `GHS`, which was true while the platform was one country
  /// and became a lie the moment a creator priced in dollars: a $10
  /// photograph read as GHS 10, about a fourteenth of it, on a badge nobody
  /// could tell was wrong. Changing where a creator is paid does not
  /// re-denominate photographs already uploaded, so this belongs to the photo
  /// and not to the account. Draw it through `PhotoPriceBadge`, never by
  /// hand. Empty for a server too old to say, which reads as the platform's
  /// home currency.
  final String priceCurrency;

  /// What this costs on an iPhone, in US cents, when its album has been given
  /// an App Store price — and null when it has not.
  ///
  /// **An App Store price point, not an amount**, which is what makes it
  /// exact: the server names a product for it and StoreKit charges that
  /// product, so the figure on the badge is the figure on Apple's sheet. An
  /// album without one is still quoted the old way, by grossing [price] up
  /// and rounding to a rung. Read it through `IosDisplayPrice`, never here —
  /// see the note on that class.
  final int? iosPriceCents;

  /// Given away, on every platform.
  ///
  /// The only per-photo pricing decision there is. An album carries one
  /// price — the App Store price point its creator chose — charged in
  /// dollars on an iPhone and in the creator's own money everywhere else;
  /// this takes one photograph out of it.
  ///
  /// **Not `price == 0`.** That column is no longer what anything charges
  /// for a priced album, and it already holds zero for a great many frames
  /// nobody meant to give away. Free is something a creator chose.
  final bool isFree;

  /// The App Store product that charges [iosPriceCents], as the server named
  /// it. Null together with it.
  ///
  /// **Taken from the payload rather than built from the cents here.** A
  /// product id is a name Apple holds, and the one thing worse than not
  /// knowing it is guessing it: an id that looks right is an id StoreKit has
  /// never heard of, and the symptom is a badge that silently never shows
  /// Apple's own price. The server owns the naming — see `product_id` in
  /// main/app/services/ios_iap.py.
  final String? iosProductId;
  final String eventDate;
  late String? identification;
  final bool isPublic;

  /// Denormalized counts from the server response (zero extra queries).
  final int likeCount;
  final int commentCount;

  /// Whether the currently logged-in user has liked this photo.
  final bool isLikedByUser;

  /// The owner's engagement switch for this picture. False silences comments
  /// *and* reactions on it — see CardInteractionBar.reactionsEnabled.
  ///
  /// Defaults true: a payload that omits the field predates the setting, and
  /// the server's own default is enabled.
  final bool commentsEnabled;

  /// 'image' or 'video' — matches the server's media_type field.
  final String mediaType;

  /// Server-side pixel dimensions. Null for legacy records.
  final int? width;
  final int? height;

  /// The pre-sized copies that exist for this photo, and the stand-in to paint
  /// until one lands — see [ImageLadder].
  final int? derivativesVersion;
  final String? blurhash;

  /// Duration in seconds (video only). Null for photos.
  final double? durationSeconds;

  /// Display name of the photographer who shot the event. Empty when the
  /// endpoint that produced this record doesn't embed the event's owner.
  ///
  /// **For their own profile.** Everywhere else prints
  /// [photographerUsername]; see `core/identity/creator_label.dart`.
  final String photographerName;

  /// Their handle — `yawmensah4821`. Empty for an account that has none, and
  /// for an endpoint that does not embed the owner.
  final String photographerUsername;

  /// Whether this creator carries the verified tick, and which kind.
  ///
  /// **Wherever the name goes, the tick goes.** A badge that appears on the
  /// feed and not in the viewer reads as the badge being unreliable rather
  /// than absent. The category decides which mark is drawn — see
  /// `VerifiedBadge` and the server's `app/utils/verification_badges.py`;
  /// null is the plain tick, which is what every creator verified before
  /// categories existed still wears.
  final bool photographerVerified;
  final String? photographerVerificationCategory;

  /// Photographer's avatar. See the `profile_url` contract — `profile_url`
  /// is canonical, the legacy `profile` array is only a fallback.
  final String photographerAvatarUrl;

  /// Where the event took place, e.g. "Accra". Empty when unknown.
  final String location;

  /// Whether the user has already bought this photo. Sent by
  /// `GET /client/my-photos`; false for endpoints that don't report it.
  final bool isPurchased;

  /// Whether this person has answered "is this you?" for this photo yet —
  /// 'pending' or 'confirmed'. ('rejected' never arrives: the server filters
  /// those out of every read.)
  ///
  /// Empty when the endpoint that produced this record does not track review
  /// state, in which case nothing may be marked "not me" — see [isPendingReview].
  final String reviewStatus;

  /// Still awaiting an answer, so it can still be marked "not me".
  ///
  /// A photo already confirmed is settled: the person has said it is them, and
  /// re-offering the question on every visit to the album invites them to
  /// undo an answer they were never asked to revisit.
  bool get isPendingReview => reviewStatus == 'pending';

  /// Server's answer, where it sends one — `my-photos` `isMine`.
  final bool? _isMine;

  /// Whether recognition put this photo in front of the viewer, as opposed to
  /// it being here because the event is public.
  ///
  /// `my-photos` returns both kinds in one list, and only these may be claimed
  /// as "you": preselecting a stranger's public photo in the review album asks
  /// someone to buy a picture nobody said they were in.
  ///
  /// Falls back to the review state when the server sends no flag, which says
  /// the same thing — an identification row exists for this person, or it does
  /// not, and only the rows carry a status.
  bool get isMine => _isMine ?? reviewStatus.isNotEmpty;

  /// When the face-match that surfaced this photo was recorded. Null outside
  /// the recognition endpoints.
  final DateTime? identifiedAt;

  double? get aspectRatio => (width != null && height != null && height! > 0)
      ? width! / height!
      : null;

  /// True for a clip. `media_type` is the server's answer, but not every
  /// endpoint sends it — where it's missing the url still gives it away, and
  /// without this such a record loses its play badge and opens in the photo
  /// viewer instead of the player.
  bool get isVideo => mediaType == 'video' || MediaTransform.isVideoUrl(url);

  /// What to hand [MediaTransform.image] so it fetches a stored rung rather
  /// than the full-resolution original — see [ImageLadder].
  ImageLadder get ladder =>
      ImageLadder(version: derivativesVersion, sourceWidth: width);

  /// [eventDate] parsed for date filtering/sorting. Null when the server
  /// sent an empty or non-ISO value.
  DateTime? get eventDateTime => DateTime.tryParse(eventDate);

  /// Best available "when" for a found photo: when the event happened, or
  /// failing that when the match was made. Used by the Found tab's date
  /// filter, which must still work for events with no date on record.
  DateTime? get foundDate => eventDateTime ?? identifiedAt;

  Photo(this.id, this.eventName, this.imageId, this.url, this.userId,
      this.price, this.eventDate, this.identification, this.isPublic,
      {this.eventId = '',
      this.priceCurrency = '',
      this.iosPriceCents,
      this.isFree = false,
      this.iosProductId,
      this.likeCount = 0,
      this.commentCount = 0,
      this.isLikedByUser = false,
      this.commentsEnabled = true,
      this.mediaType = 'image',
      this.width,
      this.height,
      this.derivativesVersion,
      this.blurhash,
      this.durationSeconds,
      this.photographerName = '',
      this.photographerUsername = '',
      this.photographerVerified = false,
      this.photographerVerificationCategory,
      this.photographerAvatarUrl = '',
      this.location = '',
      this.isPurchased = false,
      this.reviewStatus = '',
      bool? isMine,
      this.identifiedAt})
      : _isMine = isMine;

  /// Narrows [value] to a string map, or null when it's absent/another type.
  static Map<String, dynamic>? _map(dynamic value) =>
      value is Map<String, dynamic> ? value : null;

  /// First non-empty string found under [keys] across [sources], in order.
  static String _pick(List<Map<String, dynamic>> sources, List<String> keys) {
    for (final source in sources) {
      for (final key in keys) {
        final v = source[key];
        if (v != null && v.toString().isNotEmpty) return v.toString();
      }
    }
    return '';
  }

  /// Whether any of [sources] says this creator is verified.
  ///
  /// Two spellings, because two things send it: `verified` is what the feed
  /// shapes, `verified_by_admin` is the column's own name and is what
  /// `verification_badges.fields` emits. A reader that knew only one of them
  /// drew a plain row for a verified creator on half the screens.
  static bool _verifiedOf(List<Map<String, dynamic>?> sources) {
    for (final source in sources) {
      if (source == null) continue;
      if (source['verified'] == true || source['verified_by_admin'] == true) {
        return true;
      }
    }
    return false;
  }

  /// Which kind of verification, or null for the plain tick.
  static String? _verificationCategoryOf(List<Map<String, dynamic>?> sources) {
    for (final source in sources) {
      if (source == null) continue;
      final raw = source['verification'] ?? source['verification_category'];
      final value = raw?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  /// Photographer avatar, honouring the `profile_url`-over-`profile[]`
  /// contract used across the main API.
  static String _avatarOf(Map<String, dynamic> user) {
    final url = _pick([user], ['profile_url', 'profileUrl', 'avatar', 'image']);
    if (url.isNotEmpty) return url;
    final legacy = user['profile'];
    if (legacy is List && legacy.isNotEmpty) return legacy.first.toString();
    return '';
  }

  /// Deserializes one picture record from the client endpoints —
  /// `GET /client/my-photos` (face recognitions) and
  /// `POST /client/dashboard` (purchased photos).
  ///
  /// The two differ in shape: dashboard nests the picture under a `picture`
  /// key, my-photos returns the picture's fields at the top level with the
  /// `event` / photographer alongside. Both are handled by treating the item
  /// itself as the picture when there's no `picture` wrapper. Every lookup is
  /// defensive — a partial payload yields empty strings and zero counts
  /// rather than throwing.
  factory Photo.fromMap(Map<String, dynamic> json) {
    final picture = _map(json['picture']) ?? json;
    final event = _map(json['event']) ??
        _map(picture['event']) ??
        const <String, dynamic>{};
    // my-photos nests the photographer inside the event; older shapes put it
    // at the top level or under `user`.
    final user = _map(event['photographer']) ??
        _map(json['photographer']) ??
        _map(json['user']) ??
        _map(event['user']) ??
        const <String, dynamic>{};

    final mediaType = _pick([picture], ['media_type', 'mediaType']);
    final identified =
        _pick([json, picture], ['identifiedAt', 'identified_at']);

    return Photo(
      _pick([picture, json], ['id', 'pictureId']),
      _pick([event, picture, json], ['eventName', 'name']),
      _pick([picture, json], ['imageId']),
      _pick([picture, json], ['url']),
      // Never fall back to `event.id` here — that's the event, not its owner.
      _pick([event], ['userId']).isNotEmpty
          ? _pick([event], ['userId'])
          : _pick([user], ['id']),
      (picture['price'] as num?)?.toDouble() ?? 0.0,
      // `photoDate` is the photo's own shoot date and is what the server's
      // dateRange filter matches on — prefer it over the event's date.
      _pick([picture, json, event], ['photoDate', 'eventDate', 'createdAt']),
      picture['identification']?.toString(),
      (picture['public'] ?? json['public'] ?? false) as bool,
      // Same trap in reverse: `picture.id` is the photo, so only read a bare
      // `id` off the event object.
      eventId: _pick([event], ['id']).isNotEmpty
          ? _pick([event], ['id'])
          : _pick([picture, json], ['eventId']),
      priceCurrency:
          (picture['priceCurrency'] ?? json['priceCurrency'])?.toString() ?? '',
      iosPriceCents: (picture['iosPriceCents'] as num?)?.toInt(),
      isFree: (picture['isFree'] ?? json['isFree'] ?? false) as bool,
      iosProductId: picture['iosProductId']?.toString(),
      likeCount: (picture['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (picture['commentCount'] as num?)?.toInt() ?? 0,
      isLikedByUser: (picture['isLikedByUser'] ?? false) as bool,
      commentsEnabled: (picture['comments_enabled'] ??
          picture['commentsEnabled'] ??
          true) as bool,
      mediaType: mediaType.isEmpty ? 'image' : mediaType,
      width: (picture['width'] as num?)?.toInt(),
      height: (picture['height'] as num?)?.toInt(),
      derivativesVersion: ((picture['derivativesVersion'] ??
              picture['derivatives_version']) as num?)
          ?.toInt(),
      blurhash: picture['blurhash']?.toString(),
      durationSeconds:
          ((picture['durationSeconds'] ?? picture['duration_seconds']) as num?)
              ?.toDouble(),
      photographerName:
          _pick([user, event], ['name', 'userName', 'photographerName']),
      photographerUsername:
          _pick([user, event], ['username', 'photographerUsername']),
      // `verified` is what the feed sends and `verified_by_admin` is the
      // column's own name; both turn up, so both are read.
      photographerVerified: _verifiedOf([user, event, json]),
      photographerVerificationCategory:
          _verificationCategoryOf([user, event, json]),
      photographerAvatarUrl: _avatarOf(user),
      location: _pick([event], ['location', 'city', 'venue']),
      isPurchased:
          (json['isPurchased'] ?? json['is_purchased'] ?? false) as bool,
      reviewStatus:
          (json['reviewStatus'] ?? json['review_status'] ?? '').toString(),
      // Null on a server that doesn't send it, which [isMine] then reads off
      // the review state instead.
      isMine: (json['isMine'] ?? json['is_mine']) as bool?,
      identifiedAt: identified.isEmpty ? null : DateTime.tryParse(identified),
    );
  }

  factory Photo.fromMap2(Map<String, dynamic> json) {
    final event = _map(json['event']) ?? const <String, dynamic>{};
    final user = _map(event['user']) ?? const <String, dynamic>{};
    return Photo(
      json["id"],
      json["event"]["eventName"],
      json["imageId"],
      json["url"],
      json['event']["userId"] ?? '',
      (json["price"] as num?)?.toDouble() ?? 0.0,
      json["event"]["eventDate"] ?? '',
      json["identification"],
      json['public'] ?? false,
      eventId: json["event"]["id"]?.toString() ?? '',
      priceCurrency: json['priceCurrency']?.toString() ?? '',
      iosPriceCents: (json['iosPriceCents'] as num?)?.toInt(),
      isFree: (json['isFree'] ?? false) as bool,
      iosProductId: json['iosProductId']?.toString(),
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      isLikedByUser: json['isLikedByUser'] as bool? ?? false,
      commentsEnabled:
          (json['comments_enabled'] ?? json['commentsEnabled'] ?? true) as bool,
      mediaType:
          (json['media_type'] ?? json['mediaType'] as String?) ?? 'image',
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      derivativesVersion:
          ((json['derivativesVersion'] ?? json['derivatives_version']) as num?)
              ?.toInt(),
      blurhash: json['blurhash']?.toString(),
      durationSeconds:
          ((json['durationSeconds'] ?? json['duration_seconds']) as num?)
              ?.toDouble(),
      photographerName:
          _pick([user, event], ['name', 'userName', 'photographerName']),
      photographerUsername:
          _pick([user, event], ['username', 'photographerUsername']),
      // `verified` is what the feed sends and `verified_by_admin` is the
      // column's own name; both turn up, so both are read.
      photographerVerified: _verifiedOf([user, event, json]),
      photographerVerificationCategory:
          _verificationCategoryOf([user, event, json]),
      photographerAvatarUrl: _avatarOf(user),
      location: _pick([event], ['location', 'city', 'venue']),
      // Was omitted, so every photo from the search-images stream claimed to
      // be unowned and went on quoting a price to whoever had already bought
      // it. See Photo.fromMap, which has always read this.
      isPurchased:
          (json['isPurchased'] ?? json['is_purchased'] ?? false) as bool,
    );
  }
  Map<String, dynamic> toJson() => {
        "id": id,
        "eventName": eventName,
        "imageId": imageId,
        "url": url,
        "userId": userId,
        "price": price,
        "priceCurrency": priceCurrency,
        "iosPriceCents": iosPriceCents,
        "isFree": isFree,
        "iosProductId": iosProductId,
        "eventDate": eventDate,
        "identification": identification,
      };

  //serialization
  @override
  String toString() {
    return "{ id: $id, eventName: $eventName, imageId: $imageId, url: $url,userId: $userId"
        "price: $price, eventDate: $eventDate, identification: $identification}";
  }
}
