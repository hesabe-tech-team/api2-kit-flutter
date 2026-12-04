import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesabe/hesabe_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'support/fakes.dart';

/// The Apple Pay button from its page loading to its result, with a test
/// standing in for Hesabe and for the web view. The Apple Pay sheet itself is
/// WebKit's and is not part of these tests.
void main() {
  const hex =
      '9e5a960de9a5c9abb43fad522fab51d1567a51fae68b520666a373cf417c7591';
  const token = '84221700000000000000000000002';
  final returnURL = Uri.parse('https://example.com/hesabe/return');
  final configuration = HesabeConfiguration(
    environment: HesabeEnvironment.sandbox,
    returnURLs: ReturnURLs(returnURL),
    applePayPageURL: Uri.parse('https://example.com/apple-pay.html'),
  );

  String fixture(String name) =>
      File('test/fixtures/$name.json').readAsStringSync();

  late FakeWebViewPlatform webViews;
  late List<Uri> requests;

  setUp(() {
    WebViewPlatform.instance = webViews = FakeWebViewPlatform();
    SharedPreferencesAsyncPlatform.instance = FakePreferences();
    requests = [];
  });

  /// Runs [body] as an iPhone would, with Hesabe answering the session's
  /// details and then a paid payment to every lookup.
  Future<void> onAnIPhone(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await http.runWithClient(
        body,
        () => MockClient((request) async {
          requests.add(request.url);
          return request.url.path == '/api/checkout-details'
              ? http.Response(fixture('checkout-details'), 200)
              : http.Response(fixture('enquiry-paid'), 200);
        }),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> pumpFor(WidgetTester tester, [int milliseconds = 500]) async {
    for (var elapsed = 0; elapsed < milliseconds; elapsed += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// A button on screen with its page drawn, and then authorised: the page
  /// has left for Hesabe with the payment.
  Future<void> pumpAuthorised(
    WidgetTester tester, {
    required List<String> events,
    required List<PaymentResult> results,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: HesabeApplePayButton(
          session: HesabeSession(data: hex),
          configuration: configuration,
          strings: HesabeStrings.english,
          onProcessing: () => events.add('processing'),
          onResult: (result) {
            events.add('result');
            results.add(result);
          },
        ),
      ),
    );
    await pumpFor(tester);
    final page = webViews.page;
    page.finish(page.loaded.single.toString());
    await tester.pump();
    expect(events, isEmpty);

    expect(
      await page.request('https://sandbox.hesabe.com/payment?data=$hex'),
      NavigationDecision.navigate,
    );
    await tester.pump();
    expect(events, ['processing']);
    expect(find.text('Processing'), findsOneWidget);
  }

  testWidgets('reports once when Hesabe comes back', (tester) async {
    await onAnIPhone(() async {
      final events = <String>[];
      final results = <PaymentResult>[];
      await pumpAuthorised(tester, events: events, results: results);

      expect(
        await webViews.page.request('$returnURL?data=9e5a'),
        NavigationDecision.prevent,
      );
      await pumpFor(tester);
      expect(results.single, isA<PaymentPaid>());

      // The 45 seconds the button would have waited pass without a second
      // result.
      await pumpFor(tester, 50000);
      expect(events, ['processing', 'result']);
      expect(await HesabePendingPayments.all(), isEmpty);
    });
  });

  testWidgets('removed while Hesabe charges, still reports the result', (
    tester,
  ) async {
    await onAnIPhone(() async {
      final events = <String>[];
      final results = <PaymentResult>[];
      await pumpAuthorised(tester, events: events, results: results);

      // The app replaces the button: a new quantity, a new session.
      await tester.pumpWidget(const SizedBox());
      await pumpFor(tester);

      expect(events, ['processing', 'result']);
      expect(results.single, isA<PaymentPaid>());
      expect(requests.last.path, '/api/transaction/enquire/$token');
      expect(await HesabePendingPayments.all(), isEmpty);
    });
  });
}
