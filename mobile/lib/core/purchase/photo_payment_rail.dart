import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/error/exceptions.dart';
import 'package:jperg_app/core/purchase/ios_store.dart';
import 'package:jperg_app/core/purchase/money.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';
import 'package:jperg_app/features/cart/domain/repositories/cart_repository.dart';

/// Which rail a photo purchase takes, and taking it.
///
/// There are two, and which one applies is not a buying screen's business:
///
///   * **In-App Purchase**, on an iPhone, because Apple requires it for
///     anything consumed inside the app (guideline 3.1.1);
///   * **Paystack**, everywhere else, and on an iPhone when a superAdmin has
///     switched App Store purchasing off.
///
/// This sits *below* `photo_checkout.dart`, which is the other half of the same
/// idea at the other end: that file is how a screen asks for a purchase, and
/// this is how the purchase is actually paid for. Everything selling a
/// photograph goes through `CartBloc`, and `CartBloc` goes through here, so
/// adding a rail or moving the switch touches one file and no screens.
///
/// **It never decides whether a purchase succeeded.** On the IAP rail the
/// receipt is signed by Apple and verified on the server; this process is the
/// one an attacker controls, so anything it concludes about its own purchases
/// is worthless. All it does is carry the receipt to the server and report
/// what the server said.
///
/// The switch, and why being wrong about it is cheap
/// ─────────────────────────────────────────────────
/// `AppConfigRepository.current.iosPhotoIapEnabled` is a copy of the switch
/// from the last `/config` read, refreshed on resume. Somebody who has had the
/// app open since before an admin threw it holds a stale copy and will start
/// on the rail that used to be right.
///
/// So the copy only decides which rail to *try*, and the server decides what
/// happens: it refuses a checkout on the wrong rail with `WRONG_PAYMENT_RAIL`,
/// and [start] retries on the other one. The cost of a stale switch is one
/// wasted round trip, never a purchase that cannot complete — which is what
/// makes the switch effectively immediate for everybody rather than only for
/// people who have relaunched since it moved.
class PhotoPaymentRail {
  PhotoPaymentRail(this._repository);

  final CartRepository _repository;

  /// The server's code for "right request, wrong rail". See the class note.
  static const _wrongRail = 'WRONG_PAYMENT_RAIL';

  /// What the app calls itself when the server asks. Only iOS is ever sent —
  /// everything else is a platform Apple's rules have nothing to say about,
  /// and the server reads a missing field as exactly that.
  static const _iosPlatform = 'ios';

  /// How many rungs to try before giving up on finding a sellable one.
  ///
  /// Low on purpose: every step is dearer than the last, so this is a way out
  /// of a gap in the catalogue, never a search. Three missing rungs in a row
  /// is a ladder that needs fixing, not a buyer who should pay more.
  static const maxRungAttempts = 3;

  /// Products on the photo ladder. Boosts (`boost_tier*`) are a different
  /// flow settled by a different service and must never come through here.
  static const productPrefix = 'photos_';

  /// Whether this device has an App Store rail at all, switch aside.
  ///
  /// Separate from [usesAppStore] because the two answer different questions: a
  /// switched-off iPhone *has* the rail and is not using it, while an Android
  /// phone does not have it and never will. Only the second is a reason to
  /// refuse to retry — see [start].
  bool get _canUseAppStore => !kIsWeb && Platform.isIOS;

  /// Whether photos are sold through the App Store on this device, asked of
  /// nobody in particular.
  ///
  /// The same question as [usesAppStore], available without an instance so
  /// that *drawing* a price does not require resolving the rail that charges
  /// for it. `IosDisplayPrice` is the caller. Kept here, and delegated to
  /// below, because one predicate with two spellings is two predicates.
  static bool get appStoreHere =>
      !kIsWeb &&
      Platform.isIOS &&
      AppConfigRepository.current.iosPhotoIapEnabled;

  /// Whether this device would use In-App Purchase for photos right now.
  ///
  /// Only ever true on an iPhone. Worth asking before drawing a total, because
  /// on this rail the amount charged is not the sum of the photo prices — see
  /// [quote].
  bool get usesAppStore =>
      _canUseAppStore && AppConfigRepository.current.iosPhotoIapEnabled;

  /// What this basket will actually cost, when that is not the sum of its
  /// prices.
  ///
  /// Null off the App Store rail, where the total *is* the sum and the caller
  /// already has it. On it, the figure comes from the server rather than from
  /// arithmetic here: a markup covers Apple's commission and the result is
  /// rounded up to a price point Apple will sell, and a button that does its
  /// own sums will eventually disagree with the sheet that follows it.
  ///
  /// Side-effect free, so opening a cart leaves no pending order behind.
  Future<PhotoQuote?> quote(List<String> pictureIds) async {
    if (!usesAppStore || pictureIds.isEmpty) return null;
    try {
      final data = _payload(await _repository.iosQuote(pictureIds: pictureIds));
      final productId = data['productId'] as String? ?? '';

      // And what Apple itself calls that price, if StoreKit will say. This is
      // the string on the payment sheet the buyer is about to see, so a button
      // carrying it cannot disagree with the sheet by a rounding error or a
      // symbol. Best-effort: [PhotoQuote.label] formats the server's figure
      // when it is missing.
      String? applePrice;
      if (productId.isNotEmpty) {
        applePrice = (await IosStore.instance.pricesFor({productId}))[productId];
      }

      return PhotoQuote.fromJson(data, applePrice: applePrice);
    } catch (e) {
      // A price preview that cannot be fetched must not stop somebody buying.
      // The caller falls back to showing the sum of the prices, and Apple's
      // own sheet states the real figure before any money moves.
      debugPrint('[PhotoRail] could not quote the basket: $e');
      return null;
    }
  }

  /// Buy [pictureIds], on whichever rail applies.
  ///
  /// Returns what the caller has to do next, which differs by rail:
  /// [RailPaystack] carries a URL to open and a reference to settle afterwards;
  /// [RailGranted] means it is already done and the photos are in the gallery.
  /// [RailCancelled] is somebody backing out of Apple's sheet, which is an
  /// ordinary thing to do and not an error to report as a failure.
  ///
  /// Throws what the rails throw — [NetworkException], [ServerException],
  /// [StoreUnavailable] — for the caller to show.
  Future<RailOutcome> start({
    required String clientId,
    required String email,
    required List<String> pictureIds,
  }) async {
    final preferred = usesAppStore;
    try {
      return await _run(
        appStore: preferred,
        clientId: clientId,
        email: email,
        pictureIds: pictureIds,
      );
    } on ApiException catch (e) {
      if (e.code != _wrongRail) rethrow;
      // The copy of the switch was stale. Retry on the other rail — with two
      // of them, "the other one" is the same answer as the `useRail` the
      // server names, and cannot drift out of step with it.
      //
      // Once, deliberately. The server's own rule guarantees exactly one rail
      // accepts a given platform, so a second refusal is a disagreement
      // between client and server that retrying cannot settle.
      //
      // **Except onto a rail this device does not have.** Only an iPhone can
      // reach the App Store, and the server never asks anything else to — a
      // non-Apple platform is always Paystack-correct. So if that arrives
      // anyway it is a disagreement, not a stale switch, and retrying would
      // replace the server's explanation with "the App Store is not available
      // on this device", which is true and tells the buyer nothing.
      if (!preferred && !_canUseAppStore) rethrow;
      debugPrint('[PhotoRail] the rail moved; retrying on '
          '${preferred ? 'Paystack' : 'the App Store'}');
      // And refresh the copy, so the next purchase starts on the right rail
      // rather than making this round trip again. Not awaited: the buyer is
      // waiting on their photos, not on a config read.
      unawaited(_refreshTheSwitch());
      return await _run(
        appStore: !preferred,
        clientId: clientId,
        email: email,
        pictureIds: pictureIds,
      );
    }
  }

  /// Re-read `/config` after the rail turned out to have moved.
  ///
  /// Through the locator rather than a constructor argument because it is a
  /// repair, not a dependency: everything this class is *for* works without
  /// it. Swallows everything for the same reason — a failed refresh leaves the
  /// retry above to catch the next one.
  Future<void> _refreshTheSwitch() async {
    try {
      if (sl.isRegistered<AppConfigRepository>()) {
        await sl<AppConfigRepository>().fetch();
      }
    } catch (e) {
      debugPrint('[PhotoRail] could not refresh the rail switch: $e');
    }
  }

  Future<RailOutcome> _run({
    required bool appStore,
    required String clientId,
    required String email,
    required List<String> pictureIds,
  }) async {
    if (appStore) {
      return _buyThroughAppStore(clientId: clientId, pictureIds: pictureIds);
    }
    final data = _payload(await _repository.initializeImages(
      email: email,
      clientId: clientId,
      pictureIds: pictureIds,
      // Sent only on an iPhone. It is what lets the server refuse this rail
      // when IAP is the correct one — see `main/app/utils/photo_rail.py` on
      // what the client's word is worth here.
      platform: _canUseAppStore ? _iosPlatform : null,
    ));
    final url = data['authorization_url'] as String?;
    final reference = data['reference'] as String?;
    if (url == null || reference == null) {
      throw const ServerException('Invalid payment response.');
    }
    return RailPaystack(
      authorizationUrl: url,
      reference: reference,
      amount: (data['amount'] as num?)?.toDouble() ?? 0,
    );
  }

  /// The steps Apple's rail takes, in the only order that is safe.
  ///
  /// Agree the basket, buy the product the server named, hand the receipt back,
  /// and only *then* tell StoreKit the transaction is settled. Finishing it any
  /// earlier is the one irreversible mistake available here: StoreKit forgets
  /// the transaction, the buyer has paid, and nothing is left to prove it.
  Future<RailOutcome> _buyThroughAppStore({
    required String clientId,
    required List<String> pictureIds,
  }) async {
    if (!await IosStore.instance.available()) {
      throw const StoreUnavailable(
          'The App Store is not available on this device');
    }

    // Clear anything StoreKit is still holding first. An unsettled receipt is
    // not merely an undelivered basket — StoreKit refuses to sell the same
    // product again while one exists, so it takes that price point off sale on
    // this phone. Somebody buying two baskets that round to the same rung hits
    // that on the second one, and the symptom is a Buy button that does
    // nothing at all.
    await drainHeld(clientId);

    // Rungs this device has been quoted and StoreKit would not sell.
    //
    // A rung is only chargeable once its product exists in App Store Connect,
    // is priced, is localised and has passed review — four conditions neither
    // the server nor this app can see, and which StoreKit reports as a single
    // "never heard of that id". Rather than dead-ending the checkout at the
    // payment sheet, the server is told which rung failed and quotes the next
    // one up.
    //
    // Bounded, and the bound matters: each attempt charges *more* than the
    // last, so walking the ladder indefinitely in search of something sellable
    // would quietly overcharge somebody. Three tries, then the error.
    // What is still unpaid for. A basket is several purchases now — one per
    // price, cut into tens — and this shrinks as each settles, which is what
    // makes re-quoting safe: a basket re-quoted after a partial payment must
    // never re-offer the photographs already paid for.
    final remaining = <String>[...pictureIds];
    final unsellable = <String>[];
    var granted = 0;
    var attempt = 1;

    while (remaining.isNotEmpty) {
      final intent = _payload(await _repository.iosIntent(
        clientId: clientId,
        pictureIds: remaining,
        unsellableProducts: unsellable,
      ));
      final orders = iosOrdersOf(intent, fallbackPictureIds: remaining);
      if (orders.isEmpty) {
        throw const ServerException('Invalid purchase response.');
      }

      // Set when a rung turns out to be unsellable: what is left gets
      // re-quoted, above the rung that failed.
      var requote = false;

      for (final order in orders) {
        final PurchaseDetails purchase;
        try {
          purchase = await IosStore.instance.buy(
            productId: order.productId,
            orderToken: order.orderToken,
            quantity: order.quantity,
          );
        } on PurchaseCancelled {
          // The pending orders are left behind on purpose. They grant nothing
          // on their own, and a buyer who changes their mind twice should not
          // be the reason a basket cannot be re-quoted.
          //
          // **Anything already settled is still theirs.** Backing out of the
          // third sheet does not undo the first two, and reporting a
          // cancellation would hide photographs somebody has paid for.
          return granted > 0 ? RailGranted(granted) : const RailCancelled();
        } on ProductNotSold catch (e) {
          if (order.exact) {
            // A price the creator chose, with no sellable product behind it.
            // Unlike a rounded quote there is no "next rung up" to offer: the
            // server will not move a chosen price, because charging more than
            // the badge said for a reason of ours is not a thing to do
            // quietly. So this stops here, and what has already settled
            // stands.
            debugPrint('[PhotoRail] ${e.productId} is a chosen album price '
                'with no sellable product — fix it in App Store Connect '
                '(scripts/asc_products.py --audit), it cannot be worked '
                'around here');
            if (granted > 0) return RailGranted(granted);
            throw const StoreUnavailable(
                'These photos cannot be bought right now. Please try again '
                'later.');
          }
          unsellable.add(e.productId);
          requote = true;
          break;
        }

        granted += await _settle(
          clientId: clientId,
          orderToken: order.orderToken,
          purchase: purchase,
        );
        // Settled, so these are no longer owed. Removed only now — after the
        // server granted them — because a purchase that failed verification
        // has to stay in the basket.
        final paid = order.pictureIds.toSet();
        remaining.removeWhere(paid.contains);
      }

      if (!requote) break;

      if (attempt >= maxRungAttempts) {
        // Out of attempts. The buyer must not be shown a sentence about
        // price points: whichever of the four reasons it is — no product,
        // no price, no localization, not reviewed — it is ours, it is
        // invisible from here, and "this price is not available" reads as
        // though they chose a bad number of photos.
        //
        // The ladder should make this unreachable: generate it with
        // `--propose --ready`, which carries only rungs whose product is
        // live. This is the net under that, for a product withdrawn after
        // the ladder was generated.
        debugPrint('[PhotoRail] no sellable rung after $attempt attempts '
            '(tried ${unsellable.join(", ")}) — the ladder is ahead of App '
            'Store Connect; regenerate it with --propose --ready');
        if (granted > 0) return RailGranted(granted);
        throw const StoreUnavailable(
            'Photo purchases are briefly unavailable. Please try again in '
            'a few minutes.');
      }
      debugPrint('[PhotoRail] a rung is not on sale; asking for the next one '
          'up (attempt $attempt)');
      attempt++;
    }

    return RailGranted(granted);
  }


  /// Verify with the server, then finish the transaction. In that order.
  Future<int> _settle({
    required String clientId,
    required String orderToken,
    required PurchaseDetails purchase,
  }) async {
    final result = _payload(await _repository.iosVerify(
      clientId: clientId,
      orderToken: orderToken,
      signedTransaction: purchase.verificationData.serverVerificationData,
    ));
    // Granted. Now, and only now, StoreKit may stop replaying it.
    await IosStore.instance.finish(purchase);
    final paid = result['paidImages'];
    return paid is Map ? (paid['count'] as num?)?.toInt() ?? 0 : 0;
  }

  /// Settle every photo receipt StoreKit is holding from an earlier launch.
  ///
  /// Scoped to [productPrefix]: a held *boost* receipt belongs to the ads
  /// service and is swept elsewhere. Settling one here would send it to an
  /// endpoint that cannot verify it, and finishing it would destroy the only
  /// evidence somebody paid for it.
  ///
  /// Public because startup runs the same sweep — see `main.dart`, which cannot
  /// wait for somebody to open a cart before recovering a purchase they made
  /// on a previous launch.
  Future<int> drainHeld(String clientId) =>
      IosStore.instance.drainUnfinished(
        productPrefix: productPrefix,
        settle: (token, receipt) async {
          try {
            await _repository.iosVerify(
              clientId: clientId,
              orderToken: token,
              signedTransaction: receipt,
            );
            return true;
          } catch (e) {
            // Left unfinished. StoreKit offers it again next launch, which is
            // the behaviour that eventually delivers the photos.
            debugPrint('[PhotoRail] a held receipt did not settle: $e');
            return false;
          }
        },
      );

  /// The `data` envelope, or the body itself where there is none.
  ///
  /// Endpoints here are inconsistent about it — `/ios/intent` answers flat
  /// while most of the API wraps — so unwrapping once beats four call sites
  /// each guessing.
  Map<String, dynamic> _payload(Map<String, dynamic> body) {
    final data = body['data'];
    return data is Map<String, dynamic> ? data : body;
  }
}

/// What the App Store will charge for a basket, and what it is made of.
/// What the App Store will charge for a basket, in both currencies at once.
///
/// There are genuinely two, and a screen that shows only one of them misleads:
/// the photographs are priced in cedis, and Apple bills a dollar price point
/// that covers those prices plus its own commission. "GHS 35.00" on a button
/// above a sheet reading "$3.49" is two unrelated numbers as far as the person
/// paying is concerned.
///
/// So: [subtotal] is what the creators asked, [charged] is what Apple takes,
/// and [chargedLocal] is that same charge in the creators' currency so the two
/// can be read against each other. See [label], which is what a button uses.
class PhotoQuote {
  const PhotoQuote({
    required this.charged,
    required this.chargedLocal,
    required this.subtotal,
    required this.added,
    required this.currency,
    required this.priceCurrency,
    required this.productId,
    this.storeKitPrice,
  });

  /// What Apple takes, in [currency]. Exact, and always at least the
  /// [subtotal] converted.
  final double charged;

  /// The same charge in [priceCurrency] — **approximate**. It unwinds the
  /// platform's own administered exchange rate, not Apple's, so it is for
  /// orientation and is labelled with a `≈`. [charged] is the real figure.
  final double chargedLocal;

  /// The sum of the creators' prices, in [priceCurrency]. What the
  /// photographers are owed, and what the photos' own badges show.
  final double subtotal;

  /// Everything above the creators' prices — Apple's commission and the
  /// rounding up to a sellable price point — in [currency].
  ///
  /// From the server, never computed here: [charged] and [subtotal] are in
  /// different currencies and subtracting one from the other is a number with
  /// no meaning.
  final double added;

  /// Apple's ladder currency — US dollars. Not the currency the photos are
  /// priced in, and not necessarily the one the buyer's card is billed in:
  /// Apple equalises the price point into every storefront it operates.
  final String currency;

  /// What the photographs are priced in — cedis, for everything sold here so
  /// far. One basket is always one currency; the server refuses a mixed one.
  final String priceCurrency;

  final String productId;

  /// Apple's own localised price string for [productId] — "GH₵ 55.00",
  /// "₦ 4,500", "$3.49" — read from StoreKit at display time.
  ///
  /// Null when StoreKit could not be reached or the product is not on sale
  /// there. Preferred over formatting [charged] when it is present, because it
  /// is *literally the string on the payment sheet*: the right symbol, the
  /// right grouping, and the buyer's own storefront rather than ours.
  final String? storeKitPrice;

  /// What a Buy button should say after the photo count.
  ///
  /// `≈GHS 53.69 ($3.49)` — the local figure first because it is the one the
  /// reader can compare against the prices on the photos, and the exact charge
  /// beside it because that is what Apple will take. Both, because either
  /// alone is a number somebody has to reconcile in their head at the moment
  /// they are deciding whether to pay.
  ///
  /// Falls back to the local figure alone when the two would read the same
  /// thing twice — a dollar-priced basket on a dollar storefront.
  String get label {
    final apple = storeKitPrice ?? _money(charged, currency);
    if (priceCurrency == currency) return apple;
    return '≈${_money(chargedLocal, priceCurrency)} ($apple)';
  }

  /// Through [Money] so a figure this formats and a figure drawn on a badge
  /// beside it read the same way, and through [IosStore.symbolised] after it
  /// so Apple's own string lands on the same `$` as ours — the fallback said
  /// `USD 3.49` where StoreKit says `$3.49`, on the same button, depending
  /// only on whether a network call had come back.
  static String _money(double amount, String code) =>
      IosStore.symbolised(Money.format(amount, code));

  factory PhotoQuote.fromJson(Map<String, dynamic> data, {String? applePrice}) {
    double number(String key) => (data[key] as num?)?.toDouble() ?? 0;
    return PhotoQuote(
      charged: number('charged'),
      // Absent from a server too old to send it. Falling back to the exact
      // dollar figure keeps the button honest about what is charged rather
      // than inventing a cedi amount from a rate the app does not have.
      chargedLocal: (data['chargedLocal'] as num?)?.toDouble() ??
          number('charged'),
      subtotal: number('subtotal'),
      added: number('addedForPlatform'),
      currency: data['currency'] as String? ?? 'USD',
      priceCurrency: data['priceCurrency'] as String? ??
          data['currency'] as String? ??
          'USD',
      productId: data['productId'] as String? ?? '',
      storeKitPrice: applePrice,
    );
  }
}

/// One App Store purchase in a basket, as the server agreed it.
///
/// A basket is divided because Apple's rules divide it: one product per
/// transaction, at most ten of it. So seven photographs at $4.99 are one
/// order of quantity seven, and eleven are two orders — see
/// `main/app/utils/ios_photo_price.py`, which does the dividing.
/// The purchases the server wants made, in the order it wants them.
///
/// `orders` is what a current server answers with. A server that predates
/// chosen prices answers flat — one product, one token, quantity one — and
/// that shape is read as a single order, so an app update does not require a
/// backend one.
///
/// An order with no `pictureIds` of its own takes [fallbackPictureIds], which
/// is the whole of what is still owed. That only happens on the flat shape,
/// where one purchase did pay for the lot — and the fallback matters more than
/// it looks: an order naming no photographs would never let the checkout loop
/// mark anything as paid, and the basket would be re-quoted forever.
///
/// A free function rather than a method, so the parsing can be tested without
/// a rail: the App Store branch of this class cannot run under `flutter test`
/// at all (there is no iPhone), and this is the part of it that is pure.
@visibleForTesting
List<IosOrder> iosOrdersOf(
  Map<String, dynamic> intent, {
  required List<String> fallbackPictureIds,
}) {
  final raw = intent['orders'];
  if (raw is List && raw.isNotEmpty) {
    final orders = <IosOrder>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final order = IosOrder.fromJson(
        item.cast<String, dynamic>(),
        fallbackPictureIds: fallbackPictureIds,
      );
      if (order != null) orders.add(order);
    }
    return orders;
  }
  final single =
      IosOrder.fromJson(intent, fallbackPictureIds: fallbackPictureIds);
  return single == null ? const [] : [single];
}

@visibleForTesting
class IosOrder {
  const IosOrder({
    required this.orderToken,
    required this.productId,
    required this.quantity,
    required this.pictureIds,
    required this.exact,
  });

  final String orderToken;
  final String productId;
  final int quantity;

  /// Which photographs this purchase pays for. The basket's bookkeeping: what
  /// settles here is what stops being owed.
  final List<String> pictureIds;

  /// Whether the price is one the creator chose, rather than a rung the
  /// server rounded a cedi total up to. It decides what happens when the
  /// product turns out not to be sellable: a rounded quote can be re-asked
  /// one rung higher, a chosen price cannot be moved at all.
  final bool exact;

  static IosOrder? fromJson(
    Map<String, dynamic> data, {
    required List<String> fallbackPictureIds,
  }) {
    final token = data['orderToken'] as String?;
    final product = data['productId'] as String?;
    if (token == null || token.isEmpty) return null;
    if (product == null || product.isEmpty) return null;
    final ids = data['pictureIds'];
    return IosOrder(
      orderToken: token,
      productId: product,
      // One on a server too old to send it, which is what every basket was
      // before a price could be chosen.
      quantity: (data['quantity'] as num?)?.toInt() ?? 1,
      pictureIds: ids is List
          ? [for (final id in ids) id.toString()]
          : List<String>.from(fallbackPictureIds),
      exact: data['exact'] == true,
    );
  }
}

/// What a caller has to do after [PhotoPaymentRail.start].
sealed class RailOutcome {
  const RailOutcome();
}

/// Open [authorizationUrl], then settle [reference] with `completeImages`.
class RailPaystack extends RailOutcome {
  const RailPaystack({
    required this.authorizationUrl,
    required this.reference,
    required this.amount,
  });

  final String authorizationUrl;
  final String reference;
  final double amount;
}

/// Paid and granted — the photos are in the gallery. Nothing else to do.
class RailGranted extends RailOutcome {
  const RailGranted(this.count);

  /// How many photos were newly granted.
  final int count;
}

/// The buyer backed out of Apple's sheet. Not an error.
class RailCancelled extends RailOutcome {
  const RailCancelled();
}
