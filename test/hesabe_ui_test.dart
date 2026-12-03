import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesabe/hesabe_ui.dart';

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
