/// A Hesabe payment type id. Hesabe calls it `paymentType`.
///
/// It is a class, not an enum, so a type Hesabe adds later still works: pass
/// its id.
final class PaymentMethod {
  const PaymentMethod(this.rawValue);

  final int rawValue;

  static const knet = PaymentMethod(1);

  /// Visa and Mastercard. The id is the MPGS one. On an account whose cards go
  /// through CyberSource the checkout sheet offers type 5 for it: see
  /// `CheckoutDetails.offered`.
  static const card = PaymentMethod(2);

  /// Visa and Mastercard through CyberSource.
  static const cardCyberSource = PaymentMethod(5);

  /// American Express. On an account that has type 8 and not 7, the checkout
  /// sheet offers 8 for it.
  static const amex = PaymentMethod(7);

  /// American Express through MPGS.
  static const amexMPGS = PaymentMethod(8);
  static const applePayMPGS = PaymentMethod(9);
  static const applePayCyberSource = PaymentMethod(10);
  static const applePayKNETDebit = PaymentMethod(11);
  static const applePayKNETCredit = PaymentMethod(12);
  static const applePayKNETInternational = PaymentMethod(13);
  static const applePayAmex = PaymentMethod(14);
  static const deema = PaymentMethod(18);
  static const samsungPay = PaymentMethod(20);

  /// True for the four card types, which Hesabe's Direct Method takes: 2 and 5
  /// are Visa and Mastercard, 7 and 8 are American Express.
  bool get isCard => const [2, 5, 7, 8].contains(rawValue);

  /// True for the two American Express types, 7 and 8.
  bool get isAmex => rawValue == 7 || rawValue == 8;

  /// True for the six Apple Pay types, 9 to 14.
  bool get isApplePay => rawValue >= 9 && rawValue <= 14;

  /// True for Google Pay, type 16. It is not part of this SDK, so the method
  /// list never offers it, even when the account has it enabled.
  bool get isGooglePay => rawValue == 16;

  /// Hesabe's logo for the method: a PNG in Hesabe's assets bucket, named by
  /// the payment type id. Hesabe has none for some ids, and the address then
  /// answers 404.
  Uri get logoURL => Uri.parse('$_logos/$rawValue.png');

  static const _logos =
      'https://hesabe-assets-ir.s3.eu-west-1.amazonaws.com/landingpage/assets';

  /// The name shown in the method list.
  String get displayName => switch (rawValue) {
    1 => 'KNET',
    2 || 5 => 'Visa / Mastercard',
    7 || 8 => 'American Express',
    9 || 10 => 'Apple Pay',
    11 || 12 => 'Apple Pay (KNET)',
    13 => 'Apple Pay (international cards)',
    14 => 'Apple Pay (American Express)',
    18 => 'Deema',
    20 => 'Samsung Pay',
    _ => 'Payment method $rawValue',
  };

  @override
  bool operator ==(Object other) =>
      other is PaymentMethod && other.rawValue == rawValue;

  @override
  int get hashCode => rawValue.hashCode;

  @override
  String toString() => 'PaymentMethod($rawValue)';
}
