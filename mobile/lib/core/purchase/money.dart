/// Writing an amount of money down.
///
/// **A number with no currency on it is not a price.** Every price in this app
/// was drawn as `GHS`, which was honest while the platform was one country and
/// became a lie the moment a creator priced in dollars: a $10 photograph read
/// as GHS 10 — about a fourteenth of it — on a badge nobody looking at it
/// could tell was wrong. The server now stamps each photograph with the
/// currency its creator priced in and sends it as `priceCurrency`; this is
/// what turns that into something to show.
///
/// Mirrors `main/app/utils/currency.py` and `picco-v2/src/utils/money.ts`:
/// the same codes, the same symbols, the same subunits. They have to agree —
/// a price written one way on a phone and another on the web is the same
/// confusion in two places.
///
/// Deliberately **not** here: conversion. Nothing in this app converts one
/// currency to another; the only conversion anywhere is Apple's, which it does
/// itself and tells the buyer about. See `IosDisplayPrice` for the one
/// approximate figure this app does print, and why it is labelled `≈`.
library;

class Money {
  const Money._();

  /// Where the platform started, and what a price with no currency on it is.
  static const String defaultCurrency = 'GHS';

  /// Everything the platform prices in, and how its amounts are written.
  ///
  /// `decimals` is the part that bites: a price in CFA francs is a whole
  /// number of them, so `1500.50` is not an amount that can exist, and
  /// printing two decimal places invents a subunit the currency has not got.
  static const Map<String, ({String symbol, int decimals})> _currencies = {
    'GHS': (symbol: 'GH₵', decimals: 2),
    'NGN': (symbol: '₦', decimals: 2),
    'XOF': (symbol: 'CFA', decimals: 0),
    'KES': (symbol: 'KSh', decimals: 2),
    'ZAR': (symbol: 'R', decimals: 2),
    'UGX': (symbol: 'USh', decimals: 0),
    'TZS': (symbol: 'TSh', decimals: 2),
    'RWF': (symbol: 'FRw', decimals: 0),
    'EGP': (symbol: 'E£', decimals: 2),
    'EUR': (symbol: '€', decimals: 2),
    'GBP': (symbol: '£', decimals: 2),
    'USD': (symbol: r'$', decimals: 2),
  };

  /// Where a creator is, and therefore what they charge in.
  ///
  /// **The country is the control.** A creator is not asked to pick a
  /// currency — they are asked where they are, on the form they already fill
  /// in, and the currency follows. One question instead of two, and the
  /// second one was a question most people would answer wrongly or not at
  /// all.
  ///
  /// Mirrors `COUNTRY_CURRENCY` in `main/app/utils/currency.py`, which is
  /// what actually prices the photographs; this copy only lets the form say
  /// what will happen before it has happened. The two have to agree, and the
  /// server is the one that is right.
  static const Map<String, String> _countryCurrency = {
    'GH': 'GHS',
    'NG': 'NGN',
    'BJ': 'XOF',
    'BF': 'XOF',
    'CI': 'XOF',
    'GW': 'XOF',
    'ML': 'XOF',
    'NE': 'XOF',
    'SN': 'XOF',
    'TG': 'XOF',
    'KE': 'KES',
    'ZA': 'ZAR',
    'UG': 'UGX',
    'TZ': 'TZS',
    'RW': 'RWF',
    'EG': 'EGP',
    'GB': 'GBP',
    'US': 'USD',
    'AT': 'EUR',
    'BE': 'EUR',
    'CY': 'EUR',
    'DE': 'EUR',
    'EE': 'EUR',
    'ES': 'EUR',
    'FI': 'EUR',
    'FR': 'EUR',
    'GR': 'EUR',
    'HR': 'EUR',
    'IE': 'EUR',
    'IT': 'EUR',
    'LT': 'EUR',
    'LU': 'EUR',
    'LV': 'EUR',
    'MT': 'EUR',
    'NL': 'EUR',
    'PT': 'EUR',
    'SI': 'EUR',
    'SK': 'EUR',
  };

  /// What a creator charges in when nothing places them.
  ///
  /// **Dollars, and not [defaultCurrency].** The two answer different
  /// questions: `defaultCurrency` is what a *stored price* with no currency
  /// on it means, and that is cedis as a matter of history — every price
  /// written before the column existed was cedis. This is what an unplaced
  /// *person* is offered, where there is no history to be faithful to and
  /// the App Store ladder a price comes from is itself in dollars.
  static const String unplacedCurrency = 'USD';

  /// The currency of a country, or null for one the platform cannot price in.
  static String? forCountry(String? code) {
    if (code == null) return null;
    return _countryCurrency[code.trim().toUpperCase()];
  }

  /// What a creator in `countryCode` will charge in — their country's money,
  /// or dollars when it is a country this platform has no currency for.
  ///
  /// Only ever the answer for somebody who has not chosen one: a creator who
  /// set a currency on their profile keeps it, and the server is what knows
  /// that. See `of_creator` in `main/app/utils/currency.py`.
  static String forCreatorIn(String? countryCode) =>
      forCountry(countryCode) ?? unplacedCurrency;

  /// `value` as a currency this platform prices in, or null.
  static String? normalise(String? value) {
    if (value == null) return null;
    final code = value.trim().toUpperCase();
    return _currencies.containsKey(code) ? code : null;
  }

  /// The code a price should be shown under — its own, or the default.
  ///
  /// Never throws and never blanks. A photograph whose currency is unreadable
  /// still has a price to show, and showing it with no label at all is the
  /// one outcome worse than showing it under the platform's home currency.
  static String currencyOf(String? value) =>
      normalise(value) ?? defaultCurrency;

  /// How a currency is written on a price tag. `GH₵`, `$`, `₦`.
  ///
  /// The code itself for anything unrecognised, because a symbol this app
  /// invented is a claim about money somebody is being asked for.
  static String symbolOf(String? value) =>
      _currencies[currencyOf(value)]?.symbol ?? currencyOf(value);

  static int decimalsOf(String? value) =>
      _currencies[currencyOf(value)]?.decimals ?? 2;

  /// `GH₵ 20`, `$ 4.99` — the tag form, for a badge on a thumbnail.
  ///
  /// Trailing zeroes are dropped: two decimal places of nothing is noise at
  /// 11sp, and real pesewas still show. The opposite default from [format],
  /// which is for an amount somebody is being asked to approve.
  static String tag(double amount, String? currency) =>
      format(amount, currency, exact: false);

  /// `GH₵ 120.00` — the checkout form, always the full subunit.
  static String format(double amount, String? currency, {bool exact = true}) {
    final code = currencyOf(currency);
    final places = decimalsOf(code);
    final whole = amount.truncateToDouble() == amount;
    final figure = amount.toStringAsFixed(exact || !whole ? places : 0);
    final symbol = symbolOf(code);
    // `$4.99` and `€3,49`, but `GH₵ 20` and `KSh 150`. A symbol made of
    // letters needs the gap to stop being read as part of the number; one
    // that is pure punctuation does not, and the space looks like a mistake.
    return _hasLetters.hasMatch(symbol) ? '$symbol $figure' : '$symbol$figure';
  }

  static final RegExp _hasLetters = RegExp(r'[A-Za-z]');
}
