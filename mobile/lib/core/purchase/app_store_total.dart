import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
import 'package:jperg_app/core/purchase/photo_price_badge.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';

/// What a Buy button should say a basket costs.
///
/// Off the App Store rail this is simply the sum of the prices on the photos,
/// which is what Paystack will charge to the pesewa. **On an iPhone it is
/// not.** Apple sells pre-registered price points, so a basket is charged at
/// the rung above it with the store's commission grossed up — see
/// `photo_payment_rail.dart`.
///
/// A button adding up the badges would therefore say "GHS 35.00" and Apple's
/// sheet would then say "$3.49": the same money expressed twice with nothing
/// on screen connecting the two, at the exact moment somebody is deciding
/// whether to trust the charge. So on that rail the real figure is fetched and
/// both are shown — `≈GHS 53.69 ($3.49)` — with [note] accounting for the gap.
///
/// A [ChangeNotifier] rather than a widget because **two screens draw this
/// button**: the album's purchase bar and the viewer's selection panel. They
/// are laid out differently and share nothing else, and the one thing that
/// must never differ between them is the price. Each owns one of these.
///
/// Quietly inert when photos are not sold through the App Store here, which is
/// every platform but iOS and an iPhone with the switch off: no timers, no
/// requests, and [totalFor] returns exactly what it always did.
class AppStoreTotal extends ChangeNotifier {
  AppStoreTotal(this._selection) {
    _selection.addListener(_onChanged);
    // And on the switch itself. `/config` is fetched at launch and again on
    // every resume, so it can arrive *after* this is built — and whether
    // photos go through the App Store is the first thing [_rail] asks.
    // Without this the button would quote nothing until the next tap on a
    // photo, which on the review screen is a tap nobody needs to make.
    AppConfigRepository.notifier.addListener(_onChanged);
    _onChanged();
  }

  final PhotoSelection _selection;

  /// Long enough to sit out a run of taps, short enough that somebody who has
  /// finished choosing is not left looking at a stale figure.
  static const _settleDelay = Duration(milliseconds: 450);

  PhotoQuote? _quote;
  Timer? _debounce;

  /// The basket the figure belongs to.
  ///
  /// Both a staleness guard and the reason a re-quote is skipped: an answer
  /// that arrives after the selection moved on must not label a basket it was
  /// never about, and re-asking for a basket already priced is a round trip
  /// for an answer we have.
  String _quotedFor = '';

  /// Null when photos are not sold through the App Store on this device.
  PhotoPaymentRail? get _rail {
    if (!sl.isRegistered<PhotoPaymentRail>()) return null;
    final rail = sl<PhotoPaymentRail>();
    return rail.usesAppStore ? rail : null;
  }

  /// The quote, once one has arrived. Null on every other rail, and until the
  /// first answer comes back.
  PhotoQuote? get quote => _quote;

  /// What goes on the button after the photo count.
  ///
  /// The App Store figure once it has arrived; the sum of the badges until
  /// then, and for good on every other rail — where it is not an
  /// approximation but exactly what will be charged.
  String get total =>
      _quote?.label ?? PhotoPriceBadge.formatTotal(_selection.total);

  /// The line under the button, accounting for the gap between the badges and
  /// the charge. Null when there is no gap to account for.
  ///
  /// Two reasons the figures differ and both are named, because somebody
  /// adding the badges up gets a third number and deserves to know why: the
  /// store's cut, and the rounding to a price point Apple actually sells.
  ///
  /// The percentage is the configured one rather than a hardcoded 30 — an
  /// admin on the Small Business Program sets 15, and a note insisting on 30
  /// would be wrong on every sale. It says "App Store fees" rather than
  /// "Apple's commission" deliberately: the setting is the share taken out of
  /// the charge, which an admin may set above Apple's own rate, and this must
  /// not put a number in Apple's mouth that Apple did not ask for.
  String? get note {
    if (_quote == null) return null;
    final photos = PhotoPriceBadge.formatTotal(_selection.total);
    final percent = AppConfigRepository.current.iosPriceMarkupPercent;
    if (percent <= 0) {
      return 'Photos $photos · rounded up to an App Store price';
    }
    return 'Photos $photos · includes $percent% App Store fees and rounding';
  }

  void _onChanged() {
    final rail = _rail;
    if (rail == null) return;

    final ids = _selection.paid.map((p) => p.id).toList()..sort();
    final key = ids.join(',');
    if (key == _quotedFor) return;

    _debounce?.cancel();
    if (ids.isEmpty) {
      // Nothing priced left to buy. Drop the figure rather than leaving the
      // last one under a button that now says "Save photos".
      _quotedFor = '';
      if (_quote != null) {
        _quote = null;
        notifyListeners();
      }
      return;
    }
    _debounce = Timer(_settleDelay, () => _fetch(rail, ids, key));
  }

  Future<void> _fetch(
      PhotoPaymentRail rail, List<String> ids, String key) async {
    final quote = await rail.quote(ids);
    if (_disposed) return;
    // The selection moved while this was in flight — the answer is about a
    // basket nobody is looking at any more.
    final current =
        (_selection.paid.map((p) => p.id).toList()..sort()).join(',');
    if (current != key) return;

    _quote = quote;
    // Only on success. A failed quote must stay re-askable, or one dropped
    // request leaves the button quoting the raw sum for the rest of the
    // session.
    if (quote != null) _quotedFor = key;
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _selection.removeListener(_onChanged);
    AppConfigRepository.notifier.removeListener(_onChanged);
    super.dispose();
  }
}
