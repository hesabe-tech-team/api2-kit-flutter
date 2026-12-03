//  SANDBOX DEMO ONLY. Do not ship this file, and do not copy it into an app.
//
//  It does a merchant server's work inside the app, so the demo runs from
//  `flutter run` with nothing else to start. To do that it holds Hesabe's
//  published sandbox keys and encrypts with them.
//
//  In a live app the merchant keys and this code are on your server, never in
//  the app. Anything compiled into an app can be read out of it, so keys in an
//  app are keys anyone can use: to create sessions for any amount, to read
//  your transactions and to charge your customers' saved cards.
//
//  What to build instead: each method of `SandboxMerchantServer` is one
//  endpoint of your server, which the app calls over HTTPS. The paths are
//  yours to name.
//
//      POST /payments/session   {"quantity": 2, "saveCard": false}
//        answers  {"data": "9e5a960d...", "token": "842217...",
//                  "reference": "FLT-1795564800000", "amount": "0.500"}
//      POST /payments/confirm   {"token": "842217..."}
//        answers  {"paid": true, "status": "SUCCESSFUL", "transaction": {...}}
//      POST /cards/session      {}
//        answers  as /payments/session, with "amount": "0.000"
//      GET  /cards
//        answers  {"cards": [...]}, Hesabe's list unchanged
//      POST /cards/charge       {"cardId": 2001, "quantity": 2}
//        answers  {"paid": true, "status": "CAPTURED", "amount": "0.500", ...}
//      POST /cards/remove       {"cardId": 2001}
//        answers  {"removed": true}
//
//  Your server takes the customer from its own login, never from a value the
//  app sends, and it owns the price: the app says what was ordered, never what
//  it costs.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hesabe/hesabe.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// What can go wrong between the demo's server and Hesabe.
sealed class MerchantServerError implements Exception {
  const MerchantServerError(this.message);

  final String message;

  String get description;

  @override
  String toString() => description;
}

/// No answer arrived. Hesabe may still have acted on the request.
final class MerchantServerUnreachable extends MerchantServerError {
  const MerchantServerUnreachable(super.message);

  @override
  String get description => 'Could not reach Hesabe: $message';
}

/// Hesabe answered, and not with what was asked for.
final class MerchantServerRefused extends MerchantServerError {
  const MerchantServerRefused(super.message);

  @override
  String get description => 'The request was refused: $message';
}

/// A session created with Hesabe's Checkout API.
final class Order {
  const Order({
    required this.session,
    required this.token,
    required this.reference,
    required this.amount,
  });

  /// `response.data` from the Checkout API, which is all the SDK takes.
  final HesabeSession session;

  /// Hesabe's token for the session. The outcome is looked up by it.
  final String token;
  final String reference;

  /// The amount Hesabe was asked for, with three decimals.
  final String amount;
}

/// What the server found when it asked Hesabe about a payment itself.
final class Confirmation {
  const Confirmation({
    required this.paid,
    required this.status,
    required this.transaction,
  });

  factory Confirmation.fromJson(Map<String, dynamic> json) {
    final transaction = json['transaction'];
    return Confirmation(
      paid: json['paid'] == true,
      status: json['status'] as String? ?? 'UNKNOWN',
      transaction: transaction is Map<String, dynamic>
          ? HesabeTransaction.fromJson(transaction)
          : null,
    );
  }

  /// The status the server reports when Hesabe has no transaction for the
  /// token.
  static const notFound = 'NOT_FOUND';

  final bool paid;

  /// Hesabe's status word, or `NOT_FOUND`.
  final String status;

  /// Hesabe's record as the server read it.
  final HesabeTransaction? transaction;

  Map<String, dynamic> toJson() => {
    'paid': paid,
    'status': status,
    'transaction': transaction?.toJson(),
  };
}

/// Hesabe's answer to the server charging a saved card.
final class Charge {
  const Charge({
    required this.paid,
    required this.status,
    this.amount,
    this.reference,
    this.token,
    this.paymentId,
    this.transactionId,
    this.trackId,
    this.auth,
    this.paidOn,
    this.message,
    this.raw,
  });

  factory Charge.fromJson(Map<String, dynamic> json) => Charge(
    paid: json['paid'] == true,
    status: json['status'] as String? ?? 'UNKNOWN',
    amount: json['amount'] as String?,
    reference: json['reference'] as String?,
    token: json['token'] as String?,
    paymentId: json['paymentId'] as String?,
    transactionId: json['transactionId'] as String?,
    trackId: json['trackId'] as String?,
    auth: json['auth'] as String?,
    paidOn: json['paidOn'] as String?,
    message: json['message'] as String?,
    raw: json['raw'] as String?,
  );

  final bool paid;

  /// Hesabe's result code, `CAPTURED` when paid. `DECLINED` when the card was
  /// refused.
  final String status;
  final String? amount;
  final String? reference;
  final String? token;
  final String? paymentId;
  final String? transactionId;
  final String? trackId;

  /// The issuer's authorisation code.
  final String? auth;

  /// Kuwait time (UTC+3) with no zone, as Hesabe writes it.
  final String? paidOn;

  /// Why the charge did not go through.
  final String? message;

  /// Hesabe's whole answer as indented JSON.
  final String? raw;

  Map<String, dynamic> toJson() => {
    'paid': paid,
    'status': status,
    'amount': amount,
    'reference': reference,
    'token': token,
    'paymentId': paymentId,
    'transactionId': transactionId,
    'trackId': trackId,
    'auth': auth,
    'paidOn': paidOn,
    'message': message,
    'raw': raw,
  };
}

/// The demo's stand-in for your server: every Hesabe call that needs the
/// merchant keys. Each method is one endpoint of the server you build, named
/// in its comment.
final class SandboxMerchantServer {
  const SandboxMerchantServer();

  // Hesabe's published sandbox account. Yours come from Merchant Panel,
  // Profile, Merchant Keys, and exist on your server only.
  static const _merchantCode = '842217';
  static const _accessCode = 'c333729b-d060-4b74-a49d-7686a8353481';

  /// The AES-256 key, 32 characters.
  static const _secretKey = 'PkW64zMe5NVdrlPVNnjo2Jy9nOb7v1Xg';

  /// The AES initialisation vector, 16 characters.
  static const _ivKey = '5NVdrlPVNnjo2Jy9';

  /// Fixed to the sandbox. Nothing in this file can reach the live gateway.
  static final _gateway = Uri.parse('https://sandbox.hesabe.com');

  /// The server owns the price, in fils. The app sends what was ordered, never
  /// what it costs.
  static const _unitPrice = 250;

  // Payments

  /// `POST /payments/session`. Creates the session the SDK pays.
  ///
  /// [saveCard] puts the customer on the session, so Hesabe's card form offers
  /// to save the card.
  Future<Order> createSession({
    required int quantity,
    bool saveCard = false,
  }) async {
    final amount = _price(quantity);
    final customer = saveCard ? await _customerID() : null;
    return _checkout(
      amount: amount,
      reference: 'FLT-${_stamp()}',
      customer: customer,
    );
  }

  /// `POST /payments/confirm`. Asks Hesabe about a payment with the merchant
  /// keys. What the app reports travelled through the customer's device, so
  /// this answer, not the SDK's, is the one that releases an order.
  Future<Confirmation> confirm({required String token}) async {
    // The token goes into the path, so it must not be able to change the path.
    if (!RegExp(r'^[0-9A-Za-z]+$').hasMatch(token)) {
      throw const MerchantServerRefused('the token is not alphanumeric');
    }
    final answer = await _send('GET', 'api/transaction/$token');
    // A session nobody has paid has no transaction, and Hesabe says "not
    // found".
    if (answer.isNotFound) {
      return const Confirmation(
        paid: false,
        status: Confirmation.notFound,
        transaction: null,
      );
    }
    final record = answer.record();
    return Confirmation(
      paid: _isPaid(record),
      status: _text(record['status']) ?? 'UNKNOWN',
      transaction: record['status'] is String
          ? HesabeTransaction.fromJson(record)
          : null,
    );
  }

  // Saved cards

  /// `POST /cards/session`. A session that saves a card and charges nothing:
  /// amount `0.000` with the customer. The SDK shows Hesabe's card form for it
  /// and reports `PaymentResult.cardSaved`.
  Future<Order> createCardSession() async {
    final customer = await _customerID();
    return _checkout(
      amount: 0,
      reference: 'FLT-CARD-${_stamp()}',
      customer: customer,
    );
  }

  /// `GET /cards`. The customer's saved cards, as Hesabe lists them. The SDK's
  /// `HesabeSavedCard` reads each entry unchanged.
  Future<List<HesabeSavedCard>> savedCards() async {
    final customer = await _storedCustomerID();
    if (customer == null) return [];
    final answer = await _send('GET', 'api/direct-payment/cards', {
      'customer_id': customer,
    });
    final list = answer.payload()['cards'];
    if (list is! List) return [];
    try {
      return [
        for (final entry in list)
          if (entry is Map<String, dynamic>) HesabeSavedCard.fromJson(entry),
      ];
    } on FormatException {
      throw const MerchantServerRefused(
        "Hesabe's list of cards could not be read",
      );
    }
  }

  /// `POST /cards/charge`. Charges a saved card. There is no page and no 3-D
  /// Secure: Hesabe authenticated the card when it was saved. The answer is
  /// Hesabe's own, so the payment is already confirmed.
  Future<Charge> charge(HesabeSavedCard card, {required int quantity}) async {
    final amount = hesabeAmount(_price(quantity));
    final customer = await _storedCustomerID();
    if (customer == null) {
      throw const MerchantServerRefused('this card is not saved');
    }
    final reference = 'FLT-${_stamp()}';
    // With the customer on the charge, Hesabe refuses a card saved by anyone
    // else. Sent once and never again: Hesabe has no idempotency keys, so a
    // retry is a second charge.
    final answer = await _send('POST', 'api/direct-payment/charge-card', {
      'card_id': card.id,
      'amount': amount,
      'customer_id': customer,
      'order_reference': reference,
    });
    // The card was refused. That is an answer, not a request that went wrong.
    if (answer.isDecline) {
      return Charge(
        paid: false,
        status: 'DECLINED',
        amount: amount,
        reference: reference,
        message: answer.message,
      );
    }
    final payment = answer.payload();
    return Charge(
      paid: _isPaid(payment),
      status: _text(payment['resultCode']) ?? 'UNKNOWN',
      amount: _text(payment['amount']) ?? amount,
      reference: reference,
      token: _text(payment['paymentToken']),
      paymentId: _text(payment['paymentId']),
      transactionId: _text(payment['transactionId']),
      trackId: _text(payment['trackID']),
      auth: _text(payment['auth']),
      paidOn: _text(payment['paidOn']),
      raw: _prettyJSON(payment),
    );
  }

  /// `POST /cards/remove`. Hesabe's call takes any card id of the merchant, so
  /// the server checks that the card belongs to this customer first.
  Future<void> remove(HesabeSavedCard card) async {
    final cards = await savedCards();
    if (!cards.any((saved) => saved.id == card.id)) {
      throw const MerchantServerRefused('this card is not saved');
    }
    final answer = await _send(
      'DELETE',
      'api/direct-payment/cards/${card.id}',
      const {},
    );
    answer.payload();
  }

  // The customer

  static const _customerKey = 'com.hesabe.demo.customer.$_merchantCode';

  static Future<int?> _storedCustomerID() =>
      SharedPreferencesAsync().getInt(_customerKey);

  /// The Hesabe customer the saved cards belong to. The demo has one, created
  /// on first use and remembered on the device. Your server keeps one per user
  /// account, in the user's row.
  Future<int> _customerID() async {
    final existing = await _storedCustomerID();
    if (existing != null) return existing;
    // Hesabe refuses a second customer with the same email or mobile number.
    final stamp = _stamp();
    final digits = stamp.substring(stamp.length - 8);
    final answer = await _send('POST', 'api/direct-payment/customer', {
      'name': 'Demo Customer',
      'email': 'flutter-demo-$digits@example.com',
      'mobile_number': digits,
    });
    final id = int.tryParse(_text(answer.payload()['customer_id']) ?? '');
    if (id == null) {
      throw const MerchantServerRefused('Hesabe did not return a customer');
    }
    await SharedPreferencesAsync().setInt(_customerKey, id);
    return id;
  }

  // Hesabe's Checkout API

  /// `POST https://sandbox.hesabe.com/checkout`, the call that creates a
  /// session.
  ///
  /// [amount] is in fils. [customer] is the Hesabe customer a card may be
  /// saved for.
  Future<Order> _checkout({
    required int amount,
    required String reference,
    required int? customer,
  }) async {
    final total = hesabeAmount(amount);
    final answer = await _send('POST', 'checkout', {
      'amount': total,
      'currency': 'KWD',
      // 0 leaves the method to the app and the card gateway to Hesabe, so one
      // session serves KNET, cards and Apple Pay on any account.
      'paymentType': 0,
      'orderReferenceNumber': reference,
      // The address the SDK watches for. Its page is never shown.
      'responseUrl': Config.returnURL.toString(),
      'failureUrl': Config.returnURL.toString(),
      'version': '2.0',
      // With these, Hesabe's card form offers to save the card. A session
      // with a customer is a version 3.0 request.
      if (customer != null) ...{
        'saveCard': true,
        'customer_id': customer,
        'version': '3.0',
      },
    });
    // `data` is what the SDK takes. It opens this one payment and nothing
    // else.
    final data = answer.payload()['data'];
    final token = _text(answer.envelope['token']);
    if (data is! String || token == null) {
      throw const MerchantServerRefused('Hesabe returned no session');
    }
    try {
      return Order(
        session: HesabeSession(data: data),
        token: token,
        reference: reference,
        amount: total,
      );
    } on HesabeError catch (error) {
      throw MerchantServerRefused(error.description);
    }
  }

  int _price(int quantity) {
    if (quantity < 1 || quantity > 20) {
      throw const MerchantServerRefused('the quantity must be from 1 to 20');
    }
    return _unitPrice * quantity;
  }

  // Hesabe's wire format

  static const _cipher = _HesabeCipher(secretKey: _secretKey, ivKey: _ivKey);

  /// Sends one request to Hesabe. The access code is a header. A payload gains
  /// the merchant code and goes out encrypted as `data`: in the query of a
  /// GET, in the body of anything else.
  Future<_Answer> _send(
    String method,
    String path, [
    Map<String, Object?>? payload,
  ]) async {
    var url = _gateway.replace(path: '/$path');
    String? body;
    if (payload != null) {
      final data = _cipher.encrypt(
        utf8.encode(jsonEncode({...payload, 'merchantCode': _merchantCode})),
      );
      if (method == 'GET') {
        url = url.replace(queryParameters: {'data': data});
      } else {
        body = jsonEncode({'data': data});
      }
    }

    final request = http.Request(method, url)
      // Hesabe never redirects an API call, and following one would send the
      // access code to wherever it points.
      ..followRedirects = false
      ..headers.addAll(const {
        'accessCode': _accessCode,
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      });
    if (body != null) request.body = body;

    final client = http.Client();
    try {
      final response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 30)),
      );
      return _Answer(
        status: response.statusCode,
        envelope: _envelope(response.body, response.statusCode),
      );
    } on TimeoutException {
      throw const MerchantServerUnreachable('the request timed out');
    } on SocketException catch (error) {
      throw MerchantServerUnreachable(error.message);
    } on http.ClientException catch (error) {
      throw MerchantServerUnreachable(error.message);
    } on IOException {
      throw const MerchantServerUnreachable('the connection failed');
    } finally {
      client.close();
    }
  }

  /// Hesabe answers in hex ciphertext when it accepts a request and in plain
  /// JSON for most refusals, so the body is read for what it is, not for what
  /// the status code suggests.
  static Map<String, dynamic> _envelope(String body, int status) {
    final text = body.trim();
    if (_isHex(text)) return _decrypted(text);
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      json = null;
    }
    if (json is String && _isHex(json)) return _decrypted(json);
    if (json is Map<String, dynamic>) {
      final response = json['response'];
      if (response is String && _isHex(response)) return _decrypted(response);
      return json;
    }
    throw MerchantServerRefused(
      'Hesabe answered HTTP $status with nothing readable',
    );
  }

  static Map<String, dynamic> _decrypted(String hex) {
    try {
      final object = jsonDecode(utf8.decode(_cipher.decrypt(hex)));
      if (object is Map<String, dynamic>) return object;
    } on FormatException {
      // Reported below.
    }
    throw const MerchantServerRefused("Hesabe's answer could not be decrypted");
  }

  // Reading Hesabe's answers

  /// True only when Hesabe says the money moved. The numeric status decides
  /// when there is one: it does not change with casing or wording.
  static bool _isPaid(Map<String, dynamic> record) {
    final code = int.tryParse(_text(record['payment_status']) ?? '');
    // 1 is paid. 6 is paid through a multivendor split.
    if (code != null) return code == 1 || code == 6;
    return const ['status', 'result_code', 'resultCode'].any((key) {
      final word = record[key];
      return word is String &&
          const {
            'SUCCESSFUL',
            'SUCCESS',
            'CAPTURED',
            'PAID',
          }.contains(word.trim().toUpperCase());
    });
  }

  /// Hesabe sends ids as strings in some answers and as numbers in others.
  static String? _text(Object? value) => switch (value) {
    final String text => text,
    final num number => number.toString(),
    _ => null,
  };

  static String _prettyJSON(Map<String, dynamic> object) =>
      const JsonEncoder.withIndent('  ').convert(_sorted(object));

  static Object? _sorted(Object? value) => switch (value) {
    final Map<String, dynamic> map => {
      for (final key in map.keys.toList()..sort()) key: _sorted(map[key]),
    },
    final List<dynamic> list => [for (final item in list) _sorted(item)],
    _ => value,
  };

  /// Milliseconds since 1970, for a reference no other order of the demo has.
  static String _stamp() => DateTime.now().millisecondsSinceEpoch.toString();
}

/// One answer from Hesabe: the HTTP status and the envelope, decrypted.
final class _Answer {
  const _Answer({required this.status, required this.envelope});

  /// What Hesabe's message says when a card is refused.
  static const _declineWords = [
    'insufficient funds',
    'do not honour',
    'do not honor',
    'declined',
    'not eligible for merchant-initiated charge',
    'expired card',
    'stolen',
    'lost card',
    'invalid card',
  ];

  final int status;
  final Map<String, dynamic> envelope;

  /// Hesabe sets `status` to false when it refuses, and does not always change
  /// the HTTP status to match.
  bool get isRefusal => envelope['status'] == false || status >= 300;

  /// Hesabe's words for a refusal, or the field errors when it lists those.
  String get message {
    final message = envelope['message'];
    if (message is String && message.isNotEmpty) return message;
    final fields = envelope['data'];
    if (fields is Map<String, dynamic>) {
      final lines = [
        for (final MapEntry(:key, :value) in fields.entries)
          if (value is List) '$key: ${value.whereType<String>().join(' ')}',
      ]..sort();
      if (lines.isNotEmpty) return lines.join('\n');
    }
    return 'Hesabe answered HTTP $status';
  }

  /// True when Hesabe has nothing under the key that was looked up. It says so
  /// with HTTP 404 or in the message, and not always with both.
  bool get isNotFound =>
      status == 404 ||
      (isRefusal && message.toLowerCase().contains('not found'));

  /// True when the card was refused, by its issuer or by Hesabe: "Invalid card
  /// or customer" for a card the customer never saved (sandbox, November
  /// 2026). Hesabe reports both as a refused request whose message says why.
  bool get isDecline {
    if (!isRefusal || const [401, 403, 429].contains(status)) return false;
    final words = message.toLowerCase();
    return _declineWords.any(words.contains);
  }

  /// What was asked for: `response`, or `data` in the answers that name it so.
  Map<String, dynamic> payload() {
    if (isRefusal) throw MerchantServerRefused(message);
    final response = envelope['response'];
    if (response is Map<String, dynamic>) return response;
    final data = envelope['data'];
    return data is Map<String, dynamic> ? data : const {};
  }

  /// A transaction's fields. Hesabe's lookups do not agree on where the record
  /// sits: it is the answer itself, or one level down in `data`.
  Map<String, dynamic> record() {
    final payload = this.payload();
    final inner = payload['data'];
    if (inner is Map<String, dynamic> && inner['status'] != null) return inner;
    return payload;
  }
}

/// AES-256-CBC as Hesabe uses it: the payload is padded to a 32-byte block,
/// not AES's 16, every pad byte holds the pad length, and the result is
/// written as lowercase hex.
final class _HesabeCipher {
  const _HesabeCipher({required this.secretKey, required this.ivKey});

  final String secretKey;
  final String ivKey;

  static const _unreadable = MerchantServerRefused(
    "Hesabe's answer could not be decrypted",
  );

  String encrypt(List<int> plaintext) {
    final padLength = 32 - plaintext.length % 32;
    final padded = Uint8List.fromList([
      ...plaintext,
      ...List.filled(padLength, padLength),
    ]);
    return [
      for (final byte in _crypt(padded, encrypting: true))
        byte.toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  Uint8List decrypt(String hex) {
    final ciphertext = Uint8List(hex.length ~/ 2);
    for (var index = 0; index < ciphertext.length; index++) {
      final byte = int.tryParse(
        hex.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
      if (byte == null) throw _unreadable;
      ciphertext[index] = byte;
    }
    final padded = _crypt(ciphertext, encrypting: false);
    // Every pad byte holds the pad length. Some of Hesabe's answers are padded
    // with zeros instead.
    final last = padded.isEmpty ? 0 : padded.last;
    if (last >= 1 &&
        last <= 32 &&
        last <= padded.length &&
        padded.sublist(padded.length - last).every((byte) => byte == last)) {
      return padded.sublist(0, padded.length - last);
    }
    var end = padded.length;
    while (end > 0 && padded[end - 1] == 0) {
      end -= 1;
    }
    return padded.sublist(0, end);
  }

  Uint8List _crypt(Uint8List input, {required bool encrypting}) {
    final key = utf8.encode(secretKey);
    final iv = utf8.encode(ivKey);
    if (key.length != 32 || iv.length != 16) {
      throw const MerchantServerRefused(
        'the secret key must be 32 bytes and the IV key 16 bytes',
      );
    }
    if (input.length % 16 != 0) throw _unreadable;
    // No padding scheme: Hesabe's padding is added and removed above, not by
    // the cipher.
    final cipher = CBCBlockCipher(AESEngine())
      ..init(encrypting, ParametersWithIV(KeyParameter(key), iv));
    final output = Uint8List(input.length);
    for (var offset = 0; offset < input.length; offset += 16) {
      cipher.processBlock(input, offset, output, offset);
    }
    return output;
  }
}

bool _isHex(String text) =>
    text.isNotEmpty &&
    text.length.isEven &&
    RegExp(r'^[0-9a-fA-F]+$').hasMatch(text);
