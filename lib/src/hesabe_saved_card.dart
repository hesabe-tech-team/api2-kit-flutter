/// A card a customer saved with Hesabe, in the shape of Hesabe's
/// `GET api/direct-payment/cards` answer.
///
/// That call needs the merchant keys, so the app never makes it. Your server
/// does, and can pass each entry of `cards` through unchanged: this type reads
/// it. The app shows the list, and your server charges the chosen [id] with
/// `POST api/direct-payment/charge-card`.
final class HesabeSavedCard {
  const HesabeSavedCard._({
    required this.id,
    required this.maskedNumber,
    required this.expiryMonth,
    required this.expiryYear,
    required this.brand,
    required this.nameOnCard,
  });

  /// Reads one entry of `cards`.
  ///
  /// Throws a [FormatException] when `card_id` or `card_number` is missing or
  /// unreadable.
  factory HesabeSavedCard.fromJson(Map<String, dynamic> json) {
    // Hesabe sends ids as numbers in some answers and as strings in others.
    final id = switch (json['card_id']) {
      final int number => number,
      final String text => int.tryParse(text),
      _ => null,
    };
    if (id == null) throw const FormatException('card_id is not a number');
    final number = json['card_number'];
    if (number is! String) {
      throw const FormatException('card_number is missing');
    }
    return HesabeSavedCard._(
      id: id,
      maskedNumber: number,
      expiryMonth: _text(json['expiry_month']) ?? '',
      expiryYear: _text(json['expiry_year']) ?? '',
      brand: _text(json['brand']) ?? '',
      nameOnCard: _text(json['name_on_card']),
    );
  }

  /// Hesabe's `card_id`. Only your server can charge or remove it.
  final int id;

  /// The card number as Hesabe masks it, `****0008`.
  final String maskedNumber;
  final String expiryMonth;
  final String expiryYear;

  /// The scheme as Hesabe writes it, `MASTERCARD` or `VISA`.
  final String brand;
  final String? nameOnCard;

  /// The digits Hesabe leaves visible, `0008`.
  String get lastFour {
    final digits = maskedNumber.replaceAll(RegExp(r'\D'), '');
    return digits.length <= 4 ? digits : digits.substring(digits.length - 4);
  }

  /// `MM/YY`, as printed on the card.
  String get expiry => '$expiryMonth/$expiryYear';

  /// A line for a list: `Mastercard •••• 0008`.
  String get displayName {
    const names = {
      'MASTERCARD': 'Mastercard',
      'VISA': 'Visa',
      'AMEX': 'American Express',
    };
    final key = brand.toUpperCase().replaceAll('_', ' ');
    return '${names[key] ?? _capitalized(key)} •••• $lastFour';
  }

  static String? _text(Object? value) => value is String ? value : null;

  /// Each word with a capital first letter and the rest in lower case:
  /// `UNION PAY` reads `Union Pay`.
  static String _capitalized(String text) => text
      .split(' ')
      .map(
        (word) => word.isEmpty
            ? word
            : word[0].toUpperCase() + word.substring(1).toLowerCase(),
      )
      .join(' ');

  @override
  bool operator ==(Object other) =>
      other is HesabeSavedCard &&
      other.id == id &&
      other.maskedNumber == maskedNumber &&
      other.expiryMonth == expiryMonth &&
      other.expiryYear == expiryYear &&
      other.brand == brand &&
      other.nameOnCard == nameOnCard;

  @override
  int get hashCode =>
      Object.hash(id, maskedNumber, expiryMonth, expiryYear, brand, nameOnCard);
}
