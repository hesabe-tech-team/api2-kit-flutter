import 'package:hesabe/hesabe_ui.dart';

/// Everything the app itself is told. None of it is secret: the sandbox keys
/// are in `sandbox_merchant_server.dart`, which stands in for your server.
abstract final class Config {
  /// The gateway the sessions are created on. `SandboxMerchantServer` is fixed
  /// to the sandbox, so this changes only when your own server creates the
  /// sessions.
  static const environment = HesabeEnvironment.sandbox;

  /// The `responseUrl` and `failureUrl` every session is created with. The SDK
  /// ends the payment when Hesabe navigates to it, and its page is never
  /// shown.
  static final returnURL = Uri.parse('https://example.com/hesabe/return');

  /// The hosted Apple Pay button page, for example
  /// `Uri.parse('https://example.com/apple-pay.html')`. `null` hides the
  /// button. The button is drawn on iOS only.
  static final Uri? applePayPage = null;

  /// The Apple Pay payment type on your account: 11 KNET debit, 13 KNET
  /// international.
  static const applePayMethod = PaymentMethod.applePayKNETDebit;

  /// The price shown in the app, in fils: thousandths of a dinar. The server
  /// charges its own copy of it.
  static const unitPrice = 250;

  static HesabeConfiguration get hesabe => HesabeConfiguration(
    environment: environment,
    returnURLs: ReturnURLs(returnURL),
    merchantDisplayName: 'Hesabe Demo',
    applePayPageURL: applePayPage,
  );
}

/// The only place an amount becomes text: three decimals, as Hesabe writes
/// amounts. Money is counted in whole fils and never held in a `double`.
String hesabeAmount(int fils) =>
    '${fils ~/ 1000}.${(fils % 1000).toString().padLeft(3, '0')}';
