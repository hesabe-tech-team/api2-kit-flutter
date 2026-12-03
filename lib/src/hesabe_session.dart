import 'dart:convert';

import 'hesabe_error.dart';

/// One payment, as your server created it with Hesabe's Checkout API.
///
/// It holds the `response.data` string from the Checkout API answer and nothing
/// else. That string opens one payment and cannot create another, so it is safe
/// on the device. The merchant keys that produced it stay on your server.
final class HesabeSession {
  const HesabeSession._(this.data);

  /// Reads `response.data` from the Checkout API. A session created with
  /// `embeddedPayment` comes wrapped in base64 JSON; that form is accepted too.
  ///
  /// Throws [HesabeError.configuration] for anything else.
  factory HesabeSession({required String data}) {
    final trimmed = data.trim();
    if (_isHex(trimmed)) return HesabeSession._(trimmed);

    // An embedded session is base64 JSON {data, token, session_id, ...}.
    // Hesabe's payment page and checkout-details answer 400 for the wrapper and
    // take the inner `data` (sandbox, November 2026).
    try {
      final wrapper = jsonDecode(utf8.decode(base64.decode(trimmed)));
      if (wrapper is Map<String, dynamic>) {
        final inner = wrapper['data'];
        if (inner is String && _isHex(inner)) return HesabeSession._(inner);
      }
    } on FormatException {
      // Not base64, not UTF-8 or not JSON: reported below.
    }
    throw const HesabeError.configuration(
      "the session is not the response.data string from Hesabe's Checkout API",
    );
  }

  /// The hex string Hesabe's payment page and wallet scripts take as `data`.
  final String data;

  static final _hex = RegExp(r'^[0-9a-fA-F]+$');

  static bool _isHex(String text) => _hex.hasMatch(text);

  @override
  bool operator ==(Object other) =>
      other is HesabeSession && other.data == data;

  @override
  int get hashCode => data.hashCode;
}
