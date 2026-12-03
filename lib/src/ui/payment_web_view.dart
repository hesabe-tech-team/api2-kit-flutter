import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../hesabe_error.dart';
import '../return_urls.dart';
import 'sheet_chrome.dart';
import 'status_view.dart';

/// How the payment page's part of the flow ended. It never says how the
/// payment ended: the checkout sheet asks Hesabe for that.
sealed class PageOutcome {
  const PageOutcome();
}

/// Hesabe navigated to a return URL.
final class PageReturned extends PageOutcome {
  const PageReturned();
}

/// The customer tapped Cancel, or Back on Android.
final class PageCanceled extends PageOutcome {
  const PageCanceled();
}

/// The page could not be loaded, or the connection dropped.
final class PageFailed extends PageOutcome {
  const PageFailed(this.error, {required this.afterFirstPage});

  final HesabeError error;

  /// True when a page of the payment had been shown before this one failed.
  /// The customer may have paid on it. A payment whose first page never
  /// showed took no payment in the web view.
  final bool afterFirstPage;
}

/// Shows Hesabe's payment page under the sheet's bar and reports when the
/// payment flow has ended.
final class PaymentWebView extends StatefulWidget {
  const PaymentWebView({
    super.key,
    required this.pageURL,
    required this.returnURLs,
    required this.title,
    required this.cancelTitle,
    required this.loadingMessage,
    required this.clearsWebData,
    required this.onOutcome,
    this.cover,
  });

  final Uri pageURL;
  final ReturnURLs returnURLs;
  final String? title;
  final String cancelTitle;

  /// The line under the loader until the first page has rendered, for example
  /// "Connecting to KNET…".
  final String loadingMessage;

  /// Whether cookies, cache and local storage are cleared when the page goes.
  final bool clearsWebData;

  /// Called once, with how the flow ended.
  final ValueChanged<PageOutcome> onOutcome;

  /// What hides the page once the flow has ended: the loader while Hesabe is
  /// asked what happened, then the settled outcome. `null` while the customer
  /// is paying.
  final Status? cover;

  @override
  State<PaymentWebView> createState() => PaymentWebViewState();
}

final class PaymentWebViewState extends State<PaymentWebView> {
  late final WebViewController _controller;
  static const _blank = 'about:blank';

  bool _hasFinished = false;

  /// False until the first page has rendered. An HTTP error before that is
  /// Hesabe refusing the session, not a step of the payment.
  bool _hasShownPage = false;

  /// True while a later page of the flow loads: the bank's page after KNET's,
  /// or the way back to Hesabe. The loader for it spins in the bar and never
  /// covers the page the customer is on.
  bool _isLoadingNextPage = false;

  /// True on Android between a navigation this class allowed and the page it
  /// leads to. The plugin cancels every main-frame navigation there and loads
  /// the address again once [_decide] has answered, and the web view reports
  /// the cancelled one as a page that finished (Android 16, web view 133,
  /// December 2026). The redirect that opens KNET would lift the loader over
  /// an empty page.
  bool _isReloading = false;

  /// The addresses the main frame has been sent to. Android reports HTTP
  /// errors for every image and script of a page, with the address and
  /// without the frame, so an error counts only for one of these.
  final Set<String> _mainFrameURLs = {};

  @override
  void initState() {
    super.initState();
    _mainFrameURLs.add(widget.pageURL.toString());
    _controller = _makeController();
    unawaited(_load());
  }

  @override
  void dispose() {
    // The app took the sheet off screen while the customer was paying. The
    // page stops as it does when the flow ends, and nothing the web view
    // reports from here on reaches this state.
    if (!_hasFinished) {
      _hasFinished = true;
      _leave();
    }
    if (widget.clearsWebData) unawaited(_clearWebData(_controller));
    super.dispose();
  }

  WebViewController _makeController() {
    // No JavaScript channel, no console forwarding, no zoom setting and no
    // runJavaScript anywhere in this class: on iOS each of them adds a user
    // script or evaluates one, and WebKit switches Apple Pay off in a web
    // view the app has injected script into.
    final controller = WebViewController.fromPlatformCreationParams(
      WebViewPlatform.instance is WebKitWebViewPlatform
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
            )
          : const PlatformWebViewControllerCreationParams(),
    );
    controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _decide,
        onPageStarted: _pageStarted,
        onUrlChange: (change) => _urlChanged(change.url),
        onPageFinished: _pageFinished,
        onHttpError: _httpError,
        onWebResourceError: _resourceError,
      ),
    );
    return controller;
  }

  Future<void> _load() async {
    // Android's web view runs no script until told to. This is a setting, not
    // an injected script.
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    if (!mounted) return;
    final background = SheetTheme.of(context).background;
    final agent = _tabletUserAgent();
    if (agent != null) await _controller.setUserAgent(agent);
    // Hesabe's card form has a transparent page around the fields, so the
    // sheet's background shows through in light and dark mode.
    await _controller.setBackgroundColor(background);
    // The flow can end while the web view is set up: Cancel, or a sheet the
    // app took off screen.
    if (_hasFinished) return;
    await _controller.loadRequest(widget.pageURL);
  }

  /// An iPad web view asks for desktop pages by default, with a Macintosh
  /// user agent, and Hesabe's card form answers a desktop user agent with
  /// HTTP 403 (sandbox, December 2026). The plugin cannot set the web view's
  /// content mode, so on a tablet-sized iOS display the web view is given the
  /// user agent an iPad sends for mobile pages. An Android web view is served
  /// the form on a tablet-sized display as it is.
  String? _tabletUserAgent() {
    if (defaultTargetPlatform != TargetPlatform.iOS) return null;
    final display = View.of(context).display;
    if (display.size.shortestSide / display.devicePixelRatio < 600) return null;
    final version = RegExp(r'(\d+)\.(\d+)(?:\.(\d+))?')
        .firstMatch(Platform.operatingSystemVersion);
    if (version == null) return null;
    final system = [
      version.group(1),
      version.group(2),
      ?version.group(3),
    ].join('_');
    return 'Mozilla/5.0 (iPad; CPU OS $system like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148';
  }

  /// Card entry and gateway cookies must not outlive the payment inside the
  /// app. The plugin has no store of the web view's own to throw away, so the
  /// one store all of the app's web views share is cleared.
  static Future<void> _clearWebData(WebViewController controller) async {
    try {
      await WebViewCookieManager().clearCookies();
      await controller.clearCache();
      await controller.clearLocalStorage();
    } on PlatformException {
      // The web view is already gone. There is nothing left to clear it with.
    }
  }

  // Outcome

  void cancel() {
    // Not "payment failed": a charge may be in flight, or already taken in a
    // banking app. The sheet asks Hesabe before it says anything.
    _finish(const PageCanceled());
  }

  void _finish(PageOutcome outcome) {
    if (_hasFinished) return;
    _hasFinished = true;
    if (mounted) setState(() => _isLoadingNextPage = false);
    _leave();
    widget.onOutcome(outcome);
  }

  /// The plugin has no stopLoading. A new navigation abandons the one in
  /// flight, so nothing of the page keeps loading under the cover, or after
  /// the sheet has gone.
  void _leave() => unawaited(_controller.loadRequest(Uri.parse(_blank)));

  /// Every navigation callback funnels through here, so they cannot disagree.
  bool _endIfReturn(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || !widget.returnURLs.matches(uri)) return false;
    _finish(const PageReturned());
    return true;
  }

  // Navigation

  FutureOr<NavigationDecision> _decide(NavigationRequest request) {
    if (_hasFinished) {
      // Only the blank page that abandons the flow's last navigation.
      return request.url == _blank
          ? NavigationDecision.navigate
          : NavigationDecision.prevent;
    }
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.navigate;

    // The return URL is looked for first, whatever its scheme: an app may
    // return to a link of its own, and that is the end of the flow, not a
    // link for the system. It is never loaded: a slow or missing page on the
    // merchant's site must not strand a customer who has paid.
    if (request.isMainFrame && _endIfReturn(request.url)) {
      return NavigationDecision.prevent;
    }
    final scheme = uri.scheme.toLowerCase();

    // KNET and several issuers hand 3-D Secure to a banking app over a custom
    // scheme. A web view drops those, or shows an error page, and the
    // customer is left on a dead page. Frames keep their about:, blob: and
    // data: documents.
    if (scheme != 'http' && scheme != 'https') {
      if (!request.isMainFrame ||
          const {'', 'about', 'blob', 'data', 'javascript'}.contains(scheme)) {
        return NavigationDecision.navigate;
      }
      unawaited(_openOutside(request.url));
      return NavigationDecision.prevent;
    }

    if (request.isMainFrame) {
      _mainFrameURLs.add(request.url);
      _isReloading = defaultTargetPlatform == TargetPlatform.android;
    }
    return NavigationDecision.navigate;
  }

  /// Hands a link to the system: a banking app's scheme, `tel:`, `mailto:`.
  Future<void> _openOutside(String url) async {
    final intent = _IntentLink.parse(url);
    final target = intent == null ? Uri.parse(url) : intent.target;
    var opened = false;
    if (target != null) {
      try {
        opened = await launchUrl(target, mode: LaunchMode.externalApplication);
      } on PlatformException {
        // No app on the device takes the link.
      }
    }
    // An Android intent link may name a web page for a device without the
    // app. It opens in place.
    final fallback = intent?.fallback;
    if (!opened && fallback != null && !_hasFinished) {
      await _controller.loadRequest(fallback);
    }
  }

  void _pageStarted(String url) {
    if (_hasFinished) return;
    // On iOS a server redirect stays inside one navigation and is not put to
    // the navigation request callback. Hesabe returns to `responseUrl` with
    // exactly such a redirect; this callback and the URL change below are
    // where it shows.
    if (_endIfReturn(url)) return;
    _mainFrameURLs.add(url);
    _isReloading = false;
    if (_hasShownPage) setState(() => _isLoadingNextPage = true);
  }

  void _urlChanged(String? url) {
    if (_hasFinished || url == null) return;
    if (_endIfReturn(url)) return;
    _mainFrameURLs.add(url);
  }

  void _pageFinished(String url) {
    if (_hasFinished) return;
    // The first page is on screen: the loader lifts on this event and on
    // nothing else. A page that reached a return URL by script ends the flow
    // here.
    if (_endIfReturn(url)) return;
    if (_isReloading) return;
    setState(() {
      _isLoadingNextPage = false;
      _hasShownPage = true;
    });
  }

  void _httpError(HttpResponseError error) {
    if (_hasFinished || _hasShownPage) return;
    final status = error.response?.statusCode;
    if (status == null || status < 400) return;
    // iOS reports the status of a frame's page with no address. Android
    // reports every resource with its address.
    final url = error.request?.uri.toString();
    if (url != null && !_mainFrameURLs.contains(url)) return;
    _finish(
      PageFailed(
        HesabeError.rejected('the payment page answered HTTP $status'),
        afterFirstPage: false,
      ),
    );
  }

  void _resourceError(WebResourceError error) {
    if (_hasFinished) return;
    if (error.isForMainFrame == false) return;
    if (error is WebKitWebResourceError) {
      // Both are the echo of a navigation this class cancelled itself.
      if (error.domain == 'NSURLErrorDomain' && error.errorCode == -999) return;
      if (error.domain == 'WebKitErrorDomain' && error.errorCode == 102) return;
    }
    final description =
        error.errorType == WebResourceErrorType.webContentProcessTerminated
        ? 'the payment page stopped'
        : error.description;
    _finish(
      PageFailed(
        HesabeError.connection(description),
        afterFirstPage: _hasShownPage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover =
        widget.cover ??
        (_hasShownPage ? null : Status.loading(widget.loadingMessage));
    return Column(
      children: [
        SheetBar(
          title: widget.title,
          cancelTitle: widget.cancelTitle,
          onCancel: _hasFinished ? null : cancel,
          trailing: _isLoadingNextPage ? const Spinner(size: 20) : null,
        ),
        Expanded(
          child: Padding(
            // The keyboard takes room from the page, not from over it.
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                WebViewWidget(
                  controller: _controller,
                  layoutDirection: Directionality.of(context),
                ),
                // Covers the page while it opens, and again once the flow
                // ends, so the customer sees what is happening and not a blank
                // page or a sheet that vanishes mid-transaction.
                if (cover != null) StatusView(status: cover),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// An Android intent link, such as
/// `intent://pay/123#Intent;scheme=bank;package=com.example.bank;end`. It may
/// carry `S.browser_fallback_url`, a web page for a device without the app.
///
/// `url_launcher` opens plain links only. The link is rebuilt with its real
/// scheme, `bank://pay/123`; the package, the action and the extras the
/// intent names are not passed on.
final class _IntentLink {
  const _IntentLink({required this.target, required this.fallback});

  /// The link with the scheme the intent names. `null` when it names none.
  final Uri? target;

  /// The web page for a device without the app, when the intent names one.
  final Uri? fallback;

  static _IntentLink? parse(String url) {
    if (!url.toLowerCase().startsWith('intent:')) return null;
    final marker = url.indexOf('#Intent;');
    if (marker < 0) return const _IntentLink(target: null, fallback: null);

    final fields = <String, String>{};
    for (final field in url.substring(marker + 8).split(';')) {
      final equals = field.indexOf('=');
      if (equals > 0) {
        fields[field.substring(0, equals)] = field.substring(equals + 1);
      }
    }

    final scheme = fields['scheme'];
    final rest = url.substring('intent:'.length, marker);
    final page = fields['S.browser_fallback_url'];
    final fallback = page == null
        ? null
        : Uri.tryParse(Uri.decodeComponent(page));
    return _IntentLink(
      target: scheme == null ? null : Uri.tryParse('$scheme:$rest'),
      fallback: fallback != null && fallback.isScheme('https')
          ? fallback
          : null,
    );
  }
}
