import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesabe/hesabe.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fakes.dart';

/// Answers Hesabe gave on the sandbox in November 2026, replayed without a
/// network.
void main() {
  const hex =
      '9e5a960de9a5c9abb43fad522fab51d1567a51fae68b520666a373cf417c7591';

  String fixture(String name) =>
      File('test/fixtures/$name.json').readAsStringSync();

  /// A client whose every request is answered from [answers], in order. The
  /// last answer repeats. Requested addresses are recorded in [log].
  HesabeClient client(List<(int, String)> answers, {List<Uri>? log}) {
    final urls = log ?? <Uri>[];
    return HesabeClient.withPause(
      environment: HesabeEnvironment.sandbox,
      httpClient: MockClient((request) async {
        urls.add(request.url);
        final index = urls.length - 1;
        final (status, body) = answers[index.clamp(0, answers.length - 1)];
        return http.Response(body, status);
      }),
      pause: (_) async {},
    );
  }

  /// A client that gets [response] for every request, or has [response]
  /// thrown at it when it is not a response.
  HesabeClient answering(Object response) => HesabeClient.withPause(
    environment: HesabeEnvironment.sandbox,
    httpClient: MockClient(
      (_) async => response is http.Response ? response : throw response,
    ),
    pause: (_) async {},
  );

  group('Session', () {
    test('takes the hex data', () {
      expect(HesabeSession(data: ' $hex\n').data, hex);
    });

    test('unwraps an embedded session', () {
      final wrapper = utf8.encode(
        jsonEncode({
          'data': hex,
          'token': '84221700000000000000000000004',
          'payment_types': ['1', '2'],
        }),
      );
      expect(HesabeSession(data: base64.encode(wrapper)).data, hex);
    });

    test('refuses anything else', () {
      expect(() => HesabeSession(data: ''), throwsA(isA<HesabeError>()));
      expect(
        () =>
            HesabeSession(data: 'https://sandbox.hesabe.com/payment?data=$hex'),
        throwsA(isA<HesabeError>()),
      );
    });
  });

  group('Details', () {
    test('read the sandbox answer', () async {
      final log = <Uri>[];
      final answer = fixture('checkout-details');
      final session = HesabeSession(data: hex);
      final details = await client([(200, answer)], log: log).details(session);

      expect(details.token, '84221700000000000000000000002');
      expect(details.formattedAmount, 'KWD 1.000');
      expect(details.requestedMethod, const PaymentMethod(0));
      expect(details.paymentMethods, contains(PaymentMethod.knet));
      expect(details.paymentMethods, contains(PaymentMethod.amex));
      expect(
        details.paymentMethods.any((method) => method.isGooglePay),
        isTrue,
      );
      expect(details.applePayMethods, const [
        PaymentMethod(9),
        PaymentMethod(10),
        PaymentMethod(11),
        PaymentMethod(13),
      ]);
      expect(details.directGateways, const [PaymentMethod.cardCyberSource]);
      expect(details.directCardSchemes, ['VISA', 'MASTERCARD']);
      expect(details.hasCustomer, isFalse);
      expect(details.offersCardSaving, isFalse);
      expect(details.isCardVerification, isFalse);

      expect(
        log.first.toString(),
        'https://sandbox.hesabe.com/api/checkout-details?data=$hex',
      );
    });

    test('reject a session Hesabe refuses', () async {
      final answer = fixture('checkout-details-rejected');
      final session = HesabeSession(data: hex);
      await expectLater(
        client([(400, answer)]).details(session),
        throwsA(const HesabeError.rejected('Failed to decrypt data parameter')),
      );
    });

    test('recognise a session that only saves a card', () async {
      final answer = fixture('checkout-details-verify');
      final session = HesabeSession(data: hex);
      final details = await client([(200, answer)]).details(session);

      expect(details.formattedAmount, 'KWD 0.000');
      expect(details.hasCustomer, isTrue);
      expect(details.offersCardSaving, isTrue);
      expect(details.isCardVerification, isTrue);
      expect(details.directGateways, const [PaymentMethod.card]);
    });
  });

  group('Methods', () {
    test('cards use the form on either gateway', () async {
      final session = HesabeSession(data: hex);
      // The sandbox on 27 November 2026: types 2 and 5 enabled, the form on
      // gateway 5.
      final cyberSource = await client([
        (200, fixture('checkout-details')),
      ]).details(session);
      expect(
        cyberSource.offered(
          from: const [
            PaymentMethod.knet,
            PaymentMethod.card,
            PaymentMethod.amex,
          ],
        ),
        const [PaymentMethod.knet, PaymentMethod.card, PaymentMethod.amex],
      );
      expect(cyberSource.usesCardForm(PaymentMethod.card), isTrue);
      expect(cyberSource.usesCardForm(PaymentMethod.cardCyberSource), isTrue);
      // American Express is not among the schemes the form lists, and KNET is
      // no card.
      expect(cyberSource.usesCardForm(PaymentMethod.amex), isFalse);
      expect(cyberSource.usesCardForm(PaymentMethod.knet), isFalse);

      // The sandbox on 17 November 2026: the form on gateway 2.
      final mpgs = await client([
        (200, fixture('checkout-details-verify')),
      ]).details(session);
      expect(mpgs.usesCardForm(PaymentMethod.card), isTrue);
    });

    test('a card type stands for the one the account has', () async {
      // The lists a production account answered with on 27 November 2026:
      // cards through CyberSource, type 5, and no type 2.
      final answer = fixture('checkout-details-cybersource');
      final details = await client([
        (200, answer),
      ]).details(HesabeSession(data: hex));

      expect(
        details.offered(
          from: const [
            PaymentMethod.knet,
            PaymentMethod.card,
            PaymentMethod.amex,
          ],
        ),
        const [PaymentMethod.knet, PaymentMethod.cardCyberSource],
      );
      expect(
        details.offered(
          from: const [PaymentMethod.card, PaymentMethod.cardCyberSource],
        ),
        const [PaymentMethod.cardCyberSource],
      );
      // Google Pay is enabled on the account and is never offered.
      expect(
        details.offered(from: const [PaymentMethod.amex, PaymentMethod(16)]),
        isEmpty,
      );
      expect(details.usesCardForm(PaymentMethod.cardCyberSource), isTrue);
    });

    test('without a direct gateway a card opens the payment page', () async {
      const answer =
          '{"status":true,"response":{"token":"8422173","amount":1,'
          '"paymentMethods":[1,2]}}';
      final details = await client([
        (200, answer),
      ]).details(HesabeSession(data: hex));

      expect(details.offered(from: const [PaymentMethod.card]), const [
        PaymentMethod.card,
      ]);
      expect(details.usesCardForm(PaymentMethod.card), isFalse);
    });
  });

  group('Payment page', () {
    test("payment URL opens Hesabe's page or one method", () {
      final client = HesabeClient(environment: HesabeEnvironment.production);
      final session = HesabeSession(data: hex);
      expect(
        client.paymentURL(session).toString(),
        'https://api.hesabe.com/payment?data=$hex',
      );
      expect(
        client.paymentURL(session, method: PaymentMethod.knet).toString(),
        'https://api.hesabe.com/payment?data=$hex&paymentType=1',
      );
    });

    test('a logo is named by its payment type', () {
      expect(
        PaymentMethod.card.logoURL.toString(),
        'https://hesabe-assets-ir.s3.eu-west-1.amazonaws.com/landingpage/assets/2.png',
      );
    });

    test('card form URL carries the session and the language', () {
      final client = HesabeClient(environment: HesabeEnvironment.sandbox);
      final session = HesabeSession(data: hex);
      expect(
        client.cardFormURL(session).toString(),
        'https://sandbox.hesabe.com/pay/webview?data=$hex',
      );
      expect(
        client.cardFormURL(session, language: 'ar-KW').toString(),
        'https://sandbox.hesabe.com/pay/webview?data=$hex&locale=ar',
      );
      expect(
        client.cardFormURL(session, language: 'fr').toString(),
        'https://sandbox.hesabe.com/pay/webview?data=$hex&locale=en',
      );
    });
  });

  group('Outcome', () {
    test('settle reports a paid payment', () async {
      final log = <Uri>[];
      final paid = fixture('enquiry-paid');
      final result = await client(
        [(200, paid)],
        log: log,
      ).settle(token: '84221700000000000000000000001', afterReturn: true);

      expect(result, isA<PaymentPaid>());
      final transaction = (result as PaymentPaid).transaction;
      expect(transaction.amount, '25.000');
      expect(transaction.orderReference, 'ORDER-1001');
      expect(transaction.paymentType, 'KNET');
      expect(log.map((url) => url.toString()), [
        'https://sandbox.hesabe.com/api/transaction/enquire/84221700000000000000000000001',
      ]);
    });

    test("a transaction keeps Hesabe's whole record", () async {
      final attempts = await client([
        (200, fixture('enquiry-paid')),
      ]).transactions(token: '84221700000000000000000000001');
      final transaction = attempts.first;

      expect(transaction.trackID, '300001');
      expect(transaction.terminal, '000001');
      expect(transaction.authCode, 'B00400');
      // The sandbox fills the card fields of a KNET payment with "-NA-".
      expect(transaction.cardType, isNull);
      expect(transaction.maskedCard, isNull);
      // Fields the SDK has no name for are still in the record.
      expect(transaction.rawJSON, contains('service_type'));
      expect(transaction.rawJSON, contains('Payment Gateway'));

      // Stored and read again, it is the same transaction.
      final stored = jsonEncode(transaction);
      expect(
        HesabeTransaction.fromJson(jsonDecode(stored) as Map<String, dynamic>),
        transaction,
      );
    });

    test('settle waits for Hesabe to record the payment', () async {
      final log = <Uri>[];
      final notFound = (404, fixture('enquiry-not-found'));
      final paid = (200, fixture('enquiry-paid'));
      final result = await client(
        [notFound, notFound, paid],
        log: log,
      ).settle(token: '84221700000000000000000000001', afterReturn: true);

      expect(result, isA<PaymentPaid>());
      expect(log, hasLength(3));
    });

    test('closing an unpaid session is a cancellation', () async {
      final log = <Uri>[];
      final notFound = fixture('enquiry-not-found');
      final result = await client(
        [(404, notFound)],
        log: log,
      ).settle(token: '84221700000000000000000000003', afterReturn: false);

      expect(result, const PaymentResult.canceled());
      expect(log, hasLength(1));
    });

    test('a return with no transaction is unconfirmed, not failed', () async {
      final log = <Uri>[];
      final notFound = fixture('enquiry-not-found');
      final result = await client(
        [(404, notFound)],
        log: log,
      ).settle(token: '84221700000000000000000000003', afterReturn: true);

      expect(
        result,
        const PaymentResult.unconfirmed(HesabeError.noTransaction()),
      );
      expect(log, hasLength(5));
    });

    test('an unreachable Hesabe is unconfirmed even after Cancel', () async {
      final result = await client([
        (503, '<html>'),
      ]).settle(token: '84221700000000000000000000003', afterReturn: false);
      expect(
        result,
        const PaymentResult.unconfirmed(
          HesabeError.connection('Hesabe answered HTTP 503'),
        ),
      );
    });

    test('a lookup that throws anything is unconfirmed', () async {
      for (final thrown in [
        StateError('not a HesabeError'),
        const FormatException('Invalid media type'),
        const SocketException('Connection reset'),
      ]) {
        final result = await answering(
          thrown,
        ).settle(token: '84221700000000000000000000003', afterReturn: false);
        expect(result, isA<PaymentUnconfirmed>(), reason: '$thrown');
        expect(
          (result as PaymentUnconfirmed).error,
          isA<HesabeConnectionError>(),
        );
      }
    });

    test('a body that is not UTF-8 is no answer', () async {
      final garbled = http.Response.bytes(
        const [0x7B, 0xFF, 0xFE, 0x7D],
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
      await expectLater(
        answering(garbled).details(HesabeSession(data: hex)),
        throwsA(const HesabeError.rejected('Hesabe answered HTTP 200')),
      );
      await expectLater(
        answering(garbled).transactions(token: '8422171'),
        throwsA(const HesabeError.connection('Hesabe answered HTTP 200')),
      );
      expect(
        await answering(garbled).settle(token: '8422171', afterReturn: true),
        const PaymentResult.unconfirmed(
          HesabeError.connection('Hesabe answered HTTP 200'),
        ),
      );
    });

    test('a Content-Type that cannot be parsed does not matter', () async {
      final answer = http.Response.bytes(
        utf8.encode(fixture('enquiry-paid')),
        200,
        headers: const {'content-type': 'application/json; charset'},
      );
      expect(() => answer.body, throwsFormatException);
      expect(
        await answering(answer).settle(token: '8422171', afterReturn: true),
        isA<PaymentPaid>(),
      );
    });

    test('a failed attempt is reported as failed', () async {
      const failed =
          '{"status":true,"data":{"data":[{"status":"FAILED",'
          '"amount":"1.000","Id":7}]}}';
      final result = await client([
        (200, failed),
      ]).settle(token: '8422171', afterReturn: true);
      expect(result, isA<PaymentFailed>());
      expect((result as PaymentFailed).transaction.isPaid, isFalse);
    });

    test('a saved card is not reported as a payment', () async {
      final saved = fixture('enquiry-card-saved');
      final result = await client([
        (200, saved),
      ]).settle(token: '84221700000000000000000000005', afterReturn: true);

      expect(result, isA<PaymentCardSaved>());
      final transaction = (result as PaymentCardSaved).transaction;
      expect(transaction.amount, '0.000');
      expect(transaction.status, 'AUTHORIZED');
      expect(transaction.isPaid, isFalse);
    });

    test('a saved card is an authorisation of zero', () {
      HesabeTransaction attempt(String amount) => HesabeTransaction.fromJson(
        jsonDecode('{"status":"AUTHORIZED","amount":$amount}')
            as Map<String, dynamic>,
      );

      // As a string, and as a number with or without decimals.
      for (final zero in [
        '"0.000"',
        '"0"',
        '" 0.000 "',
        '"0."',
        '0.000',
        '0',
      ]) {
        expect(attempt(zero).isCardSaved, isTrue, reason: zero);
      }
      // An amount with no digit in it is not zero.
      for (final other in ['""', '"."', '" "', 'null', '"0.001"', '1.500']) {
        expect(attempt(other).isCardSaved, isFalse, reason: other);
      }
      expect(attempt('0.000').amount, '0.000');
      expect(attempt('1.500').amount, '1.500');
      expect(attempt('25').amount, '25');
    });

    test('an authorisation with an amount is not a saved card', () async {
      const held =
          '{"status":true,"data":{"data":[{"status":"AUTHORIZED",'
          '"amount":"1.000","Id":8}]}}';
      final result = await client([
        (200, held),
      ]).settle(token: '8422172', afterReturn: true);
      expect(result, isA<PaymentPending>());
    });
  });

  group('Saved cards', () {
    test("decode Hesabe's list", () {
      final list = jsonDecode(fixture('saved-cards')) as Map<String, dynamic>;
      final cards = [
        for (final entry in list['cards'] as List<dynamic>)
          HesabeSavedCard.fromJson(entry as Map<String, dynamic>),
      ];

      expect(cards.map((card) => card.id), [2001, 2002]);
      expect(cards[0].displayName, 'Mastercard •••• 0008');
      expect(cards[0].expiry, '01/39');
      expect(cards[1].displayName, 'Visa •••• 1019');
      expect(cards[1].nameOnCard, 'Test Customer');
    });

    test('the token cannot change the path', () async {
      await expectLater(
        client([(200, '')]).transactions(token: '../checkout'),
        throwsA(isA<HesabeConfigurationError>()),
      );
    });
  });

  group('Return URLs', () {
    test('match whatever query Hesabe adds', () {
      final urls = ReturnURLs.separate(
        success: Uri.parse('https://example.com/hesabe/return'),
        failure: Uri.parse('https://example.com/hesabe/failed/'),
      );
      expect(
        urls.matches(Uri.parse('https://example.com/hesabe/return?data=9e5a')),
        isTrue,
      );
      expect(
        urls.matches(Uri.parse('https://EXAMPLE.com/hesabe/failed?data=9e5a')),
        isTrue,
      );
      expect(
        urls.matches(Uri.parse('https://example.com/hesabe/returning')),
        isFalse,
      );
      expect(
        urls.matches(Uri.parse('https://sandbox.hesabe.com/payment?data=9e5a')),
        isFalse,
      );
    });

    test('match an app\'s own scheme and no look-alike', () {
      final app = ReturnURLs(Uri.parse('myshop://hesabe/return'));
      expect(
        app.matches(Uri.parse('myshop://hesabe/return?data=9e5a')),
        isTrue,
      );
      expect(app.matches(Uri.parse('MYSHOP://HESABE/return/')), isTrue);
      expect(
        app.matches(Uri.parse('https://hesabe/return?data=9e5a')),
        isFalse,
      );
      expect(app.matches(Uri.parse('myshop://hesabe/other')), isFalse);

      final noHost = ReturnURLs(Uri.parse('myshop:/return'));
      expect(noHost.matches(Uri.parse('myshop:/return?data=9e5a')), isTrue);

      final web = ReturnURLs(Uri.parse('https://example.com/return'));
      expect(
        web.matches(Uri.parse('https://example.com.example.net/return')),
        isFalse,
      );
      expect(
        web.matches(Uri.parse('https://example.com:8443/return')),
        isFalse,
      );
      expect(web.matches(Uri.parse('http://example.com/return')), isFalse);
    });
  });

  group('Pending payments', () {
    test('survive until resolved', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();

      PendingPayment payment(String token, {DateTime? startedAt}) =>
          PendingPayment(
            token: token,
            environment: HesabeEnvironment.sandbox,
            startedAt: startedAt,
          );
      Future<List<String>> tokens() async => [
        for (final pending in await HesabePendingPayments.all()) pending.token,
      ];

      await HesabePendingPayments.track(payment('a1'));
      await HesabePendingPayments.track(payment('a1'));
      await HesabePendingPayments.track(
        payment(
          'old',
          startedAt: DateTime.now().subtract(const Duration(days: 30)),
        ),
      );
      expect(await tokens(), ['old', 'a1']);

      await HesabePendingPayments.prune();
      expect(await tokens(), ['a1']);

      await HesabePendingPayments.resolve('a1');
      expect(await tokens(), isEmpty);
    });

    test('a payment tracked while another is resolved is kept', () async {
      SharedPreferencesAsyncPlatform.instance = FakePreferences();
      PendingPayment payment(String token) =>
          PendingPayment(token: token, environment: HesabeEnvironment.sandbox);
      Future<List<String>> tokens() async => [
        for (final pending in await HesabePendingPayments.all()) pending.token,
      ];

      await HesabePendingPayments.track(payment('a1'));
      // At launch `recoverPayments()` resolves the old payment while the
      // customer starts a new one. Neither waits for the other.
      await Future.wait([
        HesabePendingPayments.resolve('a1'),
        HesabePendingPayments.track(payment('b2')),
        HesabePendingPayments.prune(),
        HesabePendingPayments.track(payment('c3')),
      ]);
      expect(await tokens(), unorderedEquals(['b2', 'c3']));

      // A read that starts after a write sees it.
      final tracking = HesabePendingPayments.track(payment('d4'));
      expect(await tokens(), contains('d4'));
      await tracking;
    });

    test('a store that cannot be reached is an empty list', () async {
      SharedPreferencesAsyncPlatform.instance = FakePreferences()
        ..isBroken = true;

      await HesabePendingPayments.track(
        PendingPayment(token: 'a1', environment: HesabeEnvironment.sandbox),
      );
      expect(await HesabePendingPayments.all(), isEmpty);
      await HesabePendingPayments.resolve('a1');
      expect(await client([(200, '')]).recoverPayments(), isEmpty);
    });
  });
}
