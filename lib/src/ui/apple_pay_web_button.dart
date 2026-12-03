import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../return_urls.dart';

/// What the button page tells the app. All of it is read off navigations:
/// WebKit switches Apple Pay off in a web view as soon as the app injects
/// script, so there is no bridge.
sealed class ApplePayButtonEvent {
  const ApplePayButtonEvent();
}

/// The page is drawn; the button can be tapped.
final class ApplePayReady extends ApplePayButtonEvent {
  const ApplePayReady();
}

/// The payment sheet was dismissed without paying.
final class ApplePayCancelled extends ApplePayButtonEvent {
  const ApplePayCancelled();
}

/// The sheet authorised; the page left for Hesabe to take the payment.
final class ApplePayProcessing extends ApplePayButtonEvent {
  const ApplePayProcessing();
}

/// Hesabe came back to a return URL. Look the payment up, don't trust the URL.
final class ApplePayReturned extends ApplePayButtonEvent {
  const ApplePayReturned();
}

/// The page failed after the sheet: Hesabe may or may not have charged.
final class ApplePayLost extends ApplePayButtonEvent {
  const ApplePayLost(this.message);

  final String message;
}

/// The page never drew. Nothing was charged.
final class ApplePayFailed extends ApplePayButtonEvent {
  const ApplePayFailed(this.message);

  final String message;
}

/// A web view that is nothing but the system Apple Pay button, drawn by WebKit
/// on a clear background. Give it a size and clip it. iOS only.
final class ApplePayWebButton extends StatefulWidget {
  const ApplePayWebButton({
    super.key,
    required this.pageURL,
    required this.returnURLs,
    required this.cancelURL,
    required this.onEvent,
  });

  /// The hosted page with this payment's settings in its fragment.
  final Uri pageURL;
  final ReturnURLs returnURLs;
  final Uri cancelURL;
  final ValueChanged<ApplePayButtonEvent> onEvent;

  @override
  State<ApplePayWebButton> createState() => _ApplePayWebButtonState();
}

final class _ApplePayWebButtonState extends State<ApplePayWebButton> {
  static const _blank = 'about:blank';

  late final WebViewController _controller;
  bool _isButtonDrawn = false;
  bool _hasLeft = false;
  bool _isDone = false;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    // No JavaScript channel, no console forwarding, no zoom setting and no
    // runJavaScript: each adds a user script or evaluates one, and WebKit
    // then switches Apple Pay off in this web view.
    _controller = WebViewController.fromPlatformCreationParams(
      WebViewPlatform.instance is WebKitWebViewPlatform
          ? WebKitWebViewControllerCreationParams()
          : const PlatformWebViewControllerCreationParams(),
    );
    _controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _decide,
        onPageStarted: _redirected,
        onUrlChange: (change) => _redirected(change.url),
        onPageFinished: _pageFinished,
        onHttpError: _httpError,
        onWebResourceError: _resourceError,
      ),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    // Nothing of the page keeps loading once the button is gone.
    _isDone = true;
    unawaited(_controller.loadRequest(Uri.parse(_blank)));
    super.dispose();
  }

  Future<void> _load() async {
    final webKit = _controller.platform;
    await _controller.setBackgroundColor(const Color(0x00000000));
    await _controller.setOverScrollMode(WebViewOverScrollMode.never);
    if (webKit is WebKitWebViewController) {
      await webKit.setAllowsLinkPreview(false);
      await webKit.setAllowsBackForwardNavigationGestures(false);
    }
    await _controller.loadRequest(widget.pageURL);
  }

  void _finish(ApplePayButtonEvent event) {
    if (_isDone) return;
    _isDone = true;
    widget.onEvent(event);
  }

  bool _isButtonPage(Uri url) =>
      url.removeFragment() == widget.pageURL.removeFragment();

  // Navigation

  NavigationDecision _decide(NavigationRequest request) {
    if (request.url == _blank) return NavigationDecision.navigate;
    final url = Uri.tryParse(request.url);
    if (url == null) return NavigationDecision.prevent;
    if (!request.isMainFrame) return NavigationDecision.navigate;

    if (widget.returnURLs.matches(url)) {
      _finish(const ApplePayReturned());
      return NavigationDecision.prevent;
    }
    if (request.url.startsWith(widget.cancelURL.toString())) {
      // The page stays where it is, so the same button can be tapped again.
      if (!_isDone) widget.onEvent(const ApplePayCancelled());
      return NavigationDecision.prevent;
    }
    if (_isButtonPage(url) && !_isButtonDrawn) {
      return NavigationDecision.navigate;
    }
    if (!url.isScheme('https') || !_isButtonDrawn || _isDone) {
      return NavigationDecision.prevent;
    }
    // Leaving the button page: Hesabe's script sends the authorised payment to
    // Hesabe as a top-level navigation, and Hesabe redirects to a return URL.
    if (!_hasLeft) {
      _hasLeft = true;
      widget.onEvent(const ApplePayProcessing());
    }
    return NavigationDecision.navigate;
  }

  /// The redirect to the return URL is not put to the navigation request
  /// callback. It shows as the web view's address changing.
  void _redirected(String? address) {
    final url = address == null ? null : Uri.tryParse(address);
    if (_isDone || url == null || !widget.returnURLs.matches(url)) return;
    // The plugin has no stopLoading: a blank page abandons the navigation.
    unawaited(_controller.loadRequest(Uri.parse(_blank)));
    _finish(const ApplePayReturned());
  }

  void _pageFinished(String url) {
    if (_isButtonDrawn || _isDone) return;
    _isButtonDrawn = true;
    widget.onEvent(const ApplePayReady());
  }

  void _httpError(HttpResponseError error) {
    final status = error.response?.statusCode;
    if (_isButtonDrawn || status == null) return;
    _finish(ApplePayFailed('The button page answered $status.'));
  }

  void _resourceError(WebResourceError error) {
    if (error is WebKitWebResourceError) {
      // Both are the echo of a navigation this class cancelled itself.
      if (error.domain == 'NSURLErrorDomain' && error.errorCode == -999) return;
      if (error.domain == 'WebKitErrorDomain' && error.errorCode == 102) return;
    }
    if (error.errorType == WebResourceErrorType.webContentProcessTerminated) {
      _finish(
        _hasLeft
            ? const ApplePayLost('The page stopped mid-payment.')
            : const ApplePayFailed('The button page stopped.'),
      );
      return;
    }
    _finish(
      _hasLeft
          ? ApplePayLost(error.description)
          : ApplePayFailed(error.description),
    );
  }

  // A button, not a page

  void _press(bool isDown) {
    if (mounted && _isPressed != isDown) setState(() => _isPressed = isDown);
  }

  @override
  Widget build(BuildContext context) {
    // WebKit's button has no pressed state; this one dims under the finger.
    return Listener(
      onPointerDown: (_) => _press(true),
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: AnimatedOpacity(
        opacity: _isPressed ? 0.6 : 1,
        duration: Duration(milliseconds: _isPressed ? 50 : 250),
        child: WebViewWidget(controller: _controller),
      ),
    );
  }
}
