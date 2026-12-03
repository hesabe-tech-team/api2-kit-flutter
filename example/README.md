# Hesabe Demo

Every way of paying the Hesabe SDK offers, on Hesabe's sandbox: KNET, a card in Hesabe's
card form, the method list, Hesabe's own payment page, and saved cards. Every payment
ends on a result screen that shows what the SDK reported beside what the server confirmed
with Hesabe.

```sh
flutter run
```

It runs as it is, on an Android emulator, an iOS simulator or a device. Test cards are in
the [integration guide](../docs/INTEGRATION.md#test-on-the-sandbox).

| File | What it holds |
|---|---|
| `lib/config.dart` | The one file to edit: the environment, the return URL, the Apple Pay page, the price. |
| `lib/sandbox_merchant_server.dart` | Stands in for your server, with Hesabe's published sandbox keys. Never ship it: in your app these calls go to your own server, and the keys stay there. |
| `lib/checkout_view.dart` | The home screen: the order, every way of paying, the saved cards. |
| `lib/saved_cards_section.dart` | Paying with a saved card, adding one, removing one. |
| `lib/payment_record.dart` | One payment as the demo keeps it, and the payment history. |
| `lib/result_view.dart` | The result screen. |
| `lib/history_view.dart` | Every result the demo has shown. |
