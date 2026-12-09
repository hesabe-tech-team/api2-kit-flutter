import 'payment_method.dart';

/// What Hesabe says about a session before anything is paid: the amount and
/// the payment methods enabled for it. Read from `api/checkout-details`, which
/// takes the session's `data` and no merchant key.
final class CheckoutDetails {
  const CheckoutDetails._({
    required this.token,
    required int thousandths,
    required this.currency,
    required this.requestedMethod,
    required this.paymentMethods,
    required this.applePayMethods,
    required this.directGateways,
    required this.directCardSchemes,
    required this.hasCustomer,
    required this.offersCardSaving,
  }) : _thousandths = thousandths;

  /// Reads the `response` object of Hesabe's `api/checkout-details` answer.
  ///
  /// Throws a [FormatException] when the token or the amount is missing or
  /// unreadable.
  factory CheckoutDetails.fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    if (token is! String) throw const FormatException('token is missing');

    // Hesabe sends the payment type as "0" (sandbox, November 2026). Both
    // spellings are read.
    final type = json['paymentTypeId'];
    final requested = switch (type) {
      final int id => id,
      final String text => int.tryParse(text) ?? 0,
      _ => 0,
    };

    final currency = json['currency'];
    final applePay = json['applePay'];
    final schemes = json['directSupportedCardTypes'];

    return CheckoutDetails._(
      token: token,
      thousandths: _thousandthsOf(json['amount']),
      currency: currency is String ? currency : 'KWD',
      requestedMethod: PaymentMethod(requested),
      paymentMethods: _methods(json['paymentMethods']),
      applePayMethods: [
        if (applePay is List)
          for (final entry in applePay)
            if (entry is Map && entry['id'] is int)
              PaymentMethod(entry['id'] as int),
      ],
      directGateways: _methods(json['activeDirectGatewayIds']),
      directCardSchemes: [if (schemes is List) ...schemes.whereType<String>()],
      hasCustomer: json['hasCustomer'] == true,
      offersCardSaving: json['merchantSaveCard'] == true,
    );
  }

  /// Hesabe's token for the session. The outcome is looked up by it.
  final String token;

  /// The amount in thousandths of the currency unit: Dart has no decimal type,
  /// and money is never held in a `double`.
  final int _thousandths;

  final String currency;

  /// The payment type the server asked for. `0` leaves the choice to the
  /// customer.
  final PaymentMethod requestedMethod;

  /// Every payment type enabled for this session.
  final List<PaymentMethod> paymentMethods;

  /// The Apple Pay types among them, as Hesabe lists them for its Apple Pay
  /// script.
  final List<PaymentMethod> applePayMethods;

  /// The card gateways behind Hesabe's embedded card form on this account, as
  /// payment type ids. `[5]`, CyberSource, on the sandbox and on a production
  /// account on 27 November 2026. `[2]`, MPGS, on the sandbox ten days
  /// earlier. Empty when the account has no Direct Method.
  final List<PaymentMethod> directGateways;

  /// The card schemes the form accepts, as Hesabe names them: `VISA` and
  /// `MASTERCARD` with CyberSource, and also `DINERS_CLUB` and `UNION_PAY`
  /// with MPGS (sandbox, November 2026).
  final List<String> directCardSchemes;

  /// True when your server put a Hesabe customer on the session
  /// (`customer_id`).
  final bool hasCustomer;

  /// True when the card form offers to save the card: `saveCard` with a
  /// customer.
  final bool offersCardSaving;

  /// The amount with three decimals, as Hesabe writes amounts: `1.000`.
  String get amount {
    final whole = _thousandths ~/ 1000;
    final fraction = (_thousandths % 1000).toString().padLeft(3, '0');
    return '$whole.$fraction';
  }

  /// True for a session that saves a card and charges nothing: amount `0.000`
  /// with a customer. The card form then reads "Save Card" in place of "Pay".
  bool get isCardVerification => _thousandths == 0 && hasCustomer;

  /// The methods among [from] that this session can be paid with, in the order
  /// asked for. Google Pay is left out.
  ///
  /// Hesabe has one payment type per card gateway, and the gateway is Hesabe's
  /// setting for the account, not the app's choice. So a card type the session
  /// does not have stands for the type it has for the same cards:
  /// [PaymentMethod.card] is offered as type 5 on an account with 5 and not 2,
  /// which is what a production account listed in November 2026.
  List<PaymentMethod> offered({required List<PaymentMethod> from}) {
    final offered = <PaymentMethod>[];
    for (final method in from) {
      if (method.isGooglePay) continue;
      final enabled = paymentMethods.contains(method)
          ? method
          : _sameCardsOnOtherGateway(method);
      if (enabled == null ||
          !paymentMethods.contains(enabled) ||
          offered.contains(enabled)) {
        continue;
      }
      offered.add(enabled);
    }
    return offered;
  }

  /// True when the method is paid in Hesabe's embedded card form: a card type,
  /// on an account with a direct card gateway. The form uses that gateway
  /// whichever card type was asked for: a session created with payment type 2
  /// saved its card as `CYBS` on the sandbox on 26 November 2026. Every other
  /// method opens Hesabe's payment page.
  bool usesCardForm(PaymentMethod method) {
    if (!method.isCard || directGateways.isEmpty) return false;
    // Hesabe's name for American Express in this list has not been seen: no
    // account the SDK was run against has it (November 2026). The names seen
    // are capitals with underscores, as in `UNION_PAY`, so `AMEX` and
    // `AMERICAN_EXPRESS` both count.
    return !method.isAmex ||
        directCardSchemes.any(
          (scheme) => scheme.toUpperCase().startsWith('AM'),
        );
  }

  /// The amount as Hesabe writes it: the currency and three decimals,
  /// `KWD 1.000`.
  String get formattedAmount => '$currency $amount';

  /// The payment type for the same cards on Hesabe's other card gateway: 2 and
  /// 5 are one pair, 7 and 8 the other. `null` for every method that is not a
  /// card.
  static PaymentMethod? _sameCardsOnOtherGateway(PaymentMethod method) =>
      switch (method.rawValue) {
        2 => PaymentMethod.cardCyberSource,
        5 => PaymentMethod.card,
        7 => PaymentMethod.amexMPGS,
        8 => PaymentMethod.amex,
        _ => null,
      };

  static List<PaymentMethod> _methods(Object? ids) => [
    if (ids is List)
      for (final id in ids)
        if (id is int) PaymentMethod(id),
  ];

  /// Hesabe sends the amount as a number here and as a string elsewhere
  /// (sandbox, November 2026). Both spellings are read, and rounded to the
  /// three decimals Hesabe's currencies have.
  static int _thousandthsOf(Object? amount) {
    final value = switch (amount) {
      final int whole => whole * 1000,
      final double number => (number * 1000).round(),
      final String text => _parseThousandths(text),
      _ => null,
    };
    if (value == null) throw const FormatException('amount is not a number');
    return value;
  }

  static final _decimal = RegExp(r'^(\d+)(?:\.(\d+))?$');

  static int? _parseThousandths(String text) {
    final match = _decimal.firstMatch(text.trim());
    if (match == null) return null;
    final digits = '${match.group(2) ?? ''}0000';
    final rounding = digits.codeUnitAt(3) >= 0x35 ? 1 : 0;
    return int.parse(match.group(1)!) * 1000 +
        int.parse(digits.substring(0, 3)) +
        rounding;
  }

  @override
  bool operator ==(Object other) =>
      other is CheckoutDetails &&
      other.token == token &&
      other._thousandths == _thousandths &&
      other.currency == currency &&
      other.requestedMethod == requestedMethod &&
      _same(other.paymentMethods, paymentMethods) &&
      _same(other.applePayMethods, applePayMethods) &&
      _same(other.directGateways, directGateways) &&
      _same(other.directCardSchemes, directCardSchemes) &&
      other.hasCustomer == hasCustomer &&
      other.offersCardSaving == offersCardSaving;

  @override
  int get hashCode => Object.hash(
    token,
    _thousandths,
    currency,
    requestedMethod,
    Object.hashAll(paymentMethods),
    Object.hashAll(applePayMethods),
    Object.hashAll(directGateways),
    Object.hashAll(directCardSchemes),
    hasCustomer,
    offersCardSaving,
  );

  static bool _same<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
