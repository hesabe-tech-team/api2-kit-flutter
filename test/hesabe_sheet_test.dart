import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesabe/hesabe_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'support/fakes.dart';

/// The checkout sheet from `present` to its result, with a test standing in
/// for Hesabe, for the web view and for the device's store.
void main() {
  const hex =
      '9e5a960de9a5c9abb43fad522fab51d1567a51fae68b520666a373cf417c7591';
  const token = '84221700000000000000000000002';
  const knetPage = 'https://kpaytest.com.kw/kpg/paymentpage.htm';
  final returnURL = Uri.parse('https://example.com/hesabe/return');

  String fixture(String name) =>
      File('test/fixtures/$name.json').readAsStringSync();
  final details = (200, fixture('checkout-details'));
  final paid = (200, fixture('enquiry-paid'));
  final notFound = (404, fixture('enquiry-not-found'));

  late FakeWebViewPlatform webViews;
  late FakePreferences preferences;
  late FakeUrlLauncher launcher;

  setUp(() {
    WebViewPlatform.instance = webViews = FakeWebViewPlatform();
    UrlLauncherPlatform.instance = launcher = FakeUrlLauncher();
    SharedPreferencesAsyncPlatform.instance = preferences = FakePreferences();
  });

  /// A sheet whose requests to Hesabe are answered from [answers], in order.
  /// The last answer repeats. An answer that is not a status and a body is
  /// thrown.
  HesabeCheckoutSheet sheet(
    List<Object> answers, {
    List<Uri>? log,
    ReturnURLs? returnURLs,
    bool clearsWebData = true,
  }) {
    final requests = log ?? <Uri>[];
    return HesabeCheckoutSheet.withClient(
      configuration: HesabeConfiguration(
        environment: HesabeEnvironment.sandbox,
        returnURLs: returnURLs ?? ReturnURLs(returnURL),
        clearsWebData: clearsWebData,
      ),
      strings: HesabeStrings.english,
      client: HesabeClient.withPause(
        environment: HesabeEnvironment.sandbox,
        httpClient: MockClient((request) async {
          requests.add(request.url);
          final answer =
              answers[(requests.length - 1).clamp(0, answers.length - 1)];
          if (answer is! (int, String)) throw answer;
          return http.Response(answer.$2, answer.$1);
        }),
        pause: (_) async {},
      ),
    );
  }

  /// An app with nothing on screen, and the context to present from.
  Future<BuildContext> pumpApp(WidgetTester tester) async {
    late BuildContext home;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) {
              home = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return home;
  }

  /// Lets requests answer, the sheet rise, a settled outcome stay its 1.2
  /// seconds and the sheet leave.
  Future<void> pumpFor(WidgetTester tester, [int milliseconds = 500]) async {
    for (var elapsed = 0; elapsed < milliseconds; elapsed += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Presents [sheet] for KNET. The result lands in the returned list.
  Future<List<PaymentResult>> present(
    WidgetTester tester,
    HesabeCheckoutSheet sheet, {
    BuildContext? from,
  }) async {
    final home = from ?? await pumpApp(tester);
    final results = <PaymentResult>[];
    sheet
        .present(
          HesabeSession(data: hex),
          methods: const [PaymentMethod.knet],
          from: home,
        )
        .then(results.add)
        .ignore();
    await pumpFor(tester);
    return results;
  }

  Future<List<String>> pendingTokens() async => [
    for (final pending in await HesabePendingPayments.all()) pending.token,
  ];

  testWidgets('a payment is looked up when the page reaches the return URL', (
    tester,
  ) async {
    final requests = <Uri>[];
    final results = await present(
      tester,
      sheet([details, paid], log: requests),
    );

    expect(
      webViews.page.loaded.last.toString(),
      'https://sandbox.hesabe.com/payment?data=$hex&paymentType=1',
    );
    expect(find.text('Connecting to KNET…'), findsOneWidget);
    expect(await pendingTokens(), [token]);

    webViews.page.show(knetPage);
    await tester.pump();
    expect(find.text('Connecting to KNET…'), findsNothing);

    // The return URL is never loaded.
    expect(
      await webViews.page.request('$returnURL?data=9e5a'),
      NavigationDecision.prevent,
    );
    // The settled outcome stays on screen for a moment before the result.
    await tester.pump();
    expect(find.text('Payment complete'), findsOneWidget);
    expect(results, isEmpty);

    await pumpFor(tester, 2000);
    expect(results.single, isA<PaymentPaid>());
    expect(requests.last.path, '/api/transaction/enquire/$token');
    expect(webViews.page.loaded.last.toString(), 'about:blank');
    expect(await pendingTokens(), isEmpty);
  });

  testWidgets("a return URL with a scheme of the app's own ends the payment", (
    tester,
  ) async {
    final results = await present(
      tester,
      sheet([
        details,
        paid,
      ], returnURLs: ReturnURLs(Uri.parse('myapp://hesabe/return'))),
    );
    webViews.page.show(knetPage);

    expect(
      await webViews.page.request('myapp://hesabe/return?data=9e5a'),
      NavigationDecision.prevent,
    );
    await pumpFor(tester, 2000);

    expect(results.single, isA<PaymentPaid>());
    // It is the end of the flow, not a link for the system.
    expect(launcher.launched, isEmpty);
  });

  group('A sheet the app takes off screen', () {
    testWidgets('while the token is written down, ends as cancelled', (
      tester,
    ) async {
      final requests = <Uri>[];
      final home = await pumpApp(tester);
      final written = preferences.gate = Completer<void>();
      final results = await present(
        tester,
        sheet([details, notFound], log: requests),
        from: home,
      );

      Navigator.of(home).pop();
      await pumpFor(tester);
      written.complete();
      await pumpFor(tester);

      expect(results.single, const PaymentResult.canceled());
      // No page was opened, and Hesabe was asked once.
      expect(webViews.controllers, isEmpty);
      expect(requests, hasLength(2));
      expect(await pendingTokens(), isEmpty);
    });

    testWidgets('while a page loads, leaves the page', (tester) async {
      final home = await pumpApp(tester);
      final results = await present(
        tester,
        sheet([details, notFound]),
        from: home,
      );
      final page = webViews.page;

      Navigator.of(home).pop();
      await pumpFor(tester);
      expect(page.loaded.last.toString(), 'about:blank');
      expect(results.single, const PaymentResult.canceled());

      // What the web view still reports reaches nothing.
      page.show(knetPage);
      expect(await page.request(knetPage), NavigationDecision.prevent);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('A page that fails to load', () {
    const lost = HesabeError.connection('net::ERR_INTERNET_DISCONNECTED');

    testWidgets('before any page has shown, is a payment not started', (
      tester,
    ) async {
      final requests = <Uri>[];
      final results = await present(
        tester,
        sheet([details, notFound], log: requests),
      );
      webViews.page.fail();
      await pumpFor(tester);

      expect(results.single, const PaymentResult.notStarted(lost));
      // The session's details, then one lookup.
      expect(requests, hasLength(2));
      expect(await pendingTokens(), isEmpty);
    });

    testWidgets('after a page has shown, is looked up like a return', (
      tester,
    ) async {
      final requests = <Uri>[];
      final results = await present(
        tester,
        sheet([details, notFound], log: requests),
      );
      webViews.page.show(knetPage);
      webViews.page.fail();
      await pumpFor(tester, 2000);

      expect(
        results.single,
        const PaymentResult.unconfirmed(HesabeError.noTransaction()),
      );
      // The session's details, then the five lookups of a return.
      expect(requests, hasLength(6));
      // Kept for `recoverPayments()`: the customer may have paid on the page.
      expect(await pendingTokens(), [token]);
    });

    testWidgets('after a page has shown, finds a payment Hesabe is recording', (
      tester,
    ) async {
      final results = await present(
        tester,
        sheet([details, notFound, notFound, paid]),
      );
      webViews.page.show(knetPage);
      webViews.page.fail();
      await pumpFor(tester, 2000);

      expect(results.single, isA<PaymentPaid>());
      expect(await pendingTokens(), isEmpty);
    });
  });

  group("An error that is not one of Hesabe's", () {
    testWidgets('while the session is read, ends the checkout', (tester) async {
      final failing = sheet([StateError('not a HesabeError')]);
      final home = await pumpApp(tester);
      final results = await present(tester, failing, from: home);

      // It is offered again like a lost connection, and Cancel leaves.
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester);

      expect(
        results.single,
        const PaymentResult.notStarted(
          HesabeError.connection('the request failed (StateError)'),
        ),
      );

      // The sheet has gone, so the next checkout is not refused.
      final next = await present(tester, failing, from: home);
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester);
      expect(next.single, isA<PaymentNotStarted>());
    });

    testWidgets('while the payment is looked up, ends it as unconfirmed', (
      tester,
    ) async {
      final results = await present(
        tester,
        sheet([details, const FormatException('Invalid media type')]),
      );
      webViews.page.show(knetPage);
      await webViews.page.request('$returnURL?data=9e5a');
      await pumpFor(tester, 2000);

      expect(
        results.single,
        const PaymentResult.unconfirmed(
          HesabeError.connection('the request failed (FormatException)'),
        ),
      );
      // Kept for `recoverPayments()`.
      expect(await pendingTokens(), [token]);
    });

    testWidgets("from the device's store, does not hold the payment up", (
      tester,
    ) async {
      preferences.isBroken = true;
      final results = await present(tester, sheet([details, paid]));
      webViews.page.show(knetPage);
      await webViews.page.request('$returnURL?data=9e5a');
      await pumpFor(tester, 2000);

      expect(results.single, isA<PaymentPaid>());
    });
  });
}
