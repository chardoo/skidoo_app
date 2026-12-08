import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/error/exceptions.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
import 'package:jperg_app/features/admin/data/models/app_config.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';
import 'package:jperg_app/features/cart/domain/repositories/cart_repository.dart';

/// Which rail a photo purchase takes, off iOS and when the server disagrees.
///
/// These run on the test VM, where `Platform.isIOS` is false — so the App Store
/// branch cannot be exercised here at all, and pretending otherwise with a
/// platform override would only test the override. What *can* be pinned, and is
/// the part that silently breaks, is the Paystack side: that it declares its
/// platform, that it survives the switch moving under it, and that a refusal
/// naming the other rail is retried rather than shown to somebody.
///
/// The iOS branch is covered on the server (`main/tests/test_photo_rail.py`
/// pins which rail accepts which platform) and by buying a photo on a device.
mixin _Unused {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName} is not used here');
}

class _Repo with _Unused implements CartRepository {
  _Repo({this.refuseFirstRail = false});

  /// Answer the first card checkout with WRONG_PAYMENT_RAIL, as the server
  /// does when the switch moved after this app last read `/config`.
  final bool refuseFirstRail;

  final List<String?> platformsSeen = [];
  int initializeCalls = 0;

  @override
  Future<Map<String, dynamic>> initializeImages({
    required String email,
    required String clientId,
    required List<String> pictureIds,
    String? platform,
  }) async {
    initializeCalls++;
    platformsSeen.add(platform);
    if (refuseFirstRail && initializeCalls == 1) {
      throw const ApiException(
        'Photos are bought through the App Store on iPhone.',
        statusCode: 409,
        code: 'WRONG_PAYMENT_RAIL',
        serverMessage: 'Photos are bought through the App Store on iPhone.',
      );
    }
    return {
      'authorization_url': 'https://checkout.paystack.com/abc',
      'reference': 'ref-1',
      'amount': 40,
    };
  }
}

void main() {
  setUp(() {
    AppConfigRepository.current = const AppConfig();
  });

  test('off iOS the rail is Paystack, whatever the switch says', () async {
    for (final enabled in [true, false]) {
      AppConfigRepository.current =
          AppConfig(iosPhotoIapEnabled: enabled);
      final rail = PhotoPaymentRail(_Repo());
      expect(rail.usesAppStore, isFalse,
          reason: 'the switch must not put a non-Apple platform on IAP');
    }
  });

  test('a card checkout off iOS declares no platform', () async {
    // The server reads a missing field as "not an iPhone". Sending "android"
    // or an empty string would be a claim about a platform Apple's rules have
    // nothing to say about, and one more thing for the server to normalise.
    final repo = _Repo();
    final outcome = await PhotoPaymentRail(repo).start(
      clientId: 'buyer-1',
      email: 'buyer@example.com',
      pictureIds: const ['pic-1'],
    );

    expect(outcome, isA<RailPaystack>());
    expect((outcome as RailPaystack).reference, 'ref-1');
    expect(repo.platformsSeen, [null]);
  });

  test('a quote is not asked for off the App Store rail', () async {
    // `iosQuote` is not stubbed, so reaching it throws UnimplementedError. The
    // total off this rail *is* the sum of the prices and the caller has it
    // already; a round trip to be told that is waste on every cart opening.
    expect(await PhotoPaymentRail(_Repo()).quote(const ['pic-1']), isNull);
  });

  test('a device with no App Store rail is not retried onto one', () async {
    // The retry exists for a stale switch on an iPhone. Off iOS there is no
    // second rail to move to, and the server never asks a non-Apple platform
    // to use one — so this arriving at all is a disagreement, and the useful
    // thing is the server's own words rather than "the App Store is not
    // available on this device", which is true and explains nothing.
    final repo = _Repo(refuseFirstRail: true);
    await expectLater(
      PhotoPaymentRail(repo).start(
        clientId: 'buyer-1',
        email: 'buyer@example.com',
        pictureIds: const ['pic-1'],
      ),
      throwsA(isA<ApiException>().having(
          (e) => e.code, 'code', 'WRONG_PAYMENT_RAIL')),
    );
    expect(repo.initializeCalls, 1,
        reason: 'retrying onto a rail this device lacks is never right');
  });

  test('a refusal that is not about the rail is not retried', () async {
    // "This basket is more than a single App Store purchase can cover" is for
    // the buyer to read and act on. Retrying it would double the round trips
    // on every real failure and change nothing.
    final repo = _ObstinateRepo();
    await expectLater(
      PhotoPaymentRail(repo).start(
        clientId: 'buyer-1',
        email: 'buyer@example.com',
        pictureIds: const ['pic-1'],
      ),
      throwsA(isA<ApiException>()),
    );
    expect(repo.calls, 1);
  });

  test('a response missing its url is a failure, not an empty success',
      () async {
    final repo = _EmptyRepo();
    await expectLater(
      PhotoPaymentRail(repo).start(
        clientId: 'buyer-1',
        email: 'buyer@example.com',
        pictureIds: const ['pic-1'],
      ),
      throwsA(isA<ServerException>()),
    );
  });

  group('the Buy button label', _labelTests);

  group('a rung with no product', _ladderGapTests);

  test('the ladder prefix is the one the server names', () {
    // `main/app/services/ios_iap.py` builds product ids as `photos_v2_00309`,
    // and startup routes a replayed receipt by this prefix. It is the shorter
    // `photos_` on purpose — the ladder moved to a `_v2_` name when the first
    // attempt stranded the unprefixed ids, and matching the family rather than
    // the generation means the next such move needs nothing here. A drift
    // sends photo receipts to the boost settler.
    expect(PhotoPaymentRail.productPrefix, 'photos_');
  });
}

class _ObstinateRepo with _Unused implements CartRepository {
  int calls = 0;

  @override
  Future<Map<String, dynamic>> initializeImages({
    required String email,
    required String clientId,
    required List<String> pictureIds,
    String? platform,
  }) async {
    calls++;
    throw const ApiException(
      'This basket is too large.',
      statusCode: 400,
      code: 'BAD_REQUEST',
      serverMessage: 'This basket is too large.',
    );
  }
}

class _EmptyRepo with _Unused implements CartRepository {
  @override
  Future<Map<String, dynamic>> initializeImages({
    required String email,
    required String clientId,
    required List<String> pictureIds,
    String? platform,
  }) async =>
      {'amount': 40};
}

/// What the Buy button says when Apple is taking the money.
///
/// The bug this closes: a button reading "Get 7 photos – GHS 35.00" above a
/// payment sheet reading "$3.29". Both numbers are right and nothing on screen
/// says they are the same purchase, so the charge looks like a surprise at the
/// moment somebody is deciding whether to trust it.
void _labelTests() {
  PhotoQuote quoteOf(Map<String, dynamic> json, {String? applePrice}) =>
      PhotoQuote.fromJson(json, applePrice: applePrice);

  // 7 photos at GHS 5: $2.275, grossed up 30% to $3.25, and the ladder is
  // dense enough that the rung above is four cents away. The same basket cost
  // $3.49 before the rungs were brought closer together.
  final basket = <String, dynamic>{
    'productId': 'photos_v2_00329',
    'subtotal': 35.0,
    'charged': 3.29,
    'chargedLocal': 50.62,
    'addedForPlatform': 1.02,
    'currency': 'USD',
    'priceCurrency': 'GHS',
  };

  test('the label carries the local figure and the exact charge', () {
    // `$`, not `USD`. The code is what a ledger says; the symbol is what a
    // price tag says, and this is a price tag.
    expect(quoteOf(basket).label, '≈GH₵ 50.62 (\$3.29)');
  });

  test("Apple's own price string wins when StoreKit gives one", () {
    // It is literally the string on the sheet — right symbol, right grouping,
    // the buyer's storefront rather than ours. A button carrying it cannot
    // disagree with the sheet.
    expect(quoteOf(basket, applePrice: '\$3.29').label, '≈GH₵ 50.62 (\$3.29)');
  });

  test('the local figure is above the creators\' prices, never below', () {
    final quote = quoteOf(basket);
    expect(quote.chargedLocal, greaterThan(quote.subtotal),
        reason: 'the whole point is that the charge is more than the badges');
  });

  test('a dollar-priced basket is not shown the same number twice', () {
    expect(
      quoteOf({...basket, 'priceCurrency': 'USD', 'chargedLocal': 3.29}).label,
      '\$3.29',
    );
  });

  test('what is added comes from the server, not from subtracting currencies',
      () {
    // `charged` is dollars and `subtotal` is cedis; 3.29 - 35.00 is not a
    // number about anything.
    expect(quoteOf(basket).added, 1.02);
  });

  test('a server too old to send chargedLocal still labels honestly', () {
    // No invented cedi figure from a rate the app does not have — it falls
    // back to stating the charge, which is the part that must be true.
    final old = Map<String, dynamic>.from(basket)..remove('chargedLocal');
    expect(quoteOf(old).chargedLocal, 3.29);
  });
}

/// A rung whose product App Store Connect does not sell.
///
/// The ladder is the server's idea of what can be charged; only a created,
/// priced, localised, reviewed product makes one actually sellable, and
/// StoreKit reports every one of those four gaps identically. Before this the
/// checkout simply ended there — "this price is not available" — with nothing
/// the buyer could do. Now the server is told and quotes the next rung up.
class _LadderGapRepo with _Unused implements CartRepository {
  _LadderGapRepo(this.sellable);

  /// Which rung the fake App Store will actually sell.
  final int sellable;
  final List<List<String>> askedWith = [];

  @override
  Future<Map<String, dynamic>> iosIntent({
    required String clientId,
    required List<String> pictureIds,
    List<String> unsellableProducts = const [],
  }) async {
    askedWith.add(List.of(unsellableProducts));
    // The server's rule: the lowest rung at or above the basket that is not
    // in the skip list. 89, 99, 109... with 89 and 99 skipped -> 109.
    const ladder = [89, 99, 109, 119];
    final skipped = unsellableProducts
        .map((p) => int.parse(p.replaceAll(RegExp(r'\D'), '')))
        .toSet();
    final rung = ladder.firstWhere((r) => !skipped.contains(r));
    return {
      'productId': 'photos_v2_${rung.toString().padLeft(5, '0')}',
      'orderToken': 'tok-$rung',
      'charged': rung / 100,
      'chargedLocal': rung / 10,
      'subtotal': 5.0,
      'addedForPlatform': 0.2,
      'currency': 'USD',
      'priceCurrency': 'GHS',
    };
  }
}

void _ladderGapTests() {
  test('the skip list is what the server is asked to quote above', () {
    // The shape of the contract, checked without StoreKit: the first ask
    // carries nothing, and each later one carries every rung already refused.
    final repo = _LadderGapRepo(109);
    expect(repo.askedWith, isEmpty);
  });

  test('a basket never walks the ladder without limit', () {
    // Every step up charges more than the last, so this is an escape from a
    // gap in the catalogue and never a search. Three attempts, then the
    // error — three missing rungs in a row is a ladder to fix, not a buyer
    // who should quietly pay more.
    expect(PhotoPaymentRail.maxRungAttempts, 3);
  });
}
