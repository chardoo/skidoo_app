import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/ios_display_price.dart';
import 'package:jperg_app/core/purchase/ios_store.dart';
import 'package:jperg_app/features/admin/data/models/app_config.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';

/// What a price on a photograph reads as, once Apple is taking a cut of it.
///
/// `applies` is false under `flutter test` — there is no iPhone here — so
/// [IosDisplayPrice.of] can only ever run its pass-through branch. The
/// arithmetic is exercised through `grossUp` directly, which is why it is
/// split out: this is money, and it would otherwise go unchecked.
void main() {
  test('the buyer bearing all of it grosses the price fully up', () {
    // GHS 5 at a 30% commission: the charge from which Apple's cut still
    // leaves the creator their 5.
    expect(IosDisplayPrice.grossUp(5, 30, 100), closeTo(7.1428, 0.0001));
  });

  test('the creator bearing all of it leaves the price alone', () {
    // The whole bug this pins. The badge used to read the commission and not
    // who was paying it, so it drew GHS 7.14 over a charge of GHS 5 — the one
    // figure on screen that had not been told.
    expect(IosDisplayPrice.grossUp(5, 30, 0), 5);
  });

  test('a split grosses up by the buyer half only', () {
    // 30% commission, half each: the divisor is 0.85, not 0.70.
    expect(IosDisplayPrice.grossUp(5, 30, 50), closeTo(5.8823, 0.0001));
  });

  test('it is not rounded to a whole unit', () {
    // Rounding to GHS 7 cost 14 pesewas and, worse, stopped the badges
    // summing to the button: seven photos at "7" under a total of 50.
    expect(IosDisplayPrice.grossUp(5, 30, 100), isNot(7.0));
  });

  test('badges sum to the grossed-up basket', () {
    const price = 5.0;
    final badge = IosDisplayPrice.grossUp(price, 30, 100);
    final basket = IosDisplayPrice.grossUp(price * 7, 30, 100);
    expect(badge * 7, closeTo(basket, 0.0001));
  });

  test('a free photo stays free, and a nonsense commission changes nothing',
      () {
    expect(IosDisplayPrice.grossUp(0, 30, 100), 0);
    expect(IosDisplayPrice.grossUp(5, 0, 100), 5);
    expect(IosDisplayPrice.grossUp(5, 100, 100), 5);
    expect(IosDisplayPrice.grossUp(5, 30, -10), 5);
  });

  test('the server computes the same number', () {
    // `ios_markup` in main/app/services/ios_iap.py, term for term. These two
    // drifting is a badge that disagrees with the charge.
    for (final share in [0, 25, 50, 75, 100]) {
      final divisor = 1 - (30 / 100) * (share / 100);
      expect(IosDisplayPrice.grossUp(50, 30, share),
          closeTo(50 / divisor, 0.0001));
    }
  });

  // ── What a basket of chosen prices costs here ─────────────────────────────
  //
  // The rung in a product's name is its price in the storefront the ladder was
  // built against. Apple equalises a price point into every other storefront
  // rather than converting it, so the same product is $0.39 in Accra and
  // $0.49 in New York — the badge asked Apple and said 0.49 while the button
  // added rungs and said 0.39, on the same screen, about the same photograph.

  group('the basket total', () {
    StorePrice usd(double amount) => StorePrice(
        display: '\$${amount.toStringAsFixed(2)}',
        amount: amount,
        currencyCode: 'USD',
        currencySymbol: '\$');

    tearDown(() => IosDisplayPrice.primeStoreKitPrices(const {}));

    test('is Apple\'s price for this storefront, times the count', () {
      // The screenshot: an album at the $0.39 rung, which Apple sells for
      // $0.49 in the storefront this buyer is in.
      IosDisplayPrice.primeStoreKitPrices({'photos_v2_00039': usd(0.49)});
      expect(IosDisplayPrice.basketTotal({'photos_v2_00039': 2})?.display,
          '\$0.98');
    });

    test('adds up across two albums at different prices', () {
      IosDisplayPrice.primeStoreKitPrices({
        'photos_v2_00039': usd(0.49),
        'photos_v2_00499': usd(4.99),
      });
      final total = IosDisplayPrice
          .basketTotal({'photos_v2_00039': 2, 'photos_v2_00499': 1});
      expect(total?.display, '\$5.97');
      expect(total?.amount, closeTo(5.97, 0.001));
    });

    test('is nothing until Apple has answered for every product in it', () {
      // The button falls back to the rungs meanwhile. Quoting a basket from
      // the one price StoreKit happened to have would be a total missing a
      // photograph somebody selected.
      IosDisplayPrice.primeStoreKitPrices({'photos_v2_00039': usd(0.49)});
      expect(
          IosDisplayPrice
              .basketTotal({'photos_v2_00039': 1, 'photos_v2_00499': 1}),
          isNull);
      expect(IosDisplayPrice.basketTotal(const {}), isNull);
    });

    test('is nothing for a basket spanning two currencies', () {
      // It cannot happen — every product is priced in the buyer's own
      // storefront — and a total that added two currencies would be a number
      // about nothing.
      IosDisplayPrice.primeStoreKitPrices({
        'photos_v2_00039': usd(0.49),
        'photos_v2_00499': const StorePrice(
            display: '€ 4,99',
            amount: 4.99,
            currencyCode: 'EUR',
            currencySymbol: '€'),
      });
      expect(
          IosDisplayPrice
              .basketTotal({'photos_v2_00039': 1, 'photos_v2_00499': 1}),
          isNull);
    });

    test('is written the way StoreKit wrote the price it came from', () {
      IosDisplayPrice.primeStoreKitPrices({
        'a': const StorePrice(
            display: 'GH₵ 55.00',
            amount: 55,
            currencyCode: 'GHS',
            currencySymbol: 'GH₵'),
      });
      expect(IosDisplayPrice.basketTotal({'a': 2})?.display, 'GH₵ 110.00');
    });

    test('and a currency with no subunit is not given one', () {
      // "₦9000.00" is a total in a currency that has no kobo on the sheet.
      IosDisplayPrice.primeStoreKitPrices({
        'a': const StorePrice(
            display: '₦ 4,500',
            amount: 4500,
            currencyCode: 'NGN',
            currencySymbol: '₦'),
      });
      expect(IosDisplayPrice.basketTotal({'a': 2})?.display, '₦ 9000');
    });

    test('and a locale with no symbol still lands on the dollar sign', () {
      // "USD 1.00" is what a Ghana-set phone gets back for a dollar product:
      // `currencySymbol` falls back to the code, exactly as the price string
      // does. The badge and the button go through the same swap.
      IosDisplayPrice.primeStoreKitPrices({
        'a': const StorePrice(
            display: '\$1.00',
            amount: 1,
            currencyCode: 'USD',
            currencySymbol: 'USD'),
      });
      expect(IosDisplayPrice.basketTotal({'a': 2})?.display, '\$2.00');
    });
  });

  // ── A chosen price, in the money the reader thinks in ─────────────────────
  //
  // An album priced at an App Store point is priced in dollars, and everything
  // else on these screens is in cedis. The Buy button shows both.

  group('the local equivalent of a dollar charge', () {
    setUp(() {
      AppConfigRepository.current =
          const AppConfig(iosFxRates: {'GHS': 0.074});
    });
    tearDown(() => AppConfigRepository.current = const AppConfig());

    test('is the charge unwound at the administered rate', () {
      // The basket from the report: two photographs at \$1.00. Written with
      // the symbol, because it goes through Money like every other figure —
      // one money spelled one way wherever it appears.
      expect(IosDisplayPrice.localEquivalent(2, 'GHS'), 'GH₵ 27.03');
    });

    test('converts into the basket\'s currency, never a default', () {
      // **This defaulted to GHS.** A creator pricing in naira had their own
      // total converted into cedis and labelled as such — wrong by the rate
      // between two currencies neither they nor the buyer had chosen.
      AppConfigRepository.current =
          const AppConfig(iosFxRates: {'GHS': 0.074, 'NGN': 0.00065});
      expect(IosDisplayPrice.localEquivalent(2, 'NGN'), '₦3076.92');
    });

    test('is nothing at all when there is no rate for the currency', () {
      // The state a fresh deployment is in. A made-up cedi figure under a
      // real dollar one is worse than the dollar one alone.
      expect(IosDisplayPrice.localEquivalent(2, 'NGN'), isNull);
      AppConfigRepository.current = const AppConfig();
      expect(IosDisplayPrice.localEquivalent(2, 'GHS'), isNull);
    });

    test('is nothing when the basket names no currency', () {
      expect(IosDisplayPrice.localEquivalent(2, ''), isNull);
    });

    test('is nothing when it would say the same money twice', () {
      expect(IosDisplayPrice.localEquivalent(2, 'USD'), isNull);
    });

    test('is nothing for a basket with nothing in it', () {
      expect(IosDisplayPrice.localEquivalent(0, 'GHS'), isNull);
    });
  });

  // ── Snapping to Apple's ladder ────────────────────────────────────────────
  //
  // Grossing up is only two thirds of what the server does. Apple sells price
  // points, so a basket is charged the rung *above* its grossed-up total, and
  // a badge that stopped at the gross-up sat about a cedi under the figure in
  // Apple's own sheet — two numbers on one purchase with nothing to reconcile
  // them. This is the missing third.

  /// Enough of the real ladder to land on, ten cents apart.
  const rungs = [29, 99, 149, 159, 379, 389, 399, 1149, 1199];
  const fx = {'GHS': 0.065};

  test('a price is raised to the rung Apple will actually charge', () {
    // The bug, as a number. GHS 50 at 30% split evenly grosses to GHS 58.82,
    // which is $3.82 — and $3.82 is not a product. $3.89 is.
    final grossed = IosDisplayPrice.grossUp(50, 30, 50);
    expect(grossed, closeTo(58.8235, 0.0001));

    final shown = IosDisplayPrice.snapToLadder(grossed, rungs, fx);
    expect(shown, closeTo(59.846, 0.001),
        reason: '389 cents back out at 0.065 a cedi');
  });

  test('it matches what the server would quote for the same basket', () {
    // The property that matters: `ios_iap.quote` converts, grosses up, ceils
    // into the ladder and converts back. Any step done differently here is a
    // badge that disagrees with the charge again.
    for (final price in [7.0, 20.0, 50.0]) {
      final shown = IosDisplayPrice.snapToLadder(
          IosDisplayPrice.grossUp(price, 30, 50), rungs, fx);
      // Re-derived the long way round, as the server does it.
      final wantedCents = (price * 0.065 / 0.85 * 100).ceil();
      final rung = rungs.firstWhere((r) => r >= wantedCents);
      expect(shown, closeTo((rung / 100) / 0.065, 0.0001), reason: '$price');
    }
  });

  test('it only ever rounds up', () {
    // Down would draw a price below the charge, which is the direction that
    // surprises somebody at the sheet. Exactly on a rung stays put.
    final onRung = (389 / 100) / 0.065;
    expect(IosDisplayPrice.snapToLadder(onRung, rungs, fx),
        closeTo(onRung, 0.0001));
    expect(IosDisplayPrice.snapToLadder(onRung - 0.5, rungs, fx),
        closeTo(onRung, 0.0001));
  });

  test('a dollar price needs no rate and never looks one up', () {
    // The ladder is dollars, so its own currency is exempt — the same
    // exemption `to_ladder_currency` makes. This must work with no rates set.
    expect(IosDisplayPrice.snapToLadder(3.82, rungs, const {}, 'USD'),
        closeTo(3.89, 0.0001));
  });

  test('nothing is invented when the answer would be a guess', () {
    // Each of these leaves the grossed-up figure alone: under the charge,
    // which is where it was before, and never over it.
    expect(IosDisplayPrice.snapToLadder(58.82, const [], fx), 58.82,
        reason: 'a server too old to publish the ladder');
    expect(IosDisplayPrice.snapToLadder(58.82, rungs, const {}), 58.82,
        reason: 'no rate for this currency — the state a fresh deploy is in');
    expect(IosDisplayPrice.snapToLadder(58.82, rungs, const {'GHS': 0}), 58.82,
        reason: 'a zero rate would price everything at the cheapest rung');
    expect(IosDisplayPrice.snapToLadder(999999, rungs, fx), 999999,
        reason: 'off the top of the ladder — the server refuses this basket');
    expect(IosDisplayPrice.snapToLadder(0, rungs, fx), 0);
  });

  test('a basket errs above its badges rather than below', () {
    // Snapping per badge rounds up several times where the basket rounds once,
    // so three badges now sum to a little *more* than the charge. That is the
    // safe direction and it is still an approximation — the Buy button takes
    // its figure from the server's quote, which is the only exact one.
    final badge = IosDisplayPrice.snapToLadder(
        IosDisplayPrice.grossUp(50, 30, 50), rungs, fx);
    final basket = IosDisplayPrice.snapToLadder(
        IosDisplayPrice.grossUp(150, 30, 50), rungs, fx);
    expect(badge * 3, greaterThan(basket));
  });
}
