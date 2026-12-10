import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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

  group('What the pages stored', () {
    const everything = ['clear cookies', 'clear cache', 'clear localStorage'];
    const payment =
        'load https://sandbox.hesabe.com/payment?data=$hex&paymentType=1';

    testWidgets('is cleared before the page opens and before the result', (
      tester,
    ) async {
      final results = await present(tester, sheet([details, paid]));
      // What an app that was closed mid-payment left is gone before the page
      // is asked for.
      expect(webViews.log.sublist(0, 3), unorderedEquals(everything));
      expect(webViews.log.sublist(3), [payment]);

      webViews.page.show(knetPage);
      final cleared = webViews.clearing = Completer<void>();
      await webViews.page.request('$returnURL?data=9e5a');
      await pumpFor(tester, 2000);
      // Hesabe has answered and the outcome has had its moment on screen.
      // The result still waits for the clearing.
      expect(results, isEmpty);

      cleared.complete();
      await pumpFor(tester);
      expect(results.single, isA<PaymentPaid>());
      expect(webViews.log.sublist(4, 5), ['load about:blank']);
      expect(webViews.log.sublist(5), unorderedEquals(everything));
    });

    testWidgets('is cleared before the page opens, however long that takes', (
      tester,
    ) async {
      final cleared = webViews.clearing = Completer<void>();
      final results = await present(tester, sheet([details, notFound]));

      // A clear that landed while the page loaded would take the page's own
      // cookies, so the page waits behind the loader.
      await pumpFor(tester, 8000);
      expect(webViews.log, isEmpty);
      expect(find.text('Connecting to KNET…'), findsOneWidget);

      cleared.complete();
      webViews.clearing = null;
      await pumpFor(tester);
      expect(webViews.log.sublist(0, 3), unorderedEquals(everything));
      expect(webViews.log.sublist(3), [payment]);

      await tester.tap(find.text('Cancel'));
      await pumpFor(tester);
      expect(results.single, const PaymentResult.canceled());
    });

    testWidgets('can be left with Cancel while the clearing runs', (
      tester,
    ) async {
      webViews.clearing = Completer<void>();
      final results = await present(tester, sheet([details, notFound]));

      await tester.tap(find.text('Cancel'));
      // One lookup, then the five seconds the result waits for the clearing.
      await pumpFor(tester, 6000);

      expect(results.single, const PaymentResult.canceled());
      // The page was never asked for.
      expect(webViews.page.loaded.map((url) => url.toString()), [
        'about:blank',
      ]);
    });

    testWidgets('does not hold the result for longer than five seconds', (
      tester,
    ) async {
      final results = await present(tester, sheet([details, paid]));
      webViews.page.show(knetPage);
      webViews.clearing = Completer<void>();
      await webViews.page.request('$returnURL?data=9e5a');

      await pumpFor(tester, 4500);
      expect(results, isEmpty);
      await pumpFor(tester, 1500);
      expect(results.single, isA<PaymentPaid>());
    });

    testWidgets('is cleared for a sheet the app took off screen', (
      tester,
    ) async {
      final home = await pumpApp(tester);
      final results = await present(
        tester,
        sheet([details, notFound]),
        from: home,
      );
      webViews.page.show(knetPage);
      webViews.log.clear();

      Navigator.of(home).pop();
      await pumpFor(tester);

      expect(results.single, const PaymentResult.canceled());
      expect(webViews.log.first, 'load about:blank');
      expect(webViews.log.sublist(1), unorderedEquals(everything));
    });

    testWidgets('stays when clearsWebData is off', (tester) async {
      final results = await present(
        tester,
        sheet([details, paid], clearsWebData: false),
      );
      webViews.page.show(knetPage);
      await webViews.page.request('$returnURL?data=9e5a');
      await pumpFor(tester, 2000);

      expect(results.single, isA<PaymentPaid>());
      expect(webViews.log, [payment, 'load about:blank']);
    });
  });

  group('A link the web view cannot load', () {
    const withFallback =
        'intent://pay/123#Intent;scheme=bank;package=com.example.bank;'
        'S.browser_fallback_url=https%3A%2F%2Fexample.com%2Fget-the-app;end';

    /// A checkout with KNET's page on screen.
    Future<FakeWebViewController> paying(WidgetTester tester) async {
      await present(tester, sheet([details, notFound]));
      webViews.page.show(knetPage);
      return webViews.page;
    }

    /// Leaves by Cancel, so no checkout is on screen for the next test.
    Future<void> leave(WidgetTester tester) async {
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester);
      expect(tester.takeException(), isNull);
    }

    testWidgets('is handed to the system', (tester) async {
      final page = await paying(tester);

      expect(await page.request('bank://pay/123'), NavigationDecision.prevent);
      expect(await page.request(withFallback), NavigationDecision.prevent);
      await tester.pump();

      expect(launcher.launched, ['bank://pay/123', 'bank://pay/123']);
      // An app took both, so the fallback page was not opened.
      expect(page.loaded, hasLength(1));
      await leave(tester);
    });

    testWidgets('opens its fallback page in place when no app takes it', (
      tester,
    ) async {
      final page = await paying(tester);
      launcher.opens = false;

      expect(await page.request(withFallback), NavigationDecision.prevent);
      await tester.pump();

      expect(page.loaded.last.toString(), 'https://example.com/get-the-app');
      await leave(tester);
    });

    testWidgets('that the system fails on does not throw into the app', (
      tester,
    ) async {
      final page = await paying(tester);

      for (final error in [
        PlatformException(code: 'ACTIVITY_NOT_FOUND'),
        MissingPluginException(),
        ArgumentError('not a link'),
      ]) {
        launcher.error = error;
        expect(await page.request('bank://pay'), NavigationDecision.prevent);
        expect(await page.request(withFallback), NavigationDecision.prevent);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$error');
      }
      // The intent's fallback page still opened.
      expect(page.loaded.last.toString(), 'https://example.com/get-the-app');
      await leave(tester);
    });

    testWidgets('into the device is refused', (tester) async {
      final page = await paying(tester);

      for (final link in [
        'file:///data/data/com.example/shared_prefs/keys.xml',
        'content://com.example.provider/accounts',
        'intent:///sdcard/x#Intent;scheme=file;end',
        'intent://com.example.provider/x#Intent;scheme=content;end',
      ]) {
        expect(
          await page.request(link),
          NavigationDecision.prevent,
          reason: link,
        );
        // A frame is not taken there either.
        expect(
          await page.request(link, isMainFrame: false),
          link.startsWith('intent:')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          reason: link,
        );
      }
      await tester.pump();

      expect(launcher.launched, isEmpty);
      expect(page.loaded, hasLength(1));
      await leave(tester);
    });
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

    testWidgets(
      'with an HTTP error, counts for the page and not for its parts',
      (tester) async {
        final results = await present(tester, sheet([details, notFound]));
        // The address as a page wrote it. A `Uri` spells it another way.
        const page = 'https://KPAYTEST.com.kw/kpg/pay page.htm?name=José#top';
        expect(Uri.parse(page).toString(), isNot(page));
        expect(await webViews.page.request(page), NavigationDecision.navigate);

        webViews.page.httpError('https://kpaytest.com.kw/kpg/logo.png', 404);
        await pumpFor(tester);
        expect(results, isEmpty);

        webViews.page.httpError(page, 500);
        await pumpFor(tester);
        expect(
          results.single,
          const PaymentResult.notStarted(
            HesabeError.rejected('the payment page answered HTTP 500'),
          ),
        );
      },
    );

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
