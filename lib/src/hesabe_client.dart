import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import 'checkout_details.dart';
import 'hesabe_environment.dart';
import 'hesabe_error.dart';
import 'hesabe_pending_payments.dart';
import 'hesabe_session.dart';
import 'hesabe_transaction.dart';
import 'payment_method.dart';

/// The calls a device can make to Hesabe with a session and no merchant key:
/// read the session, build the payment page's address, and ask how the payment
/// ended.
///
/// Creating a session, refunds and everything else that needs the access code
/// or the secret key belong on your server.
final class HesabeClient {
  /// [httpClient] sends the requests when given, and the caller closes it.
  /// Without one, each request uses a client of its own.
  HesabeClient({required this.environment, http.Client? httpClient})
    : _httpClient = httpClient,
      _pause = _sleep;

  /// A client whose waits between lookups are replaced, so a test does not
  /// take ten seconds.
  @visibleForTesting
  HesabeClient.withPause({
    required this.environment,
    required http.Client httpClient,
    required Future<void> Function(Duration) pause,
  }) : _httpClient = httpClient,
       _pause = pause;

  final HesabeEnvironment environment;
  final http.Client? _httpClient;
  final Future<void> Function(Duration) _pause;

  // Session

  /// Reads the session's amount and enabled payment methods.
  ///
  /// Throws [HesabeError.rejected] when Hesabe does not accept the session,
  /// which is also its answer for one that was already paid, and
  /// [HesabeError.connection] when Hesabe cannot be reached.
  Future<CheckoutDetails> details(HesabeSession session) async {
    final answer = await _send(
      _endpoint('api/checkout-details', {'data': session.data}),
    );
    final envelope = answer.envelope;
    final status = envelope?['status'];
    if (envelope == null || status is! bool) {
      throw HesabeError.rejected('Hesabe answered HTTP ${answer.statusCode}');
    }
    final details = _details(envelope['response']);
    if (answer.statusCode != 200 || !status || details == null) {
      final message = envelope['message'];
      throw HesabeError.rejected(
        message is String
            ? message
            : 'Hesabe answered HTTP ${answer.statusCode}',
      );
    }
    return details;
  }

  /// The address of the payment page for a session.
  ///
  /// [method] is the payment type to open directly. A session created with
  /// `paymentType` 0 goes straight to that method's page: `paymentType=1`
  /// answered with a redirect to KNET (sandbox, November 2026). `null` opens
  /// Hesabe's own page, which lists every enabled method.
  Uri paymentURL(HesabeSession session, {PaymentMethod? method}) =>
      _endpoint('payment', {
        'data': session.data,
        if (method != null) 'paymentType': method.rawValue.toString(),
      });

  /// The address of Hesabe's embedded card form for a session: the card fields
  /// and the pay button, served by Hesabe, with 3-D Secure inside the same
  /// page.
  ///
  /// Hesabe answers a request for it that carries a desktop user agent with
  /// HTTP 403: a desktop browser's, and the one an iPad web view sends when it
  /// asks for desktop pages (sandbox, December 2026).
  ///
  /// [language] is `ar` for Arabic. Anything else is English.
  Uri cardFormURL(HesabeSession session, {String? language}) =>
      _endpoint('pay/webview', {
        'data': session.data,
        if (language != null) 'locale': language.startsWith('ar') ? 'ar' : 'en',
      });

  // Outcome

  /// Every attempt Hesabe recorded for a session token. Empty when it has
  /// none, which means no payment reached Hesabe.
  ///
  /// Throws [HesabeError.connection] when Hesabe cannot be reached or does not
  /// answer as expected.
  Future<List<HesabeTransaction>> transactions({required String token}) async {
    // The token goes into the path, so it must not be able to change the path.
    if (!_alphanumeric.hasMatch(token)) {
      throw const HesabeError.configuration(
        'the session token is not alphanumeric',
      );
    }
    final answer = await _send(
      _endpoint('api/transaction/enquire/$token', const {}),
    );
    final envelope = answer.envelope;
    final status = envelope?['status'];

    // An unpaid session answers 404
    // {"status":false,"message":"Transaction not found"}.
    if (answer.statusCode == 404 && status == false) return [];
    if (answer.statusCode != 200 || envelope == null || status is! bool) {
      throw HesabeError.connection('Hesabe answered HTTP ${answer.statusCode}');
    }
    return _transactions(envelope['data']);
  }

  /// Asks Hesabe how a payment ended.
  ///
  /// [afterReturn] is `true` when the customer came back from the payment
  /// page, so a transaction is expected and the lookup is repeated for about
  /// ten seconds while Hesabe records it. `false` when the customer closed the
  /// page: one lookup, and no transaction means [PaymentResult.canceled].
  ///
  /// It never throws. A lookup that fails in any way is counted as no answer
  /// from Hesabe, and the result is [PaymentResult.unconfirmed].
  Future<PaymentResult> settle({
    required String token,
    required bool afterReturn,
  }) async {
    // Five lookups at most: Hesabe limits lookups to 30 a minute.
    final waits = afterReturn ? const [0, 1, 2, 3, 4] : const [0];
    HesabeTransaction? unsettled;
    var lastError = const HesabeError.noTransaction();

    for (final wait in waits) {
      if (wait > 0) await _pause(Duration(seconds: wait));
      try {
        final attempts = await transactions(token: token);
        for (final attempt in attempts) {
          if (attempt.isPaid) return PaymentResult.paid(attempt);
        }
        for (final attempt in attempts) {
          if (attempt.isCardSaved) return PaymentResult.cardSaved(attempt);
        }
        for (final attempt in attempts) {
          if (attempt.isFailed) return PaymentResult.failed(attempt);
        }
        unsettled = attempts.firstOrNull ?? unsettled;
        lastError = const HesabeError.noTransaction();
      } on HesabeError catch (error) {
        lastError = error;
      } catch (error) {
        // The checkout sheet waits here with Cancel switched off, so nothing
        // may leave this loop as an exception.
        lastError = HesabeError.connection(
          'the lookup failed (${error.runtimeType})',
        );
      }
    }

    if (unsettled != null) return PaymentResult.pending(unsettled);
    if (!afterReturn && lastError is HesabeNoTransactionError) {
      return const PaymentResult.canceled();
    }
    return PaymentResult.unconfirmed(lastError);
  }

  // Pending payments

  /// Settles payments this device started and never saw the end of: the app
  /// was closed during 3-D Secure, or the customer never came back from a
  /// banking app. Call it at launch. Each payment is reported once it is paid,
  /// saved or failed.
  Future<List<PaymentResult>> recoverPayments() async {
    await HesabePendingPayments.prune();
    final settled = <PaymentResult>[];
    for (final pending in await HesabePendingPayments.all()) {
      if (pending.environment != environment) continue;
      final result = await settle(token: pending.token, afterReturn: false);
      switch (result) {
        case PaymentPaid() || PaymentCardSaved() || PaymentFailed():
          await HesabePendingPayments.resolve(pending.token);
          settled.add(result);
        case PaymentPending() ||
            PaymentCanceled() ||
            PaymentUnconfirmed() ||
            PaymentNotStarted():
          continue;
      }
    }
    return settled;
  }

  // Transport

  static final _alphanumeric = RegExp(r'^[0-9a-zA-Z]+$');

  Uri _endpoint(String path, Map<String, String> query) => environment.baseURL
      .replace(path: '/$path', queryParameters: query.isEmpty ? null : query);

  /// Sends one request and reads the JSON object in the answer. Whatever goes
  /// wrong on the way leaves as a [HesabeError].
  Future<({int statusCode, Map<String, dynamic>? envelope})> _send(
    Uri url,
  ) async {
    final client = _httpClient ?? http.Client();
    try {
      final response = await client
          .get(url, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));
      // The bytes, not `response.body`: that getter throws on a Content-Type
      // header it cannot parse.
      return (
        statusCode: response.statusCode,
        envelope: _object(response.bodyBytes),
      );
    } on HesabeError {
      rethrow;
    } on TimeoutException {
      throw const HesabeError.connection('the request timed out');
    } on SocketException catch (error) {
      // Only the message: the exception's own text can carry the address,
      // which holds the session.
      throw HesabeError.connection(error.message);
    } on http.ClientException catch (error) {
      throw HesabeError.connection(error.message);
    } on IOException {
      throw const HesabeError.connection('the connection failed');
    } catch (error) {
      // Only the type, for the same reason.
      throw HesabeError.connection('the request failed (${error.runtimeType})');
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  static Future<void> _sleep(Duration duration) => Future.delayed(duration);

  // Wire shapes

  /// The JSON object in a body. `null` when the body is not UTF-8, not JSON or
  /// not an object.
  static Map<String, dynamic>? _object(List<int> body) {
    try {
      final decoded = jsonDecode(utf8.decode(body));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static CheckoutDetails? _details(Object? response) {
    if (response is! Map<String, dynamic>) return null;
    try {
      return CheckoutDetails.fromJson(response);
    } on FormatException {
      return null;
    }
  }

  /// `{"status":true,"message":"Transaction found","data":{"data":[...]}}`
  static List<HesabeTransaction> _transactions(Object? data) {
    if (data is! Map<String, dynamic>) return [];
    final list = data['data'];
    try {
      if (list is List) {
        return [
          for (final entry in list)
            if (entry is Map<String, dynamic>)
              HesabeTransaction.fromJson(entry),
        ];
      }
      return [HesabeTransaction.fromJson(data)];
    } on FormatException {
      return [];
    }
  }
}
