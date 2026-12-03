# Changelog

## 1.0.0

The Hesabe payment SDK for Flutter, on Android and iOS. A port of the Hesabe iOS SDK: the
same keyless design, the same public names and the same results.

- `package:hesabe/hesabe.dart`: `HesabeSession`, `HesabeClient`, `CheckoutDetails`,
  `PaymentMethod`, `HesabeTransaction`, `PaymentResult`, `HesabePendingPayments`,
  `HesabeSavedCard`, `HesabeError`. No widgets.
- `package:hesabe/hesabe_ui.dart`: `HesabeCheckoutSheet`, `HesabeMethodLogo`,
  `HesabeStrings` in English and Arabic, and `HesabeApplePayButton` for iOS.
- KNET, cards in Hesabe's embedded card form, saving a card with or without a charge, and
  Hesabe's own payment page.
- An example app that runs every flow on Hesabe's sandbox.

This release replaces the earlier kit in this repository and shares no code or API with
it. `docs/INTEGRATION.md` is the guide for an app that moves to it.
