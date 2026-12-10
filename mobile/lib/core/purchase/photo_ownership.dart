import 'package:flutter/widgets.dart';
import 'package:jperg_app/features/gallery/data/purchased_photos.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// "Does this person own this picture?", asked in one place.
///
/// The photo's own `isPurchased` is not the answer on its own, and that is the
/// whole reason this exists. Only two endpoints put the flag on a picture —
/// `/client/my-photos` and the discovery feed — so a photo reached any other
/// way arrives saying false whether or not it was bought. Worse, the flag is
/// fixed at *fetch* time: the list a viewer is paging through was fetched
/// before the purchase, so every photo in it still says "not bought" the
/// moment the payment clears. That is what put the Buy pill back on a photo
/// somebody had just paid for.
///
/// [PurchasedPhotos] is the app's own record, fed by checkout the instant a
/// payment completes, so it knows what the payload cannot. Either saying yes
/// is enough: the payload is right about photos fetched since the purchase,
/// and the id set is right about the ones fetched before it.
///
/// Wrap anything drawn off this in a [PurchaseAware] so it repaints when the
/// set changes — the answer moves while the screen is up, which is the case
/// that was broken.
bool pictureIsBought(String pictureId, {bool isPurchased = false}) =>
    isPurchased ||
    (pictureId.isNotEmpty &&
        (purchasedPhotosOrNull()?.isPurchased(pictureId) ?? false));

/// [pictureIsBought] for a [Photo].
bool photoIsBought(Photo photo) =>
    pictureIsBought(photo.id, isPurchased: photo.isPurchased);

/// Rebuilds its child whenever what the viewer owns changes.
///
/// The purchase that changes the answer happens on another route entirely — a
/// Paystack page pushed over this one — and the screen underneath has no other
/// reason to rebuild when it pops. Without this the price pill, the watermark
/// and the locked action rail all stayed as they were drawn.
///
/// Also loads the set if nothing has yet: it is fetched once a session and
/// shared, so asking here costs no request.
class PurchaseAware extends StatefulWidget {
  const PurchaseAware({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<PurchaseAware> createState() => _PurchaseAwareState();
}

class _PurchaseAwareState extends State<PurchaseAware> {
  final PurchasedPhotos? _purchased = purchasedPhotosOrNull();

  @override
  void initState() {
    super.initState();
    _purchased?.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: _purchased?.revision ?? kNoPurchasedPhotos,
        builder: (context, _, __) => widget.builder(context),
      );
}

/// Whether this photograph costs anything at all.
///
/// **Two ways to be free and only one of them is `price`.** An album priced
/// with an App Store price point charges that on every platform, and the
/// per-file column it replaced is left at whatever was typed before — zero,
/// for anything uploaded since. So `price > 0` alone calls a whole priced
/// album free. The rung has to be asked about too.
///
/// And a frame its creator gave away says so on its own: [Photo.isFree] is a
/// decision somebody made, and it beats the album's price. Deliberately not
/// "price is zero" — that column holds zero for a great many photographs
/// nobody ever meant to hand out.
bool photoCostsNothing(Photo photo) {
  if (photo.isFree) return true;
  final rung = photo.iosPriceCents;
  if (rung != null && rung > 0) return false;
  return photo.price <= 0;
}

/// Whether the viewer may keep the file — download it, in other words.
///
/// Bought it, or it costs nothing. Those are the same two ways the *server*
/// lets the bytes out (`picture_entitlement.may_have_file`), which is the
/// point: a button the server then refuses is worse than no button, and a
/// file the server will hand over with no button to ask for it is a
/// photographer giving something away that nobody can take.
bool photoIsKeepable(Photo photo) =>
    photoIsBought(photo) || photoCostsNothing(photo);
