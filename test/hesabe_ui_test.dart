import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesabe/hesabe_ui.dart';
import 'package:hesabe/src/ui/payment_web_view.dart';

/// The parts of the UI library that are plain values: the strings, and the
/// address the Apple Pay button opens.
void main() {
  const hex =
      '9e5a960de9a5c9abb43fad522fab51d1567a51fae68b520666a373cf417c7591';

  group('Strings', () {
    test('the loader names what is opening', () {
      const strings = HesabeStrings.english;
      expect(
        strings.opening(PaymentMethod.knet, inCardForm: false),
        'Connecting to KNET…',
      );
      expect(
        strings.opening(PaymentMethod.card, inCardForm: true),
        'Opening secure card form…',
      );
      expect(
        strings.opening(null, inCardForm: false),
        'Opening the payment page…',
      );
    });

    test('Arabic is laid out right to left', () {
      expect(HesabeStrings.arabic.isRightToLeft, isTrue);
      expect(HesabeStrings.english.isRightToLeft, isFalse);
      expect(HesabeStrings.arabic.copyWith(cancel: 'رجوع').languageCode, 'ar');
    });

    test('a cancelled payment closes the sheet without a word', () {
      const strings = HesabeStrings.english;
      expect(strings.summary(const PaymentResult.canceled()), isNull);
      expect(
        strings.summary(
          const PaymentResult.unconfirmed(HesabeError.noTransaction()),
        ),
        (succeeded: false, message: "We couldn't confirm this payment yet"),
      );
    });
  });

  group('A link handed to the system', () {
    const fallback = 'https%3A%2F%2Fexample.com%2Fget-the-app';

    test('is read without throwing, whatever the page wrote', () {
      // The link, what the system is asked to open, the page opened in place
      // when no app takes it.
      const table = <(String, String?, String?)>[
        // Plain links go as they are.
        ('bank://pay/123', 'bank://pay/123', null),
        ('tel:+96522000000', 'tel:+96522000000', null),
        ('mailto:support@example.com', 'mailto:support@example.com', null),
        // An intent link is rebuilt with the scheme it names.
        (
          'intent://pay/123#Intent;scheme=bank;package=com.example.bank;end',
          'bank://pay/123',
          null,
        ),
        (
          'intent://pay/123?ref=9#Intent;scheme=bank;'
              'S.browser_fallback_url=$fallback;end',
          'bank://pay/123?ref=9',
          'https://example.com/get-the-app',
        ),
        ('INTENT://pay#Intent;scheme=bank;end', 'bank://pay', null),
        // An intent that names no scheme has nothing to open but its page.
        (
          'intent://pay#Intent;package=com.example.bank;'
              'S.browser_fallback_url=$fallback;end',
          null,
          'https://example.com/get-the-app',
        ),
        ('intent://pay/123', null, null),
        ('intent:#Intent;action=android.intent.action.VIEW;end', null, null),
        // The page opened in place is an https page or nothing.
        (
          'intent://pay#Intent;scheme=bank;'
              'S.browser_fallback_url=http%3A%2F%2Fexample.com;end',
          'bank://pay',
          null,
        ),
        (
          'intent://pay#Intent;scheme=bank;'
              'S.browser_fallback_url=javascript%3Aalert(1);end',
          'bank://pay',
          null,
        ),
        (
          'intent://pay#Intent;scheme=bank;'
              'S.browser_fallback_url=file%3A%2F%2F%2Fsdcard%2Fx;end',
          'bank://pay',
          null,
        ),
        // A stray % cannot be decoded.
        (
          'intent://pay#Intent;scheme=bank;'
              'S.browser_fallback_url=https://example.com/100%;end',
          'bank://pay',
          null,
        ),
        (
          'intent://pay#Intent;scheme=bank;S.browser_fallback_url=%FF%FE;end',
          'bank://pay',
          null,
        ),
        // Dart's `Uri` escapes a % that starts no escape.
        ('intent://pay/%zz#Intent;scheme=bank;end', 'bank://pay/%25zz', null),
        ('intent://pay#Intent;scheme=ba nk;end', null, null),
        ('intent://pay#Intent;scheme=;end', null, null),
        ('bank://pay/%', 'bank://pay/%25', null),
        // Never a file, an app's data, script or another intent.
        ('file:///data/data/com.example/shared_prefs/keys.xml', null, null),
        ('content://com.example.provider/accounts', null, null),
        ('FILE:///sdcard/x', null, null),
        ('javascript:alert(1)', null, null),
        ('data:text/html,x', null, null),
        ('intent:///sdcard/x#Intent;scheme=file;end', null, null),
        (
          'intent://com.example.provider/x#Intent;scheme=content;end',
          null,
          null,
        ),
        ('intent://x#Intent;scheme=CONTENT;end', null, null),
        ('intent://x#Intent;scheme=javascript;end', null, null),
        ('intent://x#Intent;scheme=intent;end', null, null),
        ('intent://x#Intent;scheme=android-app;end', null, null),
        ('', null, null),
      ];

      for (final (url, target, page) in table) {
        final link = OutsideLink.parse(url);
        expect(link.target?.toString(), target, reason: url);
        expect(link.fallback?.toString(), page, reason: url);
      }
    });
  });

  group('Apple Pay button page', () {
    final page = Uri.parse('https://example.com/pay/apple-pay.html');

    test('the settings travel in the fragment', () {
      final url = HesabeApplePayButton.pageURL(
        page,
        session: HesabeSession(data: hex),
        environment: HesabeEnvironment.production,
        method: PaymentMethod.applePayKNETDebit,
        type: HesabeApplePayButtonType.checkout,
        style: HesabeApplePayButtonStyle.whiteOutline,
        language: 'ar-KW',
      );

      expect(url.removeFragment(), page);
      // Letters, digits, unreserved marks and %XX only: nothing in it can end
      // the fragment.
      expect(
        url.fragment,
        matches(RegExp(r'^(?:[0-9A-Za-z._~-]|%[0-9A-F]{2})+$')),
      );
      expect(jsonDecode(Uri.decodeComponent(url.fragment)), {
        'requestData': hex,
        'environment': 'production',
        'paymentType': 11,
        'cancelUrl': 'https://example.com/pay/hesabe-apple-pay-cancelled',
        'buttonType': 'check-out',
        'buttonStyle': 'white-outline',
        'language': 'ar-KW',
      });
    });

    test('the automatic style is left to the page', () {
      final url = HesabeApplePayButton.pageURL(
        page,
        session: HesabeSession(data: hex),
        environment: HesabeEnvironment.sandbox,
        method: PaymentMethod.applePayKNETDebit,
        type: HesabeApplePayButtonType.buy,
        style: HesabeApplePayButtonStyle.automatic,
        language: null,
      );
      final settings =
          jsonDecode(Uri.decodeComponent(url.fragment)) as Map<String, dynamic>;
      expect(settings.containsKey('buttonStyle'), isFalse);
      expect(settings.containsKey('language'), isFalse);
    });

    test('the page must be served over https', () {
      expect(
        () => HesabeApplePayButton.pageURL(
          Uri.parse('http://example.com/apple-pay.html'),
          session: HesabeSession(data: hex),
          environment: HesabeEnvironment.sandbox,
          method: PaymentMethod.applePayKNETDebit,
          type: HesabeApplePayButtonType.buy,
          style: HesabeApplePayButtonStyle.automatic,
          language: null,
        ),
        throwsA(isA<HesabeConfigurationError>()),
      );
    });

    test('the cancel address sits beside the page', () {
      expect(
        HesabeApplePayButton.cancelURL(
          Uri.parse('https://example.com/apple-pay.html?v=2#settings'),
        ).toString(),
        'https://example.com/hesabe-apple-pay-cancelled',
      );
    });
  });
}
