import 'package:jperg_app/core/purchase/photo_ownership.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// Which reactions the Found viewer's rail offers for one photo.
///
/// Two rules, and they are not the same rule. Everywhere the viewer is reached
/// from someone's *work* — discovery, search, a profile's grids, a shared
/// `/p/` link — the rail is what it has always been. Reached from **Found
/// you**, where the photo is of the viewer and may be something they have not
/// paid for, what it offers depends on the photo:
///
/// | | share | send | like + comment | download |
/// |---|---|---|---|---|
/// | free · private     | yes | yes | —   | yes |
/// | free · public      | yes | yes | yes | yes |
/// | paid · unbought    | —   | —   | —   | —   |
/// | paid · bought · private | yes | yes | —   | yes |
/// | paid · bought · public  | yes | yes | yes | yes |
///
/// Download is drawn by the bar across the bottom of the photo rather than by
/// the rail — see [anyInBar]. Everything else, sharing included, stays on the
/// rail with the other engagements. This class decides *whether* each is
/// offered; where it is drawn is the widgets' business.
///
/// The three things that decide it:
///
/// * **Unbought and priced** offers nothing at all — no rail, not one glyph.
///   Passing a photo on, writing it to the phone, or reacting to it are things
///   you do with a photo that is yours. There is nothing to do with this one
///   but buy it.
/// * **Like and comment are public-only.** A private photo has no audience to
///   react in front of — the thread would be the viewer talking to themselves.
///   The owner's comment switch is a narrower thing and closes the thread
///   alone: people may still like a photo nobody is allowed to discuss.
/// * **Download follows the price alone.** A photo of the viewer that costs
///   nothing is theirs: there is no transaction to complete, so there is
///   nothing to withhold the file behind. Priced photos never reach the
///   question — the row above turns them away unbought. Found you is the only
///   surface in the app that draws the download at all: see
///   [FoundPhotoActions.unrestricted].
///
/// The bookmark is deliberately absent from every row. Saving a photo is
/// offered on the screens that show someone's *work* — discovery, search, a
/// profile grid, a shared link, the fullscreen viewer — where the rail is
/// [FoundPhotoActions.unrestricted]. Found you is a different surface: these
/// are photos of the viewer, gated on what they have paid for, and the
/// question there is whether to buy rather than whether to keep a reference.
///
/// None of this reaches any other page. Every entry point that is not Found
/// you builds [FoundPhotoActions.unrestricted] and is untouched by the rules
/// above.
class FoundPhotoActions {
  const FoundPhotoActions._({
    required this.like,
    required this.comment,
    required this.commentsDisabled,
    required this.save,
    required this.share,
    required this.download,
    required this.isPublic,
  });

  /// Every entry point that isn't Found you: like, comment, bookmark, share
  /// and send. The owner's switch closes the thread; the heart stays.
  ///
  /// **The download follows the purchase, not the screen.** It used to be a
  /// flat false here, on the reasoning that these surfaces show someone else's
  /// work and there is no purchase behind any of it — so a download would hand
  /// out a photographer's photo for free.
  ///
  /// The first half is right and the second is not. A photo somebody bought is
  /// theirs wherever they are looking at it, and two of these surfaces are
  /// full of them: the profile's Purchased grid is nothing else, and its Saved
  /// grid holds anything they bookmarked, bought or not. Refusing the download
  /// there told a paying customer to go and find the photo on another screen
  /// to get the file they had already paid for.
  ///
  /// So [keepable] decides it, and it defaults to false: a caller that passes
  /// nothing offers no download, which is what a surface with no opinion
  /// should do.
  ///
  /// **Bought is not the only way to be keepable.** It was, and that made a
  /// photograph the creator is *giving away* the one thing on these screens
  /// you could look at and not keep — the same contradiction Found you had
  /// and fixed. `photoIsKeepable` is the whole rule, and it is the same two
  /// cases the server lets the bytes out for.
  const FoundPhotoActions.unrestricted({
    required bool commentsEnabled,
    this.isPublic = true,
    bool keepable = false,
  })  : like = true,
        comment = commentsEnabled,
        commentsDisabled = !commentsEnabled,
        save = true,
        share = true,
        download = keepable;

  /// The Found-you rules, applied to [photo].
  ///
  /// [purchased] is the same fact as [Photo.isPurchased] arriving by another
  /// route: only two endpoints put that flag on a picture, so a photo reached
  /// any other way says false whether or not it was bought. Either is enough.
  factory FoundPhotoActions.forFoundPhoto(
    Photo photo, {
    bool purchased = false,
  }) {
    final bought = photo.isPurchased || purchased;
    // Free needs no transaction to be the viewer's; priced does. Asked of
    // [photoCostsNothing] rather than of `price`, which an album priced with
    // an App Store price point leaves at zero — reading it here unlocked
    // every photo in every priced album.
    final unlocked = photoCostsNothing(photo) || bought;
    if (!unlocked) return const FoundPhotoActions.none();

    return FoundPhotoActions._(
      // Public is the test, not the comment switch. Closing the thread is the
      // owner saying "no discussion", which is not the same as "no reactions"
      // — see [like].
      like: photo.isPublic,
      comment: photo.commentsEnabled && photo.isPublic,
      // Only where the *owner* closed the thread. A private photo shows no
      // comment glyph at all, crossed or otherwise: it has no audience by
      // rule rather than by anyone's decision, and marking every private
      // photo "comments disabled" would be noise about a thread that was
      // never on offer.
      commentsDisabled: !photo.commentsEnabled && photo.isPublic,
      // Bookmarking belongs to the screens that show someone's work, not to
      // Found you — see the class doc.
      save: false,
      share: true,
      // Every photo that gets this far is the viewer's to keep: the gate above
      // let it through because it costs nothing or because they bought it, and
      // those are the only two ways to be here.
      //
      // So there is nothing left to test. This used to ask for a claim on top
      // — a `PaidImage` row or a bookmark — before it would hand over a free
      // *public* photo, which made a photo of you that the photographer is
      // giving away the one thing on this screen you could look at and not
      // keep. Worse, Found you does not draw the bookmark (see [save]), so the
      // claim it wanted could not be made from the screen that wanted it: the
      // button was earned somewhere else or never.
      //
      // A priced photo cannot reach here unbought at all.
      download: true,
      isPublic: photo.isPublic,
    );
  }

  /// A rail with nothing on it. The stage renders no rail at all rather than
  /// an empty column — see [any].
  const FoundPhotoActions.none()
      : like = false,
        comment = false,
        commentsDisabled = false,
        save = false,
        share = false,
        download = false,
        // Nothing is offered, so nothing is placed. True rather than false
        // only because [engagementsAtBottom] would otherwise claim a bottom
        // row for a photo with no actions at all.
        isPublic = true;

  /// The heart, live.
  ///
  /// Deliberately not tied to the comment switch. Turning comments off is the
  /// owner declining a conversation — it says nothing about whether people may
  /// react, and taking the heart away with it left a photo somebody liked
  /// yesterday with no way to like it today and no explanation for either.
  final bool like;

  /// The comment glyph, live.
  final bool comment;

  /// The comment glyph drawn unavailable, in place of [comment]. Never true at
  /// the same time as it.
  final bool commentsDisabled;

  /// Bookmark into the user's saved items. Not a download — see [download].
  final bool save;

  /// External share (OS sheet, always carrying the photo's deep link) and the
  /// in-app DM picker. They travel together: both are the viewer passing the
  /// photo on, and no rule here has ever wanted one without the other.
  final bool share;

  /// Write the file to the phone.
  final bool download;

  /// Whether anyone but the viewer can see this photo. Decides *where* the
  /// engagements are drawn rather than which of them exist — see
  /// [engagementsAtBottom].
  final bool isPublic;

  bool get any =>
      like || comment || commentsDisabled || save || share || download;

  /// Every engagement, wherever it ends up being drawn: the heart, the thread,
  /// the bookmark and passing the photo on. Not the download, which is not an
  /// engagement — see [download].
  bool get anyEngagement =>
      like || comment || commentsDisabled || save || share;

  /// Whether the engagements belong in the bottom bar instead of the rail.
  ///
  /// **A private photo with no reactions on it.** Both halves matter:
  ///
  /// * Private, because that is the case this exists for — in Found you a
  ///   private photo can be neither liked nor discussed (see [like]), so its
  ///   rail comes down to passing the photo on. A vertical rail holding one
  ///   glyph is a column only in name, and it costs the right-hand edge of a
  ///   photograph to draw.
  /// * And no reactions, because that is *why* it is worth moving. A private
  ///   photo on a screen that shows someone's work still has the full set —
  ///   heart, thread, bookmark, share, each with a count — and four counted
  ///   actions laid beside the photographer's name is not a bar, it is an
  ///   overflowing row. Those keep the rail.
  ///
  /// So this is not "private photos move"; it is "a rail with nothing to react
  /// with is not a rail". Public photos are untouched either way.
  bool get engagementsAtBottom =>
      !isPublic && !like && !comment && !commentsDisabled;

  /// What the vertical rail down the right edge draws.
  ///
  /// Empty for a private photo, whose engagements moved to the bar.
  bool get anyInRail => anyEngagement && !engagementsAtBottom;

  /// What the bottom bar draws, beside the photographer's name.
  ///
  /// The download always — it is the one action that takes the file off the
  /// platform, and it sits next to the name of whoever took it. Plus the
  /// engagements, on a private photo that has any.
  bool get anyInBar => download || (anyEngagement && engagementsAtBottom);
}
