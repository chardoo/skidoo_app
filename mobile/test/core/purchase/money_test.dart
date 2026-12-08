import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/money.dart';

/// Writing a price down, once the platform is in more than one country.
///
/// Every price in this app was drawn as `GHS`, which was honest while there
/// was one currency and became a lie the moment a creator priced in dollars:
/// a $10 photograph read as GHS 10, about a fourteenth of it, and nothing on
/// the badge said which it was.
void main() {
  test('a price is written in its own currency', () {
    expect(Money.format(10, 'USD'), r'$10.00');
    expect(Money.format(10, 'GHS'), 'GH₵ 10.00');
    expect(Money.format(10, 'EUR'), '€10.00');
    expect(Money.format(4500, 'NGN'), '₦4500.00');
  });

  test('a symbol made of letters keeps its gap, punctuation does not', () {
    // `KSh150` reads as part of the number; `$ 4.99` reads as a mistake.
    expect(Money.format(150, 'KES'), 'KSh 150.00');
    expect(Money.format(150, 'XOF'), 'CFA 150');
    expect(Money.format(4.99, 'USD'), r'$4.99');
  });

  test('a currency with no subunit is not given one', () {
    // 1500.50 CFA francs is not a sum of money — there are no centimes.
    expect(Money.format(1500, 'XOF'), 'CFA 1500');
    expect(Money.format(1500, 'RWF'), 'FRw 1500');
    expect(Money.format(1500, 'UGX'), 'USh 1500');
  });

  test('the tag form drops decimals of nothing, and keeps real ones', () {
    // Two decimal places of zero is noise at 11sp on a thumbnail; pesewas
    // somebody actually set are not.
    expect(Money.tag(20, 'GHS'), 'GH₵ 20');
    expect(Money.tag(20.5, 'GHS'), 'GH₵ 20.50');
    expect(Money.tag(1, 'USD'), r'$1');
  });

  test('an unknown or missing currency reads as the platform home one', () {
    // A photograph uploaded before the server recorded a currency, and a code
    // that is not one we price in. Both still have a price to show, and
    // showing it unlabelled is the one thing worse than showing it as cedis.
    expect(Money.format(10, null), 'GH₵ 10.00');
    expect(Money.format(10, ''), 'GH₵ 10.00');
    expect(Money.format(10, 'ZZZ'), 'GH₵ 10.00');
    expect(Money.currencyOf(null), 'GHS');
  });

  test('case and space are not the caller\'s problem', () {
    expect(Money.currencyOf(' usd '), 'USD');
    expect(Money.format(1, ' usd '), r'$1.00');
  });

  test('a symbol is never invented for a currency we do not price in', () {
    // `normalise` answers null and the code itself is shown. Guessing that
    // `$` means USD rather than CAD is how a Canadian price becomes a US one.
    expect(Money.normalise('CAD'), isNull);
    expect(Money.symbolOf('USD'), r'$');
  });

  test('the server writes the same price the same way', () {
    // `format_amount` in main/app/utils/currency.py, and `formatMoney` in
    // picco-v2/src/utils/money.ts. Three implementations of one rule, which
    // is two too many — so the codes, symbols and subunits are pinned here
    // and have to be changed together.
    expect(Money.decimalsOf('GHS'), 2);
    expect(Money.decimalsOf('XOF'), 0);
    expect(Money.symbolOf('GHS'), 'GH₵');
    expect(Money.symbolOf('NGN'), '₦');
  });
}
