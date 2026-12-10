import 'package:flutter_test/flutter_test.dart';
import 'package:jperg_app/core/purchase/money.dart';

/// What a creator charges in, and how they say so.
///
/// They do not say so. They say **where they are** — on the profile form they
/// already fill in, in the app as much as on the web — and the currency
/// follows. One question instead of two, and the second was one most people
/// would answer wrongly or leave alone.
///
/// This copy of the map only lets the form state the consequence before it
/// happens; `COUNTRY_CURRENCY` in `main/app/utils/currency.py` is what
/// actually prices the photographs. These pin the two together.
void main() {
  test('a country gives its own currency', () {
    expect(Money.forCreatorIn('NG'), 'NGN');
    expect(Money.forCreatorIn('GH'), 'GHS');
    expect(Money.forCreatorIn('US'), 'USD');
    expect(Money.forCreatorIn('FR'), 'EUR');
  });

  test('case and space are not the caller\'s problem', () {
    expect(Money.forCreatorIn(' ng '), 'NGN');
  });

  test('an unplaced creator is priced in dollars', () {
    // Not `defaultCurrency`. That is what a stored price with no currency on
    // it means — cedis, as a matter of history — and this is a person nobody
    // has placed, where there is no history to be faithful to.
    expect(Money.forCreatorIn(null), 'USD');
    expect(Money.forCreatorIn(''), 'USD');
    expect(Money.unplacedCurrency, isNot(Money.defaultCurrency));
  });

  test('a country we have no currency for is not guessed at', () {
    // Inventing one from the region would be pricing somebody in money they
    // do not use.
    expect(Money.forCountry('JP'), isNull);
    expect(Money.forCreatorIn('JP'), 'USD');
  });

  test('a dialling code is not a country', () {
    // `country_code` has held these: `+2` reached 158 accounts, against nine
    // holding a real `GH`.
    for (final junk in ['+2', '23', '  ', 'QQ']) {
      expect(Money.forCountry(junk), isNull, reason: junk);
    }
  });

  test('every country maps to a currency this app can write down', () {
    // A map entry naming a currency the formatter does not know is a line
    // that renders as a bare code on somebody's profile.
    for (final entry in {
      'GH': 'GH₵', 'NG': '₦', 'US': r'$', 'FR': '€', 'CI': 'CFA',
      'KE': 'KSh', 'ZA': 'R', 'UG': 'USh', 'RW': 'FRw', 'EG': 'E£',
      'GB': '£', 'TZ': 'TSh',
    }.entries) {
      final code = Money.forCreatorIn(entry.key);
      expect(Money.normalise(code), code, reason: entry.key);
      expect(Money.symbolOf(code), entry.value, reason: entry.key);
    }
  });
}
