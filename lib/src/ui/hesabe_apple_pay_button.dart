import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../hesabe_client.dart';
import '../hesabe_configuration.dart';
import '../hesabe_environment.dart';
import '../hesabe_error.dart';
import '../hesabe_pending_payments.dart';
import '../hesabe_session.dart';
import '../hesabe_transaction.dart';
import '../payment_method.dart';
import 'apple_pay_web_button.dart';
import 'hesabe_strings.dart';
import 'sheet_chrome.dart';

/// The wording on the Apple Pay button. Apple's names.
enum HesabeApplePayButtonType {
  plain('plain'),
  buy('buy'),
  checkout('check-out'),
  book('book'),
  subscribe('subscribe'),
  donate('donate'),
  order('order');

  const HesabeApplePayButtonType(this.rawValue);

  /// The name the hosted page passes to WebKit.
  final String rawValue;
}

/// The colours of the Apple Pay button. [automatic] is black in light mode and
/// white in dark mode.
enum HesabeApplePayButtonStyle {
  automatic('automatic'),
  black('black'),
  white('white'),
  whiteOutline('white-outline');

  const HesabeApplePayButtonStyle(this.rawValue);

  /// The name the hosted page passes to WebKit.
  final String rawValue;
}

/// An Apple Pay button that sits in your own screen and pays one session. iOS
/// only: on every other platform it takes its room and draws nothing.
///
/// The button is WebKit's, drawn by the hosted page in a web view the size of
/// the button, because Apple Pay through Hesabe starts on a registered web
/// domain. Everything around it is Flutter's: a stand-in while the page loads,
/// a dimmed press, a "Processing" state while Hesabe charges, a retry.
///
/// A session is single use. Give the button a new session, and a new `key`,
/// for the next payment.
final class HesabeApplePayButton extends StatefulWidget {
  /// [session] is a session your server created.
  ///
  /// [method] is the Apple Pay payment type enabled on your account: 11 is
  /// KNET debit, 13 is KNET international, 9 is MPGS.
  ///
  /// [onResult] is called once, after Hesabe has been asked how the payment
  /// ended. Closing the Apple Pay sheet is not a result: the button stays
  /// ready.
  ///
  /// [onProcessing] is called when the customer has authorised the payment
  /// and Hesabe is taking it. [onResult] follows, also for a button that was
  /// removed from the screen in between. Until it does, keep the customer
  /// from changing the order.
  const HesabeApplePayButton({
    super.key,
    required this.session,
    required this.configuration,
    this.method = PaymentMethod.applePayKNETDebit,
    this.type = HesabeApplePayButtonType.buy,
    this.style = HesabeApplePayButtonStyle.automatic,
    this.cornerRadius = 8,
    this.height = 50,
    this.strings,
    this.onProcessing,
    required this.onResult,
  });

  final HesabeSession session;
  final HesabeConfiguration configuration;
  final PaymentMethod method;
  final HesabeApplePayButtonType type;
  final HesabeApplePayButtonStyle style;
  final double cornerRadius;
  final double height;

  /// English or Arabic by the device language when left out.
  final HesabeStrings? strings;
  final VoidCallback? onProcessing;
  final ValueChanged<PaymentResult> onResult;

  /// The hosted page with this payment's settings in the fragment. Browsers
  /// never send the fragment to a server, so the page is the same file for
  /// every payment.
  @visibleForTesting
  static Uri pageURL(
    Uri page, {
    required HesabeSession session,
    required HesabeEnvironment environment,
    required PaymentMethod method,
    required HesabeApplePayButtonType type,
    required HesabeApplePayButtonStyle style,
    required String? language,
  }) {
    if (!page.isScheme('https') || page.host.isEmpty) {
      throw const HesabeError.configuration(
        'applePayPageURL must be an https URL',
      );
    }
    final settings = jsonEncode({
      'requestData': session.data,
      'environment': environment.name,
      'paymentType': method.rawValue,
      'cancelUrl': cancelURL(page).toString(),
      'buttonType': type.rawValue,
      if (style != HesabeApplePayButtonStyle.automatic)
        'buttonStyle': style.rawValue,
      'language': ?language,
    });
    // Letters and digits stay; every other byte is written as %XX, so nothing
    // in the settings can end the fragment or read as a second one. `Uri`
    // then writes the four unreserved marks, - . _ ~, as themselves.
    final fragment = StringBuffer();
    for (final byte in utf8.encode(settings)) {
      final isAlphanumeric =
          (byte >= 0x30 && byte <= 0x39) ||
          (byte >= 0x41 && byte <= 0x5A) ||
          (byte >= 0x61 && byte <= 0x7A);
      fragment.write(
        isAlphanumeric
            ? String.fromCharCode(byte)
            : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      );
    }
    return Uri.parse('${page.removeFragment()}#$fragment');
  }

  /// Where the page goes when the customer closes the Apple Pay sheet. The app
  /// stops the navigation before it loads, so nothing has to exist there.
  @visibleForTesting
  static Uri cancelURL(Uri page) => page.resolve('hesabe-apple-pay-cancelled');

  @override
  State<HesabeApplePayButton> createState() => _HesabeApplePayButtonState();
}

enum _Phase { loading, ready, processing, failed, done }

final class _HesabeApplePayButtonState extends State<HesabeApplePayButton> {
  _Phase _phase = _Phase.loading;
  String _failure = '';
  String? _token;
  Uri? _pageURL;

  /// Counts the loads, so the answer to an earlier one is dropped.
  int _loads = 0;
  Timer? _timeout;

  HesabeStrings get _strings => widget.strings ?? HesabeStrings.automatic;

  HesabeClient get _client =>
      HesabeClient(environment: widget.configuration.environment);

  bool get _isSupported => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (_isSupported) unawaited(_load());
  }

  @override
  void dispose() {
    _timeout?.cancel();
    // Removed from the screen while Hesabe charges. The card may have been
    // charged, so Hesabe is still asked and the result is still reported.
    if (_phase == _Phase.processing) unawaited(_settle());
    super.dispose();
  }

  // Loading

  Future<void> _load() async {
    final load = ++_loads;
    // The first load starts in initState, with these values already set.
    if (_phase != _Phase.loading || _pageURL != null) {
      setState(() {
        _phase = _Phase.loading;
        _pageURL = null;
      });
    }
    final page = widget.configuration.applePayPageURL;
    if (page == null) return _fail('applePayPageURL is not set');
    try {
      final details = await _client.details(widget.session);
      if (!mounted || load != _loads) return;
      if (!details.applePayMethods.contains(widget.method)) {
        return _fail(
          'Apple Pay type ${widget.method.rawValue} is not enabled for this '
          'session',
        );
      }
      final url = HesabeApplePayButton.pageURL(
        page,
        session: widget.session,
        environment: widget.configuration.environment,
        method: widget.method,
        type: widget.type,
        style: widget.style,
        language: PlatformDispatcher.instance.locale.toLanguageTag(),
      );
      setState(() {
        _token = details.token;
        _pageURL = url;
      });
    } catch (error) {
      // Any error ends on the retry: the stand-in takes no taps, so a button
      // left on it could never be used.
      if (!mounted || load != _loads) return;
      _fail(
        error is HesabeError
            ? error.description
            : 'the session could not be read (${error.runtimeType})',
      );
    }
  }

  void _fail(String message) {
    setState(() {
      _phase = _Phase.failed;
      _failure = message;
    });
  }

  // Events

  void _handle(ApplePayButtonEvent event) {
    if (!mounted) return;
    switch (event) {
      case ApplePayReady() || ApplePayCancelled():
        setState(() => _phase = _Phase.ready);
      case ApplePayFailed(:final message):
        _fail(message);
      case ApplePayProcessing():
        setState(() => _phase = _Phase.processing);
        widget.onProcessing?.call();
        final token = _token;
        if (token == null) return;
        unawaited(
          HesabePendingPayments.track(
            PendingPayment(
              token: token,
              environment: widget.configuration.environment,
            ),
          ),
        );
        // Hesabe redirects within seconds. If it never does, ask Hesabe and
        // stop spinning: by now the card may have been charged.
        _timeout = Timer(const Duration(seconds: 45), _settle);
      case ApplePayReturned() || ApplePayLost():
        setState(() => _phase = _Phase.processing);
        unawaited(_settle());
    }
  }

  /// Reports once per session: the timeout and the return can both arrive.
  Future<void> _settle() async {
    final token = _token;
    if (_phase != _Phase.processing || token == null) return;
    _token = null;
    _timeout?.cancel();
    // Read now: the button may be off the screen when Hesabe answers.
    final onResult = widget.onResult;
    final result = await _client.settle(token: token, afterReturn: true);
    switch (result) {
      case PaymentPaid() || PaymentCardSaved() || PaymentFailed():
        await HesabePendingPayments.resolve(token);
      case PaymentPending() ||
          PaymentUnconfirmed() ||
          PaymentCanceled() ||
          PaymentNotStarted():
        break; // left for recoverPayments() at the next launch
    }
    if (mounted) setState(() => _phase = _Phase.done);
    onResult(result);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isSupported) return SizedBox(height: widget.height);

    final brightness = MediaQuery.platformBrightnessOf(context);
    return SheetTheme(
      palette: SheetPalette(brightness),
      textDirection:
          Directionality.maybeOf(context) ??
          (_strings.isRightToLeft ? TextDirection.rtl : TextDirection.ltr),
      child: SizedBox(
        height: widget.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.cornerRadius),
          child: _phase == _Phase.failed
              ? _retry(brightness)
              : _button(brightness),
        ),
      ),
    );
  }

  /// The same footprint as the button: a retry that says what went wrong.
  Widget _retry(Brightness brightness) {
    final palette = SheetPalette(brightness);
    return Tappable(
      onTap: _load,
      child: ColoredBox(
        color: _fill(brightness),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox.square(
                dimension: 16,
                child: CustomPaint(painter: _RetryPainter(palette.accent)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${_strings.tryAgain} · $_failure',
                  style: palette.body.copyWith(color: palette.accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(Brightness brightness) {
    final pageURL = _pageURL;
    final palette = SheetPalette(brightness);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Under the web view until it has drawn, so the slot never shows a
        // hole. PassKit's artwork is not available to Flutter, so the stand-in
        // is the button's colour without its mark.
        AnimatedOpacity(
          opacity: _phase == _Phase.loading || _phase == _Phase.done ? 0.5 : 0,
          duration: const Duration(milliseconds: 200),
          child: _StandIn(style: widget.style, brightness: brightness),
        ),
        if (pageURL != null && _phase != _Phase.done)
          // Stays mounted while processing: the payment is a navigation
          // inside it.
          IgnorePointer(
            ignoring: _phase != _Phase.ready,
            child: Opacity(
              opacity: _phase == _Phase.ready ? 1 : 0,
              child: ApplePayWebButton(
                key: ValueKey(pageURL),
                pageURL: pageURL,
                returnURLs: widget.configuration.returnURLs,
                cancelURL: HesabeApplePayButton.cancelURL(pageURL),
                onEvent: _handle,
              ),
            ),
          ),
        if (_phase == _Phase.processing)
          ColoredBox(
            color: _fill(brightness),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spinner(size: 20),
                const SizedBox(width: 10),
                Text(
                  _strings.processing,
                  style: palette.body.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// The system's quiet fill behind the retry and the "Processing" line.
  static Color _fill(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0x52787880)
      : const Color(0x29787880);
}

/// The button's colour, in the button's place, while the web button loads. It
/// takes no taps; the payment belongs to the page, whose domain is registered
/// with Apple.
final class _StandIn extends StatelessWidget {
  const _StandIn({required this.style, required this.brightness});

  final HesabeApplePayButtonStyle style;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    const black = Color(0xFF000000);
    const white = Color(0xFFFFFFFF);
    final isBlack = switch (style) {
      HesabeApplePayButtonStyle.automatic => brightness == Brightness.light,
      HesabeApplePayButtonStyle.black => true,
      HesabeApplePayButtonStyle.white ||
      HesabeApplePayButtonStyle.whiteOutline => false,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isBlack ? black : white,
        border: style == HesabeApplePayButtonStyle.whiteOutline
            ? Border.all(color: black)
            : null,
      ),
    );
  }
}

/// A circular arrow: try again.
final class _RetryPainter extends CustomPainter {
  const _RetryPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final circle = (Offset.zero & size).deflate(2);
    canvas.drawArc(
      circle,
      -math.pi / 2 + 0.6,
      math.pi * 2 - 1.2,
      false,
      stroke,
    );
    final tip = Offset(
      circle.center.dx + circle.width / 2 * math.cos(-math.pi / 2 - 0.6),
      circle.center.dy + circle.height / 2 * math.sin(-math.pi / 2 - 0.6),
    );
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx - 4, tip.dy - 1)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 1, tip.dy - 4.5),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_RetryPainter oldDelegate) => oldDelegate.color != color;
}
