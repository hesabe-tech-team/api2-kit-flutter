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

## The Flutter version

`android/` and `ios/` are the folders Flutter 3.35.3 creates, and `pubspec.lock` holds the
plugin versions that Flutter resolves. The example builds with Flutter 3.35.3 as it is.

One `android/` folder cannot serve every Flutter. Flutter 3.50.1 stops the build of this
one: "Your project's Gradle version (8.12.0) is lower than Flutter's minimum supported
version of 9.3.1". Flutter 3.35.3 does not build the folder Flutter 3.50.1 creates. On a
Flutter that refuses the folder, create both folders again and take the plugin versions
made for it:

```sh
rm -rf android ios
flutter create --platforms=android,ios --org com.hesabe --project-name hesabe_example .
rm test/widget_test.dart
flutter pub upgrade
flutter run
```

`flutter create` leaves `lib/` and `pubspec.yaml` as they are, and adds a test of its own
template app, which the third line removes. A release build then needs the `INTERNET`
permission again, the line in
[Step 1 of the integration guide](../docs/INTEGRATION.md#on-android). The Dart code is the
same on both versions, and GitHub Actions builds the example both ways on every push.

| File | What it holds |
|---|---|
| `lib/config.dart` | The one file to edit: the environment, the return URL, the Apple Pay page, the price. |
| `lib/sandbox_merchant_server.dart` | Stands in for your server, with Hesabe's published sandbox keys. Never ship it: in your app these calls go to your own server, and the keys stay there. |
| `lib/checkout_view.dart` | The home screen: the order, every way of paying, the saved cards. |
| `lib/saved_cards_section.dart` | Paying with a saved card, adding one, removing one. |
| `lib/payment_record.dart` | One payment as the demo keeps it, and the payment history. |
| `lib/result_view.dart` | The result screen. |
| `lib/history_view.dart` | Every result the demo has shown. |
