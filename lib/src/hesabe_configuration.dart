import 'hesabe_environment.dart';
import 'return_urls.dart';

/// Everything the SDK is told once, at start-up. None of it is secret.
final class HesabeConfiguration {
  const HesabeConfiguration({
    required this.environment,
    required this.returnURLs,
    this.merchantDisplayName,
    this.applePayPageURL,
    this.clearsWebData = true,
  });

  /// The gateway your server creates sessions on.
  final HesabeEnvironment environment;

  /// The `responseUrl` and `failureUrl` your server sends to the Checkout API.
  /// The SDK ends the payment when Hesabe navigates to either.
  final ReturnURLs returnURLs;

  /// Shown in the bar above the payment page.
  final String? merchantDisplayName;

  /// The hosted page that draws the Apple Pay button, `hosting/apple-pay.html`
  /// in this repository. Apple Pay starts only on a page served over HTTPS from
  /// a domain registered with Apple, so it cannot ship inside the app. Needed
  /// by `HesabeApplePayButton` only.
  final Uri? applePayPageURL;

  /// Whether the sheet clears the web views' cookies, cache and local storage
  /// before a payment page opens and again when the payment ends, before
  /// `present` returns.
  ///
  /// The web view plugin keeps one store for all of the app's web views, on
  /// Android and on iOS, so clearing it also clears what the app's other web
  /// views stored: a customer signed in through a web view is signed out by
  /// every payment. Set it to `false` in such an app. What the payment's pages
  /// stored then stays on the device until the app clears it.
  ///
  /// `docs/HOW-IT-WORKS.md` lists what is cleared on each platform and what
  /// is not.
  final bool clearsWebData;

  @override
  bool operator ==(Object other) =>
      other is HesabeConfiguration &&
      other.environment == environment &&
      other.returnURLs == returnURLs &&
      other.merchantDisplayName == merchantDisplayName &&
      other.applePayPageURL == applePayPageURL &&
      other.clearsWebData == clearsWebData;

  @override
  int get hashCode => Object.hash(
    environment,
    returnURLs,
    merchantDisplayName,
    applePayPageURL,
    clearsWebData,
  );
}
