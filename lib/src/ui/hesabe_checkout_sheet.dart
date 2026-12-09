import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../checkout_details.dart';
import '../hesabe_client.dart';
import '../hesabe_configuration.dart';
import '../hesabe_error.dart';
import '../hesabe_pending_payments.dart';
import '../hesabe_session.dart';
import '../hesabe_transaction.dart';
import '../payment_method.dart';
import 'hesabe_logos.dart';
import 'hesabe_strings.dart';
import 'method_picker.dart';
import 'payment_web_view.dart';
import 'sheet_chrome.dart';
import 'status_view.dart';

/// The ready-made checkout: a sheet that takes one session, lets the customer
/// pay, asks Hesabe how it ended, and returns that.
///
/// ```dart
/// final sheet = HesabeCheckoutSheet(configuration: configuration);
/// final result = await sheet.present(
///   session,
///   methods: [PaymentMethod.knet, PaymentMethod.card],
///   from: context,
/// );
/// ```
///
/// Cards are entered in Hesabe's embedded card form inside the sheet. A
/// session with amount `0.000` and a customer shows the same form to save a
/// card without a charge.
///
/// The sheet is on screen as soon as [present] is called, with a loader for
/// every step that waits on Hesabe: reading the session, opening the payment
/// page, and confirming the payment.
final class HesabeCheckoutSheet {
  /// [strings] are English or Arabic by the device language when left out.
  ///
  /// The sheet is drawn with the platform's plain colours, light or dark by
  /// the device setting. [brightness] fixes one of the two for an app that
  /// does not follow the device, and [accentColor] is the colour of Cancel and
  /// of the retry button.
  HesabeCheckoutSheet({
    required this.configuration,
    HesabeStrings? strings,
    this.brightness,
    this.accentColor,
  }) : strings = strings ?? HesabeStrings.automatic,
       _client = HesabeClient(environment: configuration.environment);

  /// A sheet that asks Hesabe through [client], so a test can answer for
  /// Hesabe.
  @visibleForTesting
  HesabeCheckoutSheet.withClient({
    required this.configuration,
    required HesabeClient client,
    HesabeStrings? strings,
    this.brightness,
    this.accentColor,
  }) : strings = strings ?? HesabeStrings.automatic,
       _client = client;

  final HesabeConfiguration configuration;
  final HesabeStrings strings;
  final Brightness? brightness;
  final Color? accentColor;
  final HesabeClient _client;

  /// One checkout at a time: a second tap on a pay button must not open a
  /// second sheet over the first.
  static bool _isOnScreen = false;

  /// Presents the payment and returns once Hesabe has been asked how it ended.
  ///
  /// [session] is a session your server created. It is single use: after any
  /// result except [PaymentResult.notStarted], pay again with a new one.
  ///
  /// [methods] are the payment methods to offer. One opens that method
  /// directly. Several show a list of those enabled for the session, each with
  /// Hesabe's logo. None opens Hesabe's own page with every enabled method.
  /// Ignored by a session that only saves a card. On Android the Apple Pay
  /// types are left out.
  ///
  /// [from] is a context under the app's `Navigator`.
  Future<PaymentResult> present(
    HesabeSession session, {
    List<PaymentMethod> methods = const [],
    required BuildContext from,
  }) async {
    final navigator = Navigator.maybeOf(from, rootNavigator: true);
    if (navigator == null) {
      return const PaymentResult.notStarted(
        HesabeError.configuration('the context has no Navigator above it'),
      );
    }
    if (_isOnScreen) {
      return const PaymentResult.notStarted(
        HesabeError.configuration('a checkout is already on screen'),
      );
    }
    _isOnScreen = true;

    final done = Completer<PaymentResult>();
    final route = _SheetRoute(
      builder: (context) => _Checkout(
        sheet: this,
        session: session,
        methods: methods,
        onResult: done.complete,
      ),
    );
    try {
      unawaited(navigator.push(route));
      final result = await done.future;
      if (route.isActive) {
        if (route.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
        // The result is handed over once the sheet has gone, so the app can
        // show its own screen for it straight away.
        await route.completed;
      }
      return result;
    } finally {
      _isOnScreen = false;
    }
  }
}

/// The sheet: a page over the whole app that rises from the bottom edge. It
/// cannot be swiped away. The customer leaves through Cancel, so the end of
/// the payment is always seen.
final class _SheetRoute extends PageRouteBuilder<void> {
  _SheetRoute({required WidgetBuilder builder})
    : super(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 350),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: (context, animation, _, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                  reverseCurve: Curves.easeInCubic,
                ),
              ),
          child: child,
        ),
      );
}

/// What the sheet is showing.
sealed class _Stage {
  const _Stage();
}

/// The first screen: a loader while the session is read from Hesabe, or what
/// went wrong with a button to try again.
final class _Reading extends _Stage {
  const _Reading(this.status);

  final Status status;
}

final class _Choosing extends _Stage {
  const _Choosing(this.details, this.offered);

  final CheckoutDetails details;
  final List<PaymentMethod> offered;
}

final class _Paying extends _Stage {
  const _Paying({
    required this.webView,
    required this.pageURL,
    required this.title,
    required this.loadingMessage,
    this.cover,
  });

  final WebViewController webView;
  final Uri pageURL;
  final String? title;
  final String loadingMessage;
  final Status? cover;

  _Paying covered(Status cover) => _Paying(
    webView: webView,
    pageURL: pageURL,
    title: title,
    loadingMessage: loadingMessage,
    cover: cover,
  );
}

final class _Checkout extends StatefulWidget {
  const _Checkout({
    required this.sheet,
    required this.session,
    required this.methods,
    required this.onResult,
  });

  final HesabeCheckoutSheet sheet;
  final HesabeSession session;
  final List<PaymentMethod> methods;
  final ValueChanged<PaymentResult> onResult;

  @override
  State<_Checkout> createState() => _CheckoutState();
}

final class _CheckoutState extends State<_Checkout> {
  late _Stage _stage = _Reading(Status.loading(_strings.preparing));

  /// What Cancel, and Back on Android, do at this moment. `null` while Hesabe
  /// is asked how the payment ended: that wait cannot be cancelled.
  VoidCallback? _onCancel;

  /// Takes the row tapped in the method list.
  ValueChanged<PaymentMethod>? _onMethod;

  /// Takes how the flow in the payment page ended.
  ValueChanged<PageOutcome>? _onPageOutcome;

  final _page = GlobalKey<PaymentWebViewState>();
  bool _hasPrefetched = false;
  bool _isGone = false;

  /// True from the moment the payment page is asked for. From then on money
  /// can move, so nothing ends the checkout as "not started".
  bool _hasOpenedPage = false;

  /// The payment page's web view, once there is one. It outlives its widget,
  /// so what the pages stored can be cleared after the sheet has gone.
  WebViewController? _webView;
  Future<void>? _cleared;

  HesabeConfiguration get _configuration => widget.sheet.configuration;
  HesabeStrings get _strings => widget.sheet.strings;
  HesabeClient get _client => widget.sheet._client;

  @override
  void initState() {
    super.initState();
    // The request runs while the sheet rises, so the loader costs the customer
    // no time.
    unawaited(_run().then(widget.onResult));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Fetched while the session is read, so the method list opens with its
    // logos.
    if (!_hasPrefetched && widget.methods.length > 1) {
      _hasPrefetched = true;
      HesabeLogos.prefetch(widget.methods, context);
    }
  }

  @override
  void dispose() {
    // The app took the sheet off screen itself. The flow still ends the way
    // Cancel ends it, with Hesabe asked what happened.
    _isGone = true;
    _onCancel?.call();
    super.dispose();
  }

  void _show(_Stage stage) {
    if (mounted && !_isGone) setState(() => _stage = stage);
  }

  // The flow

  /// Runs the checkout and always ends with a result. An error the flow did
  /// not expect must not leave the sheet on screen with Cancel switched off
  /// and every later checkout refused.
  Future<PaymentResult> _run() async {
    try {
      return await _flow();
    } catch (failure) {
      final error = failure is HesabeError
          ? failure
          : HesabeError.connection(
              'the checkout stopped (${failure.runtimeType})',
            );
      return _hasOpenedPage
          ? PaymentResult.unconfirmed(error)
          : PaymentResult.notStarted(error);
    } finally {
      // The result is handed over when the clearing is done, so the app's
      // next step finds the store cleared.
      await _clearWebData();
    }
  }

  /// Clears what the payment's pages stored in the web views' store. It runs
  /// once, however often it is asked for, and holds the result for five
  /// seconds at most. A clear that is still running then finishes on its own,
  /// and the next payment's page waits for its own clearing before it opens.
  Future<void> _clearWebData() => _cleared ??= () async {
    final webView = _webView;
    if (webView == null || !_configuration.clearsWebData) return;
    await PaymentWebView.clearWebData(
      webView,
    ).timeout(const Duration(seconds: 5), onTimeout: () {});
  }();

  Future<PaymentResult> _flow() async {
    final (details, ended) = await _read();
    if (details == null) return ended ?? const PaymentResult.canceled();

    // A session that only saves a card has one way through: the card form.
    // Apple Pay runs on Apple's devices only.
    final requested = defaultTargetPlatform == TargetPlatform.iOS
        ? widget.methods
        : [
            for (final method in widget.methods)
              if (!method.isApplePay) method,
          ];
    final offered = details.isCardVerification
        ? const <PaymentMethod>[]
        : details.offered(from: requested);
    if (!details.isCardVerification &&
        widget.methods.isNotEmpty &&
        offered.isEmpty) {
      return const PaymentResult.notStarted(
        HesabeError.configuration(
          'none of the requested payment methods is enabled for this session',
        ),
      );
    }

    var method = offered.length == 1 ? offered[0] : null;
    if (offered.length > 1) {
      final choice = Completer<PaymentMethod?>();
      void choose(PaymentMethod? chosen) {
        if (!choice.isCompleted) choice.complete(chosen);
      }

      _onMethod = choose;
      _onCancel = () => choose(null);
      _show(_Choosing(details, offered));
      method = await choice.future;
      _onCancel = null;
      if (method == null) return const PaymentResult.canceled();
    }

    // Written down before the page opens: from here on money can move without
    // the app seeing the end of it.
    await HesabePendingPayments.track(
      PendingPayment(
        token: details.token,
        environment: _configuration.environment,
      ),
    );

    // Cards go to Hesabe's embedded form. Every other method, and a card the
    // form does not take on this account, goes to Hesabe's payment page.
    final usesCardForm =
        details.isCardVerification ||
        (method != null && details.usesCardForm(method));
    // The app can take the sheet off screen while the token is written down.
    // No page opens then, and the checkout ends the way Cancel ends it.
    final outcome = _isGone
        ? const PageCanceled()
        : await _pay(
            _Paying(
              webView: PaymentWebView.makeController(),
              pageURL: usesCardForm
                  ? _client.cardFormURL(
                      widget.session,
                      language: _strings.languageCode,
                    )
                  : _client.paymentURL(widget.session, method: method),
              title: details.isCardVerification
                  ? _strings.addCard
                  : _configuration.merchantDisplayName ?? method?.displayName,
              loadingMessage: _strings.opening(
                method,
                inCardForm: usesCardForm,
              ),
            ),
          );

    _cover(Status.loading(_strings.confirming));
    // A page that failed after the customer had been on one is looked up like
    // a return. The payment may have been made there, so a transaction is
    // waited for, and none found is "unconfirmed" with the token kept.
    final expectsTransaction = switch (outcome) {
      PageReturned() => true,
      PageCanceled() => false,
      PageFailed(:final afterFirstPage) => afterFirstPage,
    };
    var result = await _client.settle(
      token: details.token,
      afterReturn: expectsTransaction,
    );
    // No page was shown and Hesabe has no transaction: nothing was paid.
    if (outcome is PageFailed &&
        !outcome.afterFirstPage &&
        result is PaymentCanceled) {
      result = PaymentResult.notStarted(outcome.error);
    }

    switch (result) {
      case PaymentPaid() ||
          PaymentCardSaved() ||
          PaymentFailed() ||
          PaymentCanceled() ||
          PaymentNotStarted():
        await HesabePendingPayments.resolve(details.token);
      case PaymentPending() || PaymentUnconfirmed():
        break; // left for recoverPayments() at the next launch
    }

    // Cleared while the outcome is on screen, so it costs the customer no
    // time.
    unawaited(_clearWebData());
    final summary = _strings.summary(result);
    if (summary != null && mounted && !_isGone) {
      // The settled outcome stays for a moment before the sheet closes.
      _cover(
        Status.result(succeeded: summary.succeeded, message: summary.message),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    }
    return result;
  }

  /// Covers the payment page: with the loader while Hesabe is asked, then
  /// with the outcome.
  void _cover(Status status) {
    final stage = _stage;
    if (stage is _Paying) _show(stage.covered(status));
  }

  /// Reads the session from Hesabe behind the loader. Returns the details, or
  /// the result the checkout ended with.
  Future<(CheckoutDetails?, PaymentResult?)> _read() async {
    while (true) {
      final cancel = Completer<CheckoutDetails?>();
      _onCancel = () {
        if (!cancel.isCompleted) cancel.complete(null);
      };
      try {
        final details = await Future.any([
          _client.details(widget.session),
          cancel.future,
        ]);
        _onCancel = null;
        if (details == null) return (null, const PaymentResult.canceled());
        return (details, null);
      } catch (failure) {
        final error = failure is HesabeError
            ? failure
            : HesabeError.connection(
                'the session could not be read (${failure.runtimeType})',
              );
        // Reading a session changes nothing at Hesabe, so a lost connection is
        // tried again in place. A session Hesabe refused stays refused.
        if (error is! HesabeConnectionError || !await _offerRetry(error)) {
          _onCancel = null;
          return (null, PaymentResult.notStarted(error));
        }
      }
    }
  }

  /// Replaces the loader with what went wrong and a button to try again.
  /// Returns `true` when the customer asks to try again, and the loader is
  /// back on screen. `false` when the customer cancels.
  Future<bool> _offerRetry(HesabeError error) async {
    final choice = Completer<bool>();
    void choose(bool tryAgain) {
      if (!choice.isCompleted) choice.complete(tryAgain);
    }

    _onCancel = () => choose(false);
    _show(
      _Reading(
        Status.failure(
          error.description,
          retryTitle: _strings.tryAgain,
          onRetry: () => choose(true),
        ),
      ),
    );
    final tryAgain = await choice.future;
    if (tryAgain) _show(_Reading(Status.loading(_strings.preparing)));
    return tryAgain;
  }

  /// Opens the payment page and waits for the flow in it to end.
  Future<PageOutcome> _pay(_Paying paying) {
    _webView = paying.webView;
    _hasOpenedPage = true;
    final outcome = Completer<PageOutcome>();
    void report(PageOutcome value) {
      if (!outcome.isCompleted) outcome.complete(value);
    }

    _onPageOutcome = report;
    _onCancel = () {
      final page = _page.currentState;
      page == null ? report(const PageCanceled()) : page.cancel();
    };
    _show(paying);
    return outcome.future.whenComplete(() => _onCancel = null);
  }

  @override
  Widget build(BuildContext context) {
    final palette = SheetPalette(
      widget.sheet.brightness ?? MediaQuery.platformBrightnessOf(context),
      accent: widget.sheet.accentColor,
    );
    final stage = _stage;

    return SheetTheme(
      palette: palette,
      textDirection: _strings.isRightToLeft
          ? TextDirection.rtl
          : TextDirection.ltr,
      // Android's Back does what Cancel does: one question to Hesabe before
      // the sheet says anything.
      child: PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onCancel?.call();
        },
        child: ColoredBox(
          color: palette.background,
          child: switch (stage) {
            _Reading(:final status) => Column(
              children: [
                SheetBar(
                  title: _configuration.merchantDisplayName,
                  cancelTitle: _strings.cancel,
                  onCancel: () => _onCancel?.call(),
                ),
                Expanded(child: StatusView(status: status)),
              ],
            ),
            _Choosing(:final details, :final offered) => Column(
              children: [
                SheetBar(
                  title:
                      _configuration.merchantDisplayName ??
                      _strings.chooseMethod,
                  cancelTitle: _strings.cancel,
                  onCancel: () => _onCancel?.call(),
                ),
                Expanded(
                  child: MethodPicker(
                    methods: offered,
                    amount: details.formattedAmount,
                    onChoice: (method) => _onMethod?.call(method),
                  ),
                ),
              ],
            ),
            _Paying() => PaymentWebView(
              key: _page,
              controller: stage.webView,
              pageURL: stage.pageURL,
              returnURLs: _configuration.returnURLs,
              title: stage.title,
              cancelTitle: _strings.cancel,
              loadingMessage: stage.loadingMessage,
              clearsWebData: _configuration.clearsWebData,
              onOutcome: (outcome) => _onPageOutcome?.call(outcome),
              cover: stage.cover,
            ),
          },
        ),
      ),
    );
  }
}
