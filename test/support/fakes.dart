import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Stands in for the web view plugin. It records what the SDK asks of each
/// web view, and a test plays the web view's callbacks through it.
final class FakeWebViewPlatform extends WebViewPlatform {
  final controllers = <FakeWebViewController>[];

  /// Everything the SDK did to the web views and to the store they share, in
  /// order: `load <address>`, `clear cookies`, `clear cache`,
  /// `clear localStorage`.
  final log = <String>[];

  /// While set, every clearing waits for it.
  Completer<void>? clearing;

  /// The web view opened last.
  FakeWebViewController get page => controllers.last;

  Future<void> _clear(String what) async {
    await clearing?.future;
    log.add('clear $what');
  }

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = FakeWebViewController(params, this);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _FakeWebViewWidget(params);

  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) => _FakeCookieManager(params, this);
}

final class FakeWebViewController extends PlatformWebViewController {
  FakeWebViewController(super.params, this._platform) : super.implementation();

  final FakeWebViewPlatform _platform;

  /// Every address the SDK sent the web view to.
  final loaded = <Uri>[];
  late FakeNavigationDelegate _delegate;

  // What the SDK asks of the web view

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => _delegate = handler as FakeNavigationDelegate;

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loaded.add(params.uri);
    _platform.log.add('load ${params.uri}');
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setUserAgent(String? userAgent) async {}

  @override
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) async {}

  @override
  Future<void> clearCache() => _platform._clear('cache');

  @override
  Future<void> clearLocalStorage() => _platform._clear('localStorage');

  // What the web view tells the SDK

  /// A navigation put to the SDK. The answer is whether the web view may make
  /// it.
  Future<NavigationDecision> request(
    String url, {
    bool isMainFrame = true,
  }) async => _delegate.onNavigationRequest!(
    NavigationRequest(url: url, isMainFrame: isMainFrame),
  );

  void start(String url) => _delegate.onPageStarted!(url);

  void finish(String url) => _delegate.onPageFinished!(url);

  /// A page that started and finished: it is on screen.
  void show(String url) {
    start(url);
    finish(url);
  }

  /// The page could not be loaded.
  void fail() => _delegate.onWebResourceError!(
    const WebResourceError(
      errorCode: -2,
      description: 'net::ERR_INTERNET_DISCONNECTED',
      isForMainFrame: true,
    ),
  );

  /// An HTTP status of 400 or more, reported the way Android reports it: with
  /// the address of the resource.
  void httpError(String url, int status) => _delegate.onHttpError!(
    HttpResponseError(
      request: WebResourceRequest(uri: Uri.parse(url)),
      response: WebResourceResponse(uri: Uri.parse(url), statusCode: status),
    ),
  );
}

final class FakeNavigationDelegate extends PlatformNavigationDelegate {
  FakeNavigationDelegate(super.params) : super.implementation();

  NavigationRequestCallback? onNavigationRequest;
  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  HttpResponseErrorCallback? onHttpError;
  WebResourceErrorCallback? onWebResourceError;
  UrlChangeCallback? onUrlChange;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async => this.onNavigationRequest = onNavigationRequest;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async =>
      this.onPageStarted = onPageStarted;

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async =>
      this.onPageFinished = onPageFinished;

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async =>
      this.onHttpError = onHttpError;

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async => this.onWebResourceError = onWebResourceError;

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async =>
      this.onUrlChange = onUrlChange;
}

final class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

final class _FakeCookieManager extends PlatformWebViewCookieManager {
  _FakeCookieManager(super.params, this._platform) : super.implementation();

  final FakeWebViewPlatform _platform;

  @override
  Future<bool> clearCookies() async {
    await _platform._clear('cookies');
    return true;
  }
}

/// Stands in for the system when the SDK hands it a link.
final class FakeUrlLauncher extends UrlLauncherPlatform {
  /// Every link handed over.
  final launched = <String>[];

  /// Whether an app takes the link. A test sets [error] to have the hand-off
  /// throw instead.
  bool opens = true;
  Object? error;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    if (error case final error?) throw error;
    return opens;
  }
}

/// A preferences store a test can hold up or break.
final class FakePreferences extends InMemorySharedPreferencesAsync {
  FakePreferences() : super.empty();

  /// While set, every write waits for it.
  Completer<void>? gate;

  /// While true, every read and write fails the way a platform channel does.
  bool isBroken = false;

  @override
  Future<String?> getString(
    String key,
    SharedPreferencesOptions options,
  ) async {
    if (isBroken) throw PlatformException(code: 'unavailable');
    return super.getString(key, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    await gate?.future;
    if (isBroken) throw PlatformException(code: 'unavailable');
    return super.setString(key, value, options);
  }
}
