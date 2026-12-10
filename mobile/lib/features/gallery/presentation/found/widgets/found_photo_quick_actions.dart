import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/components/media/media_action_buttons.dart';
import 'package:jperg_app/components/media/media_rail_action.dart';
import 'package:jperg_app/core/purchase/photo_ownership.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/features/gallery/data/purchased_photos.dart';
import 'package:jperg_app/features/gallery/presentation/found/found_access.dart';
import 'package:jperg_app/features/gallery/presentation/found/models/found_photo_actions.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// The download, at the right-hand end of the photo's bottom bar.
///
/// It used to sit at the foot of the vertical rail with the reactions. The
/// design moves it here, beside the photographer's name, and that is where it
/// belongs: everything left on the rail — the heart, the thread, the bookmark,
/// passing the photo on — is something you do with a photo *on* the platform.
/// The download is the one action that takes the file off it, so it stands
/// apart, next to the name of whoever took it.
///
/// Sharing stays on the rail on a public photo — it is an engagement like the
/// rest of them, and splitting the reactions across two surfaces would be for
/// nothing. On a private photo it comes down here with them, because there is
/// no rail left worth drawing; see [FoundPhotoActions.engagementsAtBottom].
///
/// Drawn as a bare glyph, the same [MediaRailAction] the reactions are — no
/// disc behind it, no outline. It used to be a white-at-18% circle with a
/// border, which was a way of separating a white icon from a bright photo
/// before the glyphs learned to do that themselves; they carry their own drop
/// shadow now, and the circle was left behind doing nothing but drawing
/// attention to one action over every other.
///
/// It matters more since a private photo's engagements moved down here beside
/// it — see [FoundPhotoActions.engagementsAtBottom]. A disc around the
/// download and nothing around the share sitting next to it reads as two
/// different kinds of control, which they are not.
///
/// The tap target is kept at the size the circle used to imply: the glyph is
/// 24 points and a finger is not, so [MediaRailAction.tapTargetSize] pads it
/// back out to 40 rather than shrinking what can be pressed.
///
/// Whether the button appears at all is [FoundPhotoActions]' business. It is
/// only ever offered on a photo the viewer owns — which means bought, if it had
/// a price, and means nothing at all if it did not: a free photo of you is
/// yours already.
class FoundPhotoQuickActions extends StatefulWidget {
  const FoundPhotoQuickActions({
    super.key,
    required this.photo,
    this.purchaseGated = false,
  });

  final Photo photo;

  /// Whether this photo's price and visibility decide what is offered — true
  /// only in Found you, where the photo is of the viewer and might not be
  /// theirs yet.
  final bool purchaseGated;

  @override
  State<FoundPhotoQuickActions> createState() => _FoundPhotoQuickActionsState();
}

class _FoundPhotoQuickActionsState extends State<FoundPhotoQuickActions> {
  bool _downloading = false;

  /// Which photos this account has bought.
  ///
  /// Consulted because the photo itself usually does not know: only the Found
  /// list and the discovery feed carry `isPurchased`, so a photo opened from a
  /// profile grid, an album or a link arrives saying false whether or not it
  /// was bought. This is the app's own answer, fetched once a session.
  final PurchasedPhotos? _purchased = purchasedPhotosOrNull();

  /// The OS save dialog is anchored to this on iPad/macOS, where a popover has
  /// to originate from something.
  final _downloadKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Cheap and shared: the id set is fetched once per session, so asking here
    // costs no request. It is what decides a *priced* photo — a free one needs
    // nothing, the price is the whole test.
    _purchased?.ensureLoaded();
  }

  /// Writes the file to the device through the one download path the whole app
  /// uses. The file is the original — no jperg lockup burned in; see
  /// [shareOverlayPhotoExternally].
  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);

    final box = _downloadKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = (box != null && box.hasSize)
        ? box.localToGlobal(Offset.zero) & box.size
        : null;

    await shareOverlayPhotoExternally(
      context,
      imageId: widget.photo.id,
      photographerName: widget.photo.photographerName,
      eventName: widget.photo.eventName,
      isDownload: true,
      shareOrigin: origin,
    );
    if (mounted) setState(() => _downloading = false);
  }

  /// Every action here is account-gated: a guest is routed to sign-up and the
  /// tap is replayed once the account exists.
  void _require(VoidCallback action) => requireAccount(context, action: action);

  /// Bought, by either account of it: what the payload said, or what the id
  /// set knows. See [photoIsBought], which is the same question every other
  /// priced surface asks, and [_purchased] for why the payload is so often
  /// silent.
  bool get _bought => photoIsBought(widget.photo);

  FoundPhotoActions get _offered => widget.purchaseGated
      ? FoundPhotoActions.forFoundPhoto(
          widget.photo,
          purchased: _bought,
        )
      : FoundPhotoActions.unrestricted(
          commentsEnabled: widget.photo.commentsEnabled,
          isPublic: widget.photo.isPublic,
          // Bought, or costing nothing. Those are the two ways the server
          // hands the bytes over, and a button it then refuses is worse
          // than no button. See photoIsKeepable.
          keepable: _bought || photoCostsNothing(widget.photo),
        );

  @override
  Widget build(BuildContext context) {
    // Rebuilt whenever the purchased set changes: buying a priced photo is what
    // earns it a download, and the button has to appear when it happens rather
    // than the next time the viewer is opened. A free photo never waits on
    // anything — it arrives downloadable.
    return ValueListenableBuilder<int>(
      valueListenable: _purchased?.revision ?? kNoPurchasedPhotos,
      builder: (context, _, __) => _bar(context),
    );
  }

  /// The button itself, once the purchased set has had its say.
  Widget _bar(BuildContext context) {
    final offered = _offered;
    // `download`, not `anyInBar`. The bar now carries the engagements of a
    // private photo as well — see [FoundPhotoActions.anyInBar] — and this
    // widget draws exactly one of the things in it.
    //
    // Zero width, not an empty box with a gap beside it: the name block
    // next to this takes every pixel this does not, and on a photo with no
    // download that is all of them.
    if (!offered.download) return const SizedBox.shrink();

    // Pushed right until its glyph lands on the rail's.
    //
    // The reactions down the right edge of the photo are bare 24-point
    // glyphs; this one is a 24-point glyph centred in a 44-point tap target.
    // Both ends are flush with the same inset, so the padding that makes this
    // pressable also held the arrow ten points inside the column of glyphs it
    // reads as the bottom of. Moving the *control* right by its own dead
    // space puts the glyph on their axis and leaves the target the size a
    // finger needs — see [MediaRailAction.overhang], which owns the
    // arithmetic because it owns the sizes.
    //
    // A translation rather than a smaller inset on the bar: the bar's padding
    // is the photographer's name's as well, and that is correctly where it
    // is.
    final nudge = MediaRailAction.overhang(tapTargetSize: _tapTarget);

    return Padding(
      // The gap belongs to the button, so it disappears with it.
      padding: EdgeInsets.only(left: AppSpacing.sm.w),
      child: Transform.translate(
        offset: Offset(nudge, 0),
        child: MediaRailAction(
          key: _downloadKey,
          // The outlined arrow, the same glyph [MediaReaction.download]
          // declares for every other download in the app. This was the
          // filled one — the only solid glyph on a surface where every
          // reaction is hollow at rest, and on a private photo it sat
          // directly beside engagements drawn from that rail, so the two
          // read as different kinds of control.
          //
          // Nothing here is ever filled, because a fill means "active" and a
          // download has no such state: having saved a photo once is not
          // something this button can know.
          icon: Icons.download_outlined,
          // No count under it — the download has no number behind it, and a
          // hardcoded zero is worse than nothing. `semanticLabel` carries
          // what the missing text would have said.
          semanticLabel: 'Download photo',
          busy: _downloading,
          tapTargetSize: _tapTarget,
          onTap: () => _require(_download),
        ),
      ),
    );
  }

  /// What a finger needs. Floored to 44 inside [MediaRailAction]; named here
  /// because the nudge above is measured from it.
  double get _tapTarget => 40.r;
}
