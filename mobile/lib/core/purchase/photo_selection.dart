import 'package:flutter/foundation.dart';
import 'package:jperg_app/core/purchase/photo_ownership.dart';
import 'package:jperg_app/features/gallery/data/purchased_photos.dart';
import 'package:jperg_app/models/photos/Photo.dart';

/// What the viewer claims as theirs, for one event.
///
/// Two modes, because the design has two screens and they are the mirror image
/// of each other:
///
///  * **Browsing** an album from the Found tab ([reviewMode] false) — nothing
///    is selected, and tapping a photo or its Buy pill adds it. The person
///    came to look, and being pre-committed to buying everything they scroll
///    past would be a trap.
///  * **Reviewing** what a scan just turned up ([reviewMode] true) — everything
///    arrives selected and the screen asks them to *remove* the ones that
///    aren't them ("Tap to deselect photos that aren't you"). Recognition has
///    already made the claim; the person is confirming it.
///
/// Either way the exceptions are what is stored — [_toggled] holds the ids
/// that differ from the mode's default. That keeps the set small, and keeps it
/// correct when more photos page in: a photo nobody has touched takes the
/// default, whenever it arrives.
///
/// Scoped to a single album and thrown away when the page is popped. The
/// counts on the bottom bar describe this event — "12 free photos saved
/// automatically" is a statement about what is on screen — so a basket that
/// accumulated across albums could not be described that way.
///
/// A ChangeNotifier rather than a bloc: there is no async work and no event
/// log worth keeping, just a set of ids and three totals derived from it.
class PhotoSelection extends ChangeNotifier {
  PhotoSelection({List<Photo> photos = const [], this.reviewMode = false})
      : _photos = List.of(photos) {
    _indexMine();
    // A purchase made from this very selection changes what is selectable —
    // see [_isSelectable] — and it completes after the payment screen has
    // closed, with nothing else to tell the bar that its total is now zero.
    _owned?.revision.addListener(notifyListeners);
  }

  /// What this account owns. Null in a widget test with no service locator,
  /// which leaves the payload's own flag as the only answer.
  final PurchasedPhotos? _owned = purchasedPhotosOrNull();

  @override
  void dispose() {
    _owned?.revision.removeListener(notifyListeners);
    super.dispose();
  }

  /// Whether a photo nobody has touched counts as selected.
  final bool reviewMode;

  List<Photo> _photos;

  /// Ids of the photos recognition actually matched to this person — see
  /// [Photo.isMine]. The only ones review mode may preselect.
  final Set<String> _mine = <String>{};

  /// Ids whose state differs from [reviewMode]'s default.
  final Set<String> _toggled = <String>{};

  /// Photos already owned are never part of this. They cannot be re-bought,
  /// they must not swell the total, and showing them as "selected" would imply
  /// the CTA is about to charge for them again.
  ///
  /// Owned by either account of it — see [photoIsBought]. The payload's flag
  /// alone left a photo bought in this session still selectable, so the bar
  /// came back offering to sell it a second time.
  bool _isSelectable(Photo p) => !photoIsBought(p);

  /// What a photo nobody has touched counts as.
  ///
  /// Selected while reviewing — but only for a photo of *this person*. The same
  /// album carries the event's public photos, and an untouched one of those is
  /// not an unanswered "is this you?": nobody ever claimed it was. Ticking them
  /// told someone who was in none of the photos that all 200 were theirs.
  bool _defaultFor(String id) => reviewMode && _mine.contains(id);

  bool isSelected(String id) =>
      _toggled.contains(id) ? !_defaultFor(id) : _defaultFor(id);

  /// The photos this selection is drawn from. Replaced wholesale as more pages
  /// load; the deselected set survives, because the person's "not me" decisions
  /// must not be undone by scrolling.
  void updatePhotos(List<Photo> photos) {
    if (listEquals(_photos, photos)) return;
    _photos = List.of(photos);
    _indexMine();
    notifyListeners();
  }

  void _indexMine() {
    _mine
      ..clear()
      ..addAll(_photos.where((p) => p.isMine).map((p) => p.id));
  }

  void toggle(String id) {
    if (!_toggled.remove(id)) _toggled.add(id);
    notifyListeners();
  }

  /// Back to how the screen opened.
  ///
  /// Which is not the same thing in both modes, and that is the point: on the
  /// browsing screen "Clear" empties the selection, on the review screen it
  /// restores every match. Both are "undo what I have done here", which is
  /// what the word means to the person reading it.
  void clear() {
    if (_toggled.isEmpty) return;
    _toggled.clear();
    notifyListeners();
  }

  Iterable<Photo> get _live => _photos.where(_isSelectable);

  Iterable<Photo> get _kept => _live.where((p) => isSelected(p.id));

  /// Whether a photograph costs anything at all.
  ///
  /// **Two ways to be free and only one of them is `price`.** An album
  /// priced with an App Store price point charges that on every platform,
  /// and `price` is not consulted for it — so a frame in such an album costs
  /// money whatever that column says, unless its creator gave it away with
  /// [Photo.isFree]. Reading `price > 0` alone put every photo in a
  /// rung-priced album on the free pile, and the CTA then offered to *save*
  /// a basket somebody was meant to be buying.
  static bool _costsMoney(Photo p) {
    if (p.isFree) return false;
    final rung = p.iosPriceCents;
    if (rung != null && rung > 0) return true;
    return p.price > 0;
  }

  /// Selected photos that cost money — what the CTA buys.
  List<Photo> get paid => _kept.where(_costsMoney).toList();

  /// Selected photos that cost nothing — saved alongside, without payment.
  List<Photo> get free => _kept.where((p) => !_costsMoney(p)).toList();

  int get paidCount => paid.length;
  int get freeCount => free.length;

  double get total => paid.fold(0.0, (sum, p) => sum + p.price);

  /// What [total] is a number of.
  ///
  /// The first priced photograph's currency, because **one basket is one
  /// currency**: the server refuses a basket spanning two rather than totting
  /// them up as though they were the same money, so a mixed selection has no
  /// total to show and will not get past checkout either. Empty for an empty
  /// basket, which reads as the platform's home currency.
  String get currency => paid.isEmpty ? '' : paid.first.priceCurrency;

  /// Whether there is anything to pay for. The bar hides otherwise: an album of
  /// free photos has nothing to check out, and a CTA reading "Get 0 photos"
  /// would be a button that does nothing.
  bool get hasPurchase => paidCount > 0;

  /// Whether the CTA has any work at all — paid or free.
  bool get hasAnything => paidCount > 0 || freeCount > 0;
}
