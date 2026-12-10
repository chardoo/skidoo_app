import 'package:jperg_app/core/common/widgets/verification_badges.dart';

/// The tag vocabulary shipped with the build.
///
/// A first-launch and offline fallback only — /config is the source of truth,
/// because it is also what the web portal reads when a photographer tags an
/// album, and the two matching is the entire point. Keep in step with
/// `picco-v2/src/services/contentTags.ts` and the seed in main's
/// `f1a2b3c4d5e6_content_tag_vocabulary` migration.
const List<String> kContentTagFallback = [
  // Occasions — what an album usually is
  'Wedding', 'Birthday', 'Funeral', 'Graduation', 'Naming Ceremony',
  'Anniversary', 'Engagement', 'Baby Shower', 'Bridal Shower',
  'Festival', 'Concert', 'Party', 'Conference', 'Corporate', 'Church',
  'Sports', 'Fashion Show', 'Award Show', 'Culture', 'Traditional',
  // Genres — what somebody photographs, or wants to look at
  'Portrait', 'Landscape', 'Nature', 'Wildlife', 'Street', 'Travel',
  'Architecture', 'Food', 'Documentary', 'Lifestyle', 'Fashion',
  'Macro', 'Aerial', 'Night', 'Fine Art', 'Photojournalism', 'Abstract',
  'Animals', 'Aviation', 'Technology',
];

/// App-wide configuration controlled by the super admin.
class AppConfig {
  const AppConfig({
    this.adsEnabled = true,
    this.requestsEnabled = true,
    this.adsEveryNEvents = 10,
    this.requestsEveryNEvents = 20,
    this.feedSlideIntervalSeconds = 3,
    this.commentsEnabled = true,
    this.minCampaignBudgetGhs = 30.0,
    this.feedbackEnabled = true,
    this.feedbackPromptAfterSessions = 3,
    this.feedbackPromptAfterDays = 2,
    this.feedbackPromptRepeatDays = 90,
    this.contentTags = kContentTagFallback,
    this.premiumName = 'Premium',
    this.premiumEnabled = false,
    this.premiumDeliveryHours = 48,
    this.iosPhotoIapEnabled = true,
    this.iosPriceMarkupPercent = 0,
    this.iosCommissionBuyerSharePercent = 100,
    this.iosPriceRungs = const [],
    this.iosFxRates = const {},
    this.verificationBadges = const [],
  });

  /// Whether ad slots appear in the home feed.
  final bool adsEnabled;

  /// Whether request slots appear in the home feed.
  final bool requestsEnabled;

  /// Insert an ad after every N events (e.g. 10 → ad at position 10, 20, …).
  final int adsEveryNEvents;

  /// Insert a request after every N events (e.g. 20 → request at position 20, 40, …).
  final int requestsEveryNEvents;

  /// How long a feed card holds on one photo before sliding to the next by
  /// itself. The slide stops at the third photo, where "Explore event photos"
  /// takes over, so this paces an introduction to an album rather than running
  /// a slideshow.
  ///
  /// Zero switches it off and leaves every card swipe-only.
  final int feedSlideIntervalSeconds;

  /// Global kill switch — hides comment input on all cards when false.
  final bool commentsEnabled;

  /// Minimum total campaign budget in GHS.
  final double minCampaignBudgetGhs;

  /// Whether the app ever asks somebody what they think of it.
  final bool feedbackEnabled;

  /// How many launches before the question is worth asking. The point is to
  /// ask somebody who has actually used the app rather than somebody who has
  /// just seen a sign-up screen.
  final int feedbackPromptAfterSessions;

  /// And how many days. Both have to be met — five launches in one evening is
  /// somebody trying the app out, not somebody with an opinion of it.
  final int feedbackPromptAfterDays;

  /// How long before asking again somebody who said "not now". Long enough
  /// that the answer is respected rather than merely deferred.
  final int feedbackPromptRepeatDays;

  /// The one tag vocabulary — the words this screen offers as interests, and
  /// the words a photographer picks from when tagging an album.
  ///
  /// They have to be the same words. They were not: interests came from a
  /// hardcoded list of photography genres here, while album tags were a
  /// free-text box in the web portal, so photographers typed what the event
  /// was — "Ga state", "Ghana weddings", "Homowo". Two vocabularies describing
  /// different things, and the content half of the feed matched almost nothing
  /// as a result.
  ///
  /// Served from /config so it cannot drift again. This app alone had shipped
  /// two lists that disagreed with each other, one saying "Portraits" and the
  /// other "Portrait".
  final List<String> contentTags;

  /// What the premium creator tier is called, and whether it exists.
  ///
  /// Served rather than shipped because the name is still being decided: a
  /// build that hardcoded it would label a card one thing while the server and
  /// the admin panel said another. The default is the generic word, so a build
  /// that reaches a server too old to send one still reads sensibly.
  final String premiumName;
  final bool premiumEnabled;

  /// The window a member promises to deliver inside.
  ///
  /// On the card so the badge can say what it actually means: a photographer
  /// scanning the feed learns the promise from the card rather than having to
  /// have read the rules page.
  final int premiumDeliveryHours;

  /// Whether photographs on an iPhone are bought through the App Store.
  ///
  /// Off, and iPhone photo checkout falls back to Paystack like every other
  /// platform. Thrown in the admin panel, so it can move while the app is
  /// running — see `core/purchase/photo_checkout.dart`, which treats this as
  /// which rail to *try* rather than as the answer. The server decides, and
  /// refuses a checkout on the wrong rail with the right one named, so a stale
  /// copy of this costs one round trip rather than a purchase that cannot
  /// complete.
  ///
  /// **Defaults to true**, which is also what it falls back to when `/config`
  /// cannot be reached: the rail Apple requires is the safe guess, and
  /// quietly sending iPhone buyers to Paystack is what gets an app rejected.
  final bool iosPhotoIapEnabled;

  /// The share Apple takes of an App Store purchase, which an iOS basket is
  /// grossed up by. Carried so a checkout screen can explain why the total is
  /// not the sum of the prices on the photos; the figure itself always comes
  /// from the server's quote, never from arithmetic done here.
  final int iosPriceMarkupPercent;

  /// How much of that commission the **buyer** carries, as a percentage.
  ///
  /// The remainder comes off what the creator is credited. 100 grosses the
  /// price all the way up and leaves the creator whole; 0 charges the asked
  /// price and takes Apple's cut out of their earnings; 50 splits it.
  ///
  /// Every price drawn on an iPhone depends on this, because the gross-up is
  /// `commission x buyerShare` and not the commission alone — see
  /// [IosDisplayPrice]. Reading only the commission is how a badge came to say
  /// GHS 7 over a charge of GHS 5.52.
  ///
  /// **Defaults to 100**, matching the column, so a server too old to send it
  /// behaves as this platform did before the split existed.
  final int iosCommissionBuyerSharePercent;

  /// Apple's price points, in US cents, ascending — `ios_iap.RUNGS`.
  ///
  /// **The percentages alone cannot say what Apple will charge.** A basket is
  /// charged the rung *above* its grossed-up total, because Apple sells price
  /// points rather than amounts, so a price drawn from the commission alone
  /// lands about a cedi under the real one: GHS 50 reads as GHS 58.82 and
  /// rings up at GHS 59.85. Both numbers are defensible, they disagree, and
  /// the person holding the phone has no way to reconcile them.
  ///
  /// Generated from Apple's live catalogue on the server, not from arithmetic,
  /// so there is no rule to apply instead of the list. Empty from a server too
  /// old to send it, and [IosDisplayPrice] then shows the grossed-up figure as
  /// it did before — under the charge, but never over it.
  final List<int> iosPriceRungs;

  /// What each kind of verified creator's mark looks like.
  ///
  /// A creator carries only their category's slug, so this is what turns it
  /// into a glyph and a colour. Empty until `/config` answers, which means
  /// the plain tick for everybody — see `VerificationBadges`.
  final List<VerificationBadge> verificationBadges;

  /// What one unit of a pricing currency is worth in US dollars — the rate
  /// that reaches the ladder above. `{'GHS': 0.065}` is 6.5 US cents a cedi.
  ///
  /// Administered on the server, never fetched live, so a price quoted here
  /// is one somebody can reproduce. Empty means no currency can be converted
  /// and prices are left as the creator set them.
  final Map<String, double> iosFxRates;

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final data = json['data'] is Map<String, dynamic>
        ? json['data'] as Map<String, dynamic>
        : json;
    return AppConfig(
      adsEnabled: data['ads_enabled'] as bool? ?? true,
      requestsEnabled: data['requests_enabled'] as bool? ?? true,
      adsEveryNEvents: (data['ads_every_n_events'] as num?)?.toInt() ?? 10,
      requestsEveryNEvents:
          (data['requests_every_n_events'] as num?)?.toInt() ?? 20,
      feedSlideIntervalSeconds:
          (data['feed_slide_interval_seconds'] as num?)?.toInt() ?? 3,
      commentsEnabled: data['comments_enabled'] as bool? ?? true,
      minCampaignBudgetGhs:
          (data['min_campaign_budget_ghs'] as num?)?.toDouble() ?? 30.0,
      feedbackEnabled: data['feedback_enabled'] as bool? ?? true,
      feedbackPromptAfterSessions:
          (data['feedback_prompt_after_sessions'] as num?)?.toInt() ?? 3,
      feedbackPromptAfterDays:
          (data['feedback_prompt_after_days'] as num?)?.toInt() ?? 2,
      feedbackPromptRepeatDays:
          (data['feedback_prompt_repeat_days'] as num?)?.toInt() ?? 90,
      contentTags: () {
        final raw = data['content_tags'];
        if (raw is List && raw.isNotEmpty) {
          return raw.map((t) => t.toString()).toList(growable: false);
        }
        return kContentTagFallback;
      }(),
      // Nested, because the server sends the tier as one object — see
      // `/config` in main. A server too old to send it leaves the defaults,
      // which read as "no such tier".
      premiumName: () {
        final premium = data['premium'];
        final name = premium is Map<String, dynamic> ? premium['name'] : null;
        return name is String && name.trim().isNotEmpty ? name : 'Premium';
      }(),
      premiumEnabled: () {
        final premium = data['premium'];
        return premium is Map<String, dynamic> && premium['enabled'] == true;
      }(),
      premiumDeliveryHours: () {
        final premium = data['premium'];
        final hours =
            premium is Map<String, dynamic> ? premium['delivery_hours'] : null;
        return (hours as num?)?.toInt() ?? 48;
      }(),
      // True when absent, matching the field's own default: a server too old
      // to send this is one where photos were only ever sold through IAP.
      iosPhotoIapEnabled: data['ios_photo_iap_enabled'] as bool? ?? true,
      iosPriceMarkupPercent:
          (data['ios_price_markup_percent'] as num?)?.toInt() ?? 0,
      iosCommissionBuyerSharePercent:
          (data['ios_commission_buyer_share_percent'] as num?)?.toInt() ?? 100,
      // Sorted on arrival rather than trusted: the snap walks the list and
      // takes the first rung at or above the target, which silently returns
      // the wrong one if the server ever sends them out of order.
      iosPriceRungs: ((data['ios_price_rungs'] as List?) ?? const [])
          .map((v) => (v as num).toInt())
          .where((v) => v > 0)
          .toList()
        ..sort(),
      iosFxRates: ((data['ios_fx_rates'] as Map?) ?? const {}).map(
        (k, v) => MapEntry(k.toString().toUpperCase(),
            (v as num).toDouble()),
      ),
      verificationBadges: ((data['verification_badges'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => VerificationBadge.fromJson(m.cast<String, dynamic>()))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'ads_enabled': adsEnabled,
        'requests_enabled': requestsEnabled,
        'ads_every_n_events': adsEveryNEvents,
        'requests_every_n_events': requestsEveryNEvents,
        'feed_slide_interval_seconds': feedSlideIntervalSeconds,
        'comments_enabled': commentsEnabled,
        'min_campaign_budget_ghs': minCampaignBudgetGhs,
        'feedback_enabled': feedbackEnabled,
        'feedback_prompt_after_sessions': feedbackPromptAfterSessions,
        'feedback_prompt_after_days': feedbackPromptAfterDays,
        'feedback_prompt_repeat_days': feedbackPromptRepeatDays,
        'content_tags': contentTags,
        'ios_photo_iap_enabled': iosPhotoIapEnabled,
        'ios_price_markup_percent': iosPriceMarkupPercent,
        'ios_commission_buyer_share_percent': iosCommissionBuyerSharePercent,
        'ios_price_rungs': iosPriceRungs,
        'ios_fx_rates': iosFxRates,
      };

  AppConfig copyWith({
    bool? adsEnabled,
    bool? requestsEnabled,
    int? adsEveryNEvents,
    int? requestsEveryNEvents,
    int? feedSlideIntervalSeconds,
    bool? commentsEnabled,
    double? minCampaignBudgetGhs,
    List<String>? contentTags,
    bool? iosPhotoIapEnabled,
    int? iosPriceMarkupPercent,
    int? iosCommissionBuyerSharePercent,
    List<int>? iosPriceRungs,
    Map<String, double>? iosFxRates,
  }) {
    return AppConfig(
      adsEnabled: adsEnabled ?? this.adsEnabled,
      requestsEnabled: requestsEnabled ?? this.requestsEnabled,
      adsEveryNEvents: adsEveryNEvents ?? this.adsEveryNEvents,
      requestsEveryNEvents: requestsEveryNEvents ?? this.requestsEveryNEvents,
      feedSlideIntervalSeconds:
          feedSlideIntervalSeconds ?? this.feedSlideIntervalSeconds,
      commentsEnabled: commentsEnabled ?? this.commentsEnabled,
      minCampaignBudgetGhs: minCampaignBudgetGhs ?? this.minCampaignBudgetGhs,
      contentTags: contentTags ?? this.contentTags,
      iosPhotoIapEnabled: iosPhotoIapEnabled ?? this.iosPhotoIapEnabled,
      iosPriceMarkupPercent:
          iosPriceMarkupPercent ?? this.iosPriceMarkupPercent,
      iosCommissionBuyerSharePercent: iosCommissionBuyerSharePercent ??
          this.iosCommissionBuyerSharePercent,
      iosPriceRungs: iosPriceRungs ?? this.iosPriceRungs,
      iosFxRates: iosFxRates ?? this.iosFxRates,
    );
  }
}
