# Hesabe Flutter SDK: integration guide

The Hesabe Flutter SDK adds KNET, Visa and Mastercard, saved cards and Apple Pay to a
Flutter app, on Android and on iOS. Your server creates a payment session with your
merchant keys. The app hands the session to the SDK. The SDK shows the payment, follows
the customer through KNET, 3-D Secure or Apple Pay, asks Hesabe how the payment ended,
and returns that to your app. The Apple Pay button is for iOS.

The app holds no merchant key and does no encryption. A card number is typed into
Hesabe's own card form and never passes through your app's code or your server.

This guide goes from an empty project to a paid order in six steps, then covers each use
case with its code. [How it works](HOW-IT-WORKS.md) explains what happens underneath.
The code comes from the complete app in [`example/`](../example).

| Pay | Choose a method | Card form | Result |
|---|---|---|---|
| <img src="images/home.png" width="190" alt="The example's home screen"> | <img src="images/method-list.png" width="190" alt="The SDK's method list"> | <img src="images/card-form.png" width="190" alt="Hesabe's card form in the sheet"> | <img src="images/result-paid.png" width="190" alt="The example's result screen"> |

The screenshots in this guide are from an Android emulator.

## Requirements

- Flutter 3.35.3 or later. `pubspec.yaml` asks for Dart 3.9. The unit tests run on
  Flutter 3.35.3 with Dart 3.9.2 and on Flutter 3.50.1 with Dart 3.14.0.
- Android: a `minSdk` of 24 (Android 7.0) or higher, which is the default of Flutter
  3.35.3 and of Flutter 3.50.1. That is the floor the example builds for. Payments were
  run on Android 16 only.
- iOS: a deployment target of iOS 13 or later. Flutter 3.35.3 creates an app for iOS 13,
  which is what the example builds for, and Flutter 3.50.1 creates one for iOS 15.
  Payments were run on iOS 26.2 only, in a simulator.
- The example is the app Flutter 3.35.3 builds. Its
  [README](../example/README.md#the-flutter-version) has the steps for a newer Flutter.
- No native code of its own and no platform channel: the package is pure Dart.
- No Material and no Cupertino widgets. The SDK draws its screens with
  `package:flutter/widgets.dart` alone, so it fits an app on
  `package:flutter/material.dart`, on `package:material_ui`, on Cupertino or on a design
  system of its own.
- No entitlement, and nothing added to `Info.plist`. An Android release build needs the
  `INTERNET` permission: Step 1 has the line.

The package depends on these, all published by flutter.dev or dart.dev:

| Package | What the SDK uses it for |
|---|---|
| `http` | The keyless calls to Hesabe. |
| `shared_preferences` | The tokens of payments in flight, kept across launches. |
| `url_launcher` | Links that belong to another app, such as a banking app's. |
| `webview_flutter`, with `webview_flutter_android` and `webview_flutter_wkwebview` | The payment page. |

The package has two libraries:

| Library | Use it when |
|---|---|
| `package:hesabe/hesabe_ui.dart` | You want the checkout sheet, the method logos and the Apple Pay button. It exports `hesabe.dart`. |
| `package:hesabe/hesabe.dart` | You draw every screen yourself. It has sessions, lookups, results, pending payments and saved cards, and no widgets. |

## What you need from Hesabe

1. A merchant account with its keys from Merchant Panel, Profile, Merchant Keys: merchant
   code, access code, secret key (32 characters), IV key (16 characters). They go on your
   server, never in the app.
2. For cards in the embedded form and for saved cards: the Direct Method enabled on your
   account. Email support@hesabe.com.
3. For the Apple Pay button, on iOS: Apple Pay enabled on your account (email
   support@hesabe.com) and a domain of yours registered with Apple through Hesabe (email
   itsupport@hesabe.com). [Add the Apple Pay button](#add-the-apple-pay-button) has the
   details.

Hesabe's sandbox account, published in its documentation, is enough for every step
except Apple Pay.

## Step 1. Add the SDK

### In `pubspec.yaml`

Add the package from Hesabe's repository, by its release tag:

```yaml
dependencies:
  hesabe:
    git:
      url: https://github.com/hesabe-tech-team/api2-kit-flutter.git
      ref: v1.2.0
```

Then fetch it:

```sh
flutter pub get
```

`flutter pub get` records the commit it resolved in your app's `pubspec.lock`. Commit
that file with the app so every machine builds the same version.

### On Android

A release build reaches Hesabe only with the `INTERNET` permission. Add this line to
`android/app/src/main/AndroidManifest.xml`, inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

A debug build has the permission from the debug manifest that `flutter create` writes, so
a missing line shows in the release build only. The app's `minSdk` is 24 or higher, which
is the default of Flutter 3.35.3 and of Flutter 3.50.1.

### On iOS

Nothing is added to `Info.plist`, and the app needs no entitlement. The deployment target
is iOS 13 or later.

Check: `import 'package:hesabe/hesabe_ui.dart';` compiles in a file of your app.

## Step 2. Create the session on your server

A session is one payment. Your server creates it with the Checkout API, the same request
Hesabe's other integrations use: `POST https://sandbox.hesabe.com/checkout` on the
sandbox and `POST https://api.hesabe.com/checkout` in production, encrypted with your
keys, with your access code in the `accessCode` header. This is the payload before
encryption:

```json
{
  "merchantCode": "842217",
  "amount": "1.000",
  "currency": "KWD",
  "paymentType": 0,
  "orderReferenceNumber": "ORDER-1001",
  "responseUrl": "https://example.com/hesabe/return",
  "failureUrl": "https://example.com/hesabe/return",
  "version": "2.0"
}
```

| Field | What to send |
|---|---|
| `merchantCode` | Your merchant code. |
| `amount` | A string with exactly three decimals. Your server computes it. |
| `currency` | `KWD`. |
| `paymentType` | `0`. The app chooses the method, so one session serves every method. |
| `orderReferenceNumber` | Your own order number. Hesabe returns it with the payment. |
| `responseUrl`, `failureUrl` | The same two URLs for every payment. Nothing has to exist at them: the SDK ends the payment when Hesabe navigates to either, and the page behind them is never shown. |
| `version` | `"2.0"`. A session that carries a customer for saved cards is `"3.0"`. |

Hesabe's answer is encrypted the same way. Decrypted, it has the session's `token` and
`response.data`:

```json
{
  "status": true,
  "code": 200,
  "token": "842217...",
  "response": { "data": "9e5a960d..." }
}
```

- `response.data` is what the app needs. It is a hex string of about 190 characters. It
  opens this one payment and cannot create another, so it is safe on the device.
- `token` is what your server looks the payment up by afterwards. Store it with the
  order.

The endpoint your app calls is yours to shape. The app says what was ordered, never what
it costs, and gets the session back. This is the one the example is written against:

```http
POST /payments/session
{"quantity": 2}

200 OK
{"data": "9e5a960d...", "token": "842217...", "reference": "ORDER-1001", "amount": "0.500"}
```

Check: open `https://sandbox.hesabe.com/payment?data=` followed by the `data` string in a
browser. Hesabe's payment page appears.

## Step 3. Configure the SDK

```dart
import 'package:hesabe/hesabe_ui.dart';

final configuration = HesabeConfiguration(
  environment: HesabeEnvironment.sandbox,
  returnURLs: ReturnURLs(Uri.parse('https://example.com/hesabe/return')),
  merchantDisplayName: 'Example Store',
);
```

| Value | What it is |
|---|---|
| `environment` | `HesabeEnvironment.sandbox` or `HesabeEnvironment.production`. A session works only on the gateway that created it. |
| `returnURLs` | The `responseUrl` and `failureUrl` from Step 2. The SDK ends the payment when Hesabe navigates to either. `ReturnURLs.separate(success:, failure:)` takes two different ones. |
| `merchantDisplayName` | The title above the payment page. |
| `applePayPageURL` | The hosted Apple Pay button page. Needed by the Apple Pay button only. |
| `clearsWebData` | `true` unless you set it. The sheet then clears the web views' cookies, cache and local storage before a payment page opens and when the payment ends. Set it to `false` in an app that signs customers in through a web view: [How it works](HOW-IT-WORKS.md#what-the-clearing-removes) says why, and what the clearing leaves. |

None of these is secret. Create the configuration once and reuse it.

## Step 4. Present the checkout

From any widget, with a `BuildContext` under your app's `Navigator`:

```dart
final session = HesabeSession(data: dataFromYourServer);
final sheet = HesabeCheckoutSheet(configuration: configuration);

final result = await sheet.present(
  session,
  methods: [PaymentMethod.knet, PaymentMethod.card],
  from: context,
);
switch (result) {
  case PaymentPaid(:final transaction):
    showReceipt(transaction.orderReference);
  case PaymentCardSaved():
    reloadSavedCards();
  case PaymentFailed() || PaymentCanceled() || PaymentNotStarted():
    offerToPayAgain();
  case PaymentPending() || PaymentUnconfirmed():
    showOrderIsBeingChecked();
}
```

`HesabeSession(data:)` throws a `HesabeError` when the string is not `response.data`.
`present` is one call, and it returns the result once the sheet has gone.

The sheet is on screen as soon as it is called. It shows a loader while it reads the
session, while the payment page opens and while it asks Hesabe how the payment ended, so
a tap is always answered. The customer leaves through Cancel, and the sheet closes itself
when the payment has a result.

The sheet is a full-screen page that rises from the bottom over the whole app, pushed on
the app's root `Navigator`. It cannot be swiped away. On Android, Back does what Cancel
does: one lookup, then the result. A second `present` while a sheet is on screen returns
`PaymentNotStarted`.

The SDK draws the sheet in plain system colours, light or dark by the device setting, and
takes nothing from your app's theme. `brightness` fixes one of the two, and `accentColor`
colours Cancel and the retry button:

```dart
final sheet = HesabeCheckoutSheet(
  configuration: configuration,
  brightness: Brightness.light,
  accentColor: const Color(0xFF0B6BCB),
);
```

Check: on the sandbox, pay with KNET test card `8888880000000001`, expiry `09/30`, PIN
`1234`: Submit, then Confirm. The sheet shows "Payment complete" and returns
`PaymentPaid`.

## Step 5. Handle the result

`present` returns one of seven results. Every one comes from asking Hesabe, never from
the redirect. `PaymentResult` is a sealed class with seven subclasses, so a `switch` over
them is exhaustive.

| Result | Meaning | What the app does |
|---|---|---|
| `PaymentPaid` | Hesabe confirms the payment. | Show the receipt. |
| `PaymentCardSaved` | Hesabe stored the card and charged nothing. | Reload the saved cards. |
| `PaymentFailed` | Hesabe recorded the attempt and it did not go through. | Offer to pay again with a new session. |
| `PaymentPending` | Hesabe has the payment and has not settled it. | Do not charge again. Check later. |
| `PaymentCanceled` | The customer closed the payment and Hesabe has no transaction. | Nothing was charged. |
| `PaymentUnconfirmed` | The flow ended and the SDK could not learn how: Hesabe could not be asked, or it had no transaction after a return or after a page that failed mid-payment. | The customer may have been charged. Check from your server. |
| `PaymentNotStarted` | The session was refused, or the first page never loaded. | Nothing was charged. Create a new session. |

Each has a constructor on `PaymentResult` too: `PaymentResult.paid(transaction)`,
`PaymentResult.canceled()`.

`PaymentPaid`, `PaymentCardSaved`, `PaymentFailed` and `PaymentPending` carry a
`HesabeTransaction`, Hesabe's record of the payment:

| Property | What it holds |
|---|---|
| `status` | Hesabe's status word: `SUCCESSFUL`, `FAILED`, or `AUTHORIZED` for a saved card. |
| `amount` | The amount with three decimals, as Hesabe writes it. |
| `orderReference` | The `orderReferenceNumber` your server sent. |
| `token` | The session token. |
| `paymentID`, `transactionID` | Hesabe's ids for the payment. |
| `trackID`, `terminal` | The gateway's track id and terminal. |
| `authCode` | The bank's authorisation code, when Hesabe reports one. |
| `paymentType` | Hesabe's name for the method used, for example `KNET`. |
| `cardType`, `maskedCard` | The card scheme and the masked number, when Hesabe reports them. |
| `datetime` | Kuwait time (UTC+3) with no zone, as Hesabe writes it. |
| `rawJSON` | The whole record as indented JSON. |

`rawJSON` includes the customer's name, email and mobile number as your server sent them
to Hesabe. Keep it out of logs and off the screens your customers see. `toJson()` gives
Hesabe's record back unchanged and `HesabeTransaction.fromJson` reads it, so an app can
store a result and read it again.

`PaymentUnconfirmed` and `PaymentNotStarted` carry a `HesabeError`, a sealed class too:
`HesabeConfigurationError`, `HesabeConnectionError`, `HesabeRejectedError` or
`HesabeNoTransactionError`. Its `message` says what went wrong, and its `description` is
a sentence for a developer or a support screen.

A session is single use. After any result except `PaymentNotStarted`, the next attempt
needs a new session from your server.

## Step 6. Confirm the payment on your server

The result in the app is for the screen. It travelled through the customer's device, so
it does not release an order. Your server asks Hesabe itself, with your keys:

1. When it creates the session, your server stores the `token` with the order.
2. When the app reports a result, or when Hesabe's webhook arrives, your server looks the
   payment up by that token with the Transaction Enquiry API:
   `GET https://api.hesabe.com/api/transaction/<token>`, with the `accessCode` header.
3. The order is paid when Hesabe's record says `SUCCESSFUL` and its amount and order
   reference are the order's.

A session nobody has paid has no transaction, and Hesabe answers "not found".

The example's server answers the app like this, and the example shows the two answers
side by side:

```http
POST /payments/confirm
{"token": "842217..."}

200 OK
{"paid": true, "status": "SUCCESSFUL", "transaction": {...}}
```

Check: after a sandbox payment, your server's lookup and the SDK's result agree.

## Use cases

### Let the customer choose a method

Pass several methods. The sheet shows a list of those enabled on your account, each with
Hesabe's logo, then opens the chosen one. The SDK draws the list: the amount as Hesabe
reports it, and under it one row for each method, its logo on a white badge.

```dart
final result = await sheet.present(
  session,
  methods: [PaymentMethod.knet, PaymentMethod.card, PaymentMethod.amex],
  from: context,
);
```

A method that is not enabled on the account is left out of the list. If only one of them
is enabled the sheet opens it directly, and if none is the sheet returns
`PaymentNotStarted`. Closing the list returns `PaymentCanceled`.

### Open one method directly

Pass one method. The sheet skips the list and opens that method: `[PaymentMethod.knet]`
goes straight to KNET's page.

```dart
final result = await sheet.present(
  session,
  methods: [PaymentMethod.knet],
  from: context,
);
```

A payment method is Hesabe's payment type id. `PaymentMethod.knet` is 1,
`PaymentMethod.card` is 2 and `PaymentMethod.amex` is 7. Any other id works as
`PaymentMethod(18)`. Google Pay, type 16, is not part of the SDK: the method list never
offers it, on either platform. On Android the list never offers the Apple Pay types, 9 to
14, either.

### Take a card in Hesabe's card form

Pass `[PaymentMethod.card]`, or let the customer pick the card in the method list. The
sheet shows Hesabe's embedded card form under its title bar: the card fields and a pay
button, with 3-D Secure in the same sheet.

```dart
final result = await sheet.present(
  session,
  methods: [PaymentMethod.card],
  from: context,
);
```

Hesabe has one card type per card gateway: 2 is Visa and Mastercard through MPGS, and 5
is the same cards through CyberSource. Which one an account has is Hesabe's setting, so
`PaymentMethod.card` means Visa and Mastercard on either, and `PaymentMethod.amex` stands
for types 7 and 8 the same way. Pass `PaymentMethod.card` and build nothing on the
gateway's id.

The form needs the Direct Method on your account. Without it, and for American Express
until the form lists it for your account, the sheet opens Hesabe's payment page for the
card instead.

### Use Hesabe's hosted payment page

Pass no methods. The sheet opens Hesabe's Indirect Method page, where the customer
chooses among every method enabled on your account.

```dart
final result = await sheet.present(session, from: context);
```

### Add the Apple Pay button

Apple Pay through Hesabe starts from a web page on a domain registered with Apple, and
WebKit refuses to start it from a page inside the app. So the button is WebKit's own
Apple Pay button, drawn by a small hosted page in a web view the size of the button. You
host that page. It is the same file for every payment and holds no keys.

The button is for iOS. On Android `HesabeApplePayButton` takes its room and draws
nothing, so the example builds it on iOS only:

```dart
bool get _showsApplePay =>
    Config.applePayPage != null &&
    Theme.of(context).platform == TargetPlatform.iOS;
```

Set it up once:

1. Ask Hesabe to enable Apple Pay on your account (support@hesabe.com), and ask which
   Apple Pay payment types it has: `11` is KNET debit, `13` is KNET international, `9` is
   MPGS.
2. Email itsupport@hesabe.com with the domain that will serve the button page. Hesabe
   sends back a domain association file. Serve it as plain text at
   `https://example.com/.well-known/apple-developer-merchantid-domain-association.txt`,
   with your domain in the place of `example.com`, and only then tell Hesabe to verify. A
   verification that runs before the file is live fails silently.
3. Copy [`hosting/apple-pay.html`](../hosting/apple-pay.html) to that domain. Any static
   host works. Use the exact host you registered: if you registered the apex, do not use
   `www`. The file is the same as in the Hesabe iOS SDK, so a domain that already serves
   it needs nothing new.
4. Give the page's address to the SDK, in the configuration from Step 3:

```dart
final configuration = HesabeConfiguration(
  environment: HesabeEnvironment.production,
  returnURLs: ReturnURLs(Uri.parse('https://example.com/hesabe/return')),
  merchantDisplayName: 'Example Store',
  applePayPageURL: Uri.parse('https://example.com/apple-pay.html'),
);
```

Then place the button in your own screen, with a session from Step 2:

```dart
HesabeApplePayButton(
  session: session,
  configuration: configuration,
  method: PaymentMethod.applePayKNETDebit,
  type: HesabeApplePayButtonType.buy,
  style: HesabeApplePayButtonStyle.automatic,
  cornerRadius: 8,
  onResult: (result) => handle(result),
)
```

- `method` is the Apple Pay payment type on your account.
- `type` is the wording: `plain`, `buy`, `checkout`, `book`, `subscribe`, `donate` or
  `order`. `style` is `automatic`, `black`, `white` or `whiteOutline`.
- `height` is 50 logical pixels unless you set it. The button takes the width it is
  given.
- The button shows a stand-in while the page loads, "Processing" while Hesabe charges,
  and "Try again" with the reason when it cannot start.
- Closing the Apple Pay sheet is not a result. The button stays ready.
- `onProcessing` is called when the customer has authorised the payment and Hesabe is
  taking it. Keep the customer from changing the order until `onResult` follows. The
  result is reported even when the button was removed from the screen in between.
- A session is single use. Give the button a new session, and a new `key`, for the next
  payment. This is the example's button:

```dart
return HesabeApplePayButton(
  key: ValueKey(order.token),
  session: order.session,
  configuration: Config.hesabe,
  method: Config.applePayMethod,
  cornerRadius: 0,
  // From here to the result the order must not change: a new quantity
  // replaces the button, and with it the session being paid.
  onProcessing: () =>
      setState(() => _busy = const _Paying(PaymentFlow.applePay())),
  onResult: (result) {
    if (!mounted) return;
    setState(() => _busy = null);
    _show(
      PaymentRecord.result(
        result,
        flow: const PaymentFlow.applePay(),
        order: order,
      ),
    );
    unawaited(_prepareApplePay());
  },
);
```

Each Apple Pay payment type has its own registration with Apple. In the iOS SDK's runs on
a production account in November 2026 the same domain was accepted for type `11` and
refused for type `13`. Ask Hesabe to register the domain for each type you use.

Apple Pay test cards do not work on Hesabe's sandbox at the time of writing (Hesabe,
November 2026), so test the button on production with a small amount. The button of this
SDK has not been run on a device.

### Offer to save the card during a payment

Saved cards belong to a Hesabe customer, and every call that touches them needs your
keys, so they are your server's. The app shows the card form and the list.

Your server creates the Hesabe customer once per user, with
`POST api/direct-payment/customer`, and keeps the `customer_id` it returns in the user's
row:

```json
{
  "merchantCode": "842217",
  "name": "Demo Customer",
  "email": "demo.customer@example.com",
  "mobile_number": "50000001"
}
```

Hesabe refuses a second customer with the same email or mobile number.

To offer saving, your server puts the customer on the session. These three fields join
the payload from Step 2:

```json
{
  "saveCard": true,
  "customer_id": 4026,
  "version": "3.0"
}
```

The app presents the session as before. The card form then shows "I agree that my card
details will be securely saved". A customer who agrees and pays gets `PaymentPaid`, and
the card is in your server's list afterwards.

### Save a card without a charge

Your server creates the same session with amount `"0.000"`. The form's button reads "Save
Card", nothing is charged, and the SDK returns `PaymentCardSaved`. The session decides
what the sheet shows, so the app passes no methods:

```dart
final session = HesabeSession(data: zeroAmountSessionFromYourServer);
final result = await sheet.present(session, from: context);
if (result is PaymentCardSaved) reloadSavedCards();
```

The form refuses a card the customer has already saved: "This card is already saved.
Please use your saved card to proceed." (sandbox, December 2026).

| Saving while paying | Saving without a charge | The result | The card in the example's list |
|---|---|---|---|
| <img src="images/card-form-consent.png" width="190" alt="The card form with the consent line"> | <img src="images/save-card-form.png" width="190" alt="The card form with a Save Card button"> | <img src="images/result-card-saved.png" width="190" alt="The example's result for a saved card"> | <img src="images/saved-cards.png" width="190" alt="The example's saved cards"> |

### List, charge and remove saved cards

| What happens | Who does it | Hesabe call |
|---|---|---|
| List the customer's cards | Your server | `GET api/direct-payment/cards` |
| Pay with a saved card | Your server | `POST api/direct-payment/charge-card` |
| Remove a card | Your server | `DELETE api/direct-payment/cards/{cardId}` |

`HesabeSavedCard.fromJson` reads each entry of Hesabe's `cards` list unchanged, so your
server can pass the list through. `jsonDecode` is from `dart:convert`:

```dart
final list = jsonDecode(bodyFromYourServer) as Map<String, dynamic>;
final cards = [
  for (final entry in list['cards'] as List<dynamic>)
    HesabeSavedCard.fromJson(entry as Map<String, dynamic>),
];
final name = cards[0].displayName; // Mastercard •••• 0008
```

To pay with a saved card, the app sends the card's `id` to your server, and your server
charges it. This is the example's charge, in the place of your server:

```dart
// With the customer on the charge, Hesabe refuses a card saved by anyone
// else. Sent once and never again: Hesabe has no idempotency keys, so a
// retry is a second charge.
final answer = await _send('POST', 'api/direct-payment/charge-card', {
  'card_id': card.id,
  'amount': amount,
  'customer_id': customer,
  'order_reference': reference,
});
```

A charge has no page and no 3-D Secure: Hesabe authenticated the card when it was saved.
The answer to your server is the result, `CAPTURED` when paid, so there is nothing for
the SDK to confirm. Ask the customer before charging: the example asks "Pay KWD 0.250
with Mastercard •••• 0008?".

Before removing a card, your server checks that it belongs to the signed-in customer:
Hesabe's call takes any card id of the merchant. The saved-card calls allow 30 a minute.

### Show a result screen

The SDK's own confirmation is one line in the sheet: "Payment complete", "Card saved" or
"Payment not completed". The screen after it is yours. The example's result screen shows
what a customer and a support agent need, and where each row comes from:

| Row | Source |
|---|---|
| Amount | `transaction.amount` |
| Method, with Hesabe's logo | `transaction.paymentType`, `HesabeMethodLogo` |
| Card | `transaction.maskedCard` |
| Order reference | `transaction.orderReference` |
| Payment ID, Transaction ID | `transaction.paymentID`, `transaction.transactionID` |
| Payment token | The `token` your server returned with the session |
| Date and time | `transaction.datetime` |
| Status | `transaction.status` |
| Auth code | `transaction.authCode` |
| Track ID, Terminal | `transaction.trackID`, `transaction.terminal` |
| What the SDK reported | The `PaymentResult` |
| What the server confirmed | Your server's own lookup, from Step 6 |
| Raw response | `transaction.rawJSON`, for a developer build |

| Paid | Bank details and verification | Canceled |
|---|---|---|
| <img src="images/result-paid.png" width="210" alt="A paid result"> | <img src="images/result-verification.png" width="210" alt="Bank and gateway details, and the SDK's answer beside the server's"> | <img src="images/result-canceled.png" width="210" alt="A canceled payment with no transaction at Hesabe"> |

Show amounts as Hesabe reports them. Do not compute them on the device.

### Let the customer pay again after a failed payment

`PaymentFailed` means Hesabe recorded the attempt and nothing was charged. The session is
spent, so "Try again" asks your server for a new one and presents it. This is how the
example starts every payment, and how it starts one again:

```dart
Future<void> _start(PaymentFlow flow) async {
  setState(() => _busy = _Paying(flow));
  final Order order;
  try {
    // "Add a card" is a session with amount 0.000: the sheet shows the card
    // form and saves the card.
    order = flow is AddCardFlow
        ? await _server.createCardSession()
        : await _server.createSession(
            quantity: _quantity,
            saveCard: _offersCardSaving,
          );
  } on MerchantServerError catch (error) {
    if (!mounted) return;
    setState(() => _busy = null);
    _showFailure(
      title: 'Could not start the payment',
      message: error.description,
      retry: () => _start(flow),
    );
    return;
  }
  if (!mounted) return;
  final result = await _sheet.present(
    order.session,
    methods: flow.methods,
    from: context,
  );
  if (!mounted) return;
  setState(() => _busy = null);
  _show(PaymentRecord.result(result, flow: flow, order: order));
}
```

`_server` stands in for your server in the example. The spinner stays on the button from
the tap until the payment has a result, so a payment cannot be started twice.

### Check a payment that is pending or unconfirmed

`PaymentPending` and `PaymentUnconfirmed` mean the customer may have been charged. Do not
offer to pay again. Offer "Check status again", which asks Hesabe by the session token.
This is the example's check:

```dart
final result = await HesabeClient(
  environment: Config.environment,
).settle(token: token, afterReturn: false);
switch (result) {
  case PaymentPending() || PaymentUnconfirmed():
    break; // still open: `recoverPayments()` asks again at the next launch
  case PaymentPaid() ||
      PaymentCardSaved() ||
      PaymentFailed() ||
      PaymentCanceled() ||
      PaymentNotStarted():
    await HesabePendingPayments.resolve(token);
}
```

`HesabePendingPayments.resolve` forgets a payment whose outcome is now known, so the next
launch does not report it again. Then have your server confirm it, as in Step 6. Your
server is also where a payment that stays unconfirmed is settled, from the webhook or a
later lookup.

### Settle payments the app never saw finish

A customer can pay in a banking app and never come back, and the system can close the
app during 3-D Secure. The SDK writes each session token down before the payment page
opens. Call this once at launch:

```dart
final settled = await HesabeClient(environment: HesabeEnvironment.sandbox)
    .recoverPayments();
```

It returns the payments that have since been paid, saved or failed, each once. Show them
as results and have your server confirm them. `HesabePendingPayments.all()` lists the
payments still waiting. `recoverPayments()` drops those older than a week first, with
`HesabePendingPayments.prune()`.

### Show Arabic, or your own wording

The few words the SDK shows itself are in `HesabeStrings`. `HesabeStrings.automatic`, the
default, is Arabic when the device's first language is Arabic and English otherwise, and
Hesabe's card form is asked for the same language. `HesabeStrings.english` and
`HesabeStrings.arabic` fix the language whatever the device says. Strings whose language
code starts with `ar` lay the sheet out right to left. To change a text, start from a
language and replace it:

```dart
final strings = HesabeStrings.english.copyWith(
  paid: 'Thank you. Your order is on its way.',
);

final sheet = HesabeCheckoutSheet(
  configuration: configuration,
  strings: strings,
);
```

`HesabeApplePayButton` takes the same `strings` argument.

### Show Hesabe's logos in your own screens

The method list draws Hesabe's own logo for each method on a white badge, so it reads the
same in light and dark mode. Your own buttons and rows can use the same badge, as a
widget:

```dart
const HesabeMethodLogo(PaymentMethod.knet)
```

The badge is `HesabeLogos.badgeSize`, 46 by 30 logical pixels, and it keeps that room
while the logo is fetched. `HesabeLogos.prefetch` starts fetching before a list shows
them:

```dart
HesabeLogos.prefetch(const [PaymentMethod.knet, PaymentMethod.card], context);
```

The logos are fetched once from Hesabe's assets bucket,
`hesabe-assets-ir.s3.eu-west-1.amazonaws.com`, by payment type id. A method Hesabe has no
logo for shows its name alone. Where an app or a network allows only named hosts, allow
that host too.

### Draw every screen yourself

`package:hesabe/hesabe.dart` has no widgets. It reads a session, builds the page
addresses and asks Hesabe for the outcome:

```dart
import 'package:hesabe/hesabe.dart';

final client = HesabeClient(environment: HesabeEnvironment.sandbox);
final details = await client.details(session); // token, amount, enabled methods
final methods = details.offered(
  from: [PaymentMethod.knet, PaymentMethod.card],
);
final page = client.paymentURL(session, method: PaymentMethod.knet);

// Load `page` in your own web view. When it navigates to one of your return URLs:
final result = await client.settle(token: details.token, afterReturn: true);
```

`details.amount` is a `String` with three decimals, `1.000`: Dart has no decimal type,
and money is not held in a `double`. `details.usesCardForm(method)` says whether a card
opens in Hesabe's card form, whose address is `client.cardFormURL(session)`.
`client.transactions(token: token)` returns every attempt Hesabe recorded for a session.
`HesabeClient` also takes an `httpClient`, a `Client` of `package:http`: it then sends its
requests through it, and you close it.

The checkout sheet does a number of things around that web view which your own screen
then has to do: [How it works](HOW-IT-WORKS.md#what-the-web-view-has-to-do) lists them.
Keep `details.token` until the payment is settled. `recoverPayments()` covers only the
payments the SDK's own sheet and button started.

## Test on the sandbox

| Method | Test card | Expiry | Code | Result |
|---|---|---|---|---|
| KNET | `8888880000000001` | `09/30` | PIN `1234` | Paid |
| Visa or Mastercard | `5123450000000008` | `01/39` | `100` | Paid |

As run through the example on 3 December 2026:

- KNET's sandbox page asks for the card, then shows a Confirm step. The Cancel button on
  KNET's own page ends the payment as `PaymentFailed`. Cancel in the sheet's bar, with no
  attempt made, ends it as `PaymentCanceled`.
- After the card form's pay button the sandbox shows a 3-D Secure emulator page with an
  "Authentication Result" list. "(Y) Authentication/Account Verification Successful" is
  selected: Submit pays the card. With "(N) Not Authenticated" the form comes back with
  "Authentication failed. Please try again or use a different card.", and Cancel then
  returns `PaymentFailed`.
- The card form refuses a card the customer has already saved. Remove the saved card
  before you save the test card again.

From the Hesabe iOS SDK's runs in November 2026, not repeated with this SDK:

- A sandbox session is paid on `sandbox.hesabe.com` only, and a production session on
  `api.hesabe.com` only.
- Apple Pay is tested on production. See
  [Add the Apple Pay button](#add-the-apple-pay-button).

## Go live

1. Your server creates sessions on `https://api.hesabe.com` with your production keys.
2. The app's configuration says `environment: HesabeEnvironment.production`.
3. `returnURLs` in the app match the `responseUrl` and `failureUrl` your server sends.
4. Your server confirms every payment before it releases the order.
5. No merchant key is in the app. The example's `sandbox_merchant_server.dart` is not in
   it either.
6. For Apple Pay: the button page is live on the registered domain, and
   `applePayPageURL` points at it.
7. The Android manifest in `android/app/src/main` has the `INTERNET` permission.
8. `clearsWebData` is `false` if your app signs customers in through a web view.
9. The SDK keeps the tokens of payments in flight with `shared_preferences`, which is
   `UserDefaults` on iOS. The plugin declares `NSPrivacyAccessedAPICategoryUserDefaults`
   in its own privacy manifest (`shared_preferences_foundation` 2.6.2).

## Run the example

The example is this guide as a complete app: one product, a quantity, the checkout sheet
four ways, saved cards, a result screen for every payment, a payment history, and the
Apple Pay button on iOS. Start it from the `example` folder, with an Android emulator, an
iOS simulator or a device connected:

```sh
cd example
flutter run
```

There is nothing else to install or start.

| File | What it holds |
|---|---|
| `lib/config.dart` | The one file to edit: the environment, the return URL, the Apple Pay page, the price. |
| `lib/sandbox_merchant_server.dart` | The stand-in for your server, with Hesabe's published sandbox keys. |
| `lib/main.dart` | The app. In a debug build on Android it turns web view debugging on. |
| `lib/checkout_view.dart` | The home screen: the order, every way of paying, the saved cards. |
| `lib/pay_button.dart` | A row that starts a payment and shows a spinner from the tap. |
| `lib/saved_cards_section.dart` | Paying with a saved card, adding one, removing one. |
| `lib/payment_record.dart` | One payment as the example keeps it, and the payment history. |
| `lib/result_view.dart` | The result screen. |
| `lib/history_view.dart` | Every result the example has shown. |

An example that runs by itself has no server to keep the keys on. One file,
[`sandbox_merchant_server.dart`](../example/lib/sandbox_merchant_server.dart), does a
server's work inside the app with Hesabe's published sandbox keys. It is fixed to the
sandbox and is not part of the SDK: it encrypts with `pointycastle`, a dependency of the
example only, and the SDK has no encryption. Do not ship it and do not copy it into an
app: anything compiled into an app can be read out of it. Each of its methods is one
endpoint of the server you build:

| The app calls | It sends | Your server answers |
|---|---|---|
| `POST /payments/session` | `{"quantity": 2, "saveCard": false}` | `{"data": "9e5a960d...", "token": "842217...", "reference": "ORDER-1001", "amount": "0.500"}` |
| `POST /payments/confirm` | `{"token": "842217..."}` | `{"paid": true, "status": "SUCCESSFUL", "transaction": {...}}` |
| `POST /cards/session` | `{}` | The same answer as `/payments/session`, with amount `"0.000"`. |
| `GET /cards` | | `{"cards": [...]}`, Hesabe's list unchanged. |
| `POST /cards/charge` | `{"cardId": 2001, "quantity": 2}` | `{"paid": true, "status": "CAPTURED", "amount": "0.500", "reference": "ORDER-1002"}` |
| `POST /cards/remove` | `{"cardId": 2001}` | `{"removed": true}` |

The paths are yours to name. Your server takes the customer from its own login, never
from a value the app sends. The stand-in's own order references start with `FLT-`.

## If something goes wrong

- `PaymentNotStarted` with a `HesabeRejectedError`: Hesabe refused the session, and the
  message is Hesabe's own. "Invalid encrypted data format" is a string that is not
  `response.data`. "Checkout session not found or already processed" is a session that
  was already paid.
- `PaymentNotStarted` with a `HesabeConfigurationError`, "none of the requested payment
  methods is enabled for this session": the methods you passed are not enabled on the
  account. Ask Hesabe to enable them. On Android the Apple Pay types never count.
- `PaymentNotStarted` with a `HesabeConfigurationError`, "a checkout is already on
  screen": `present` was called while a sheet was up. One checkout runs at a time.
- `PaymentNotStarted` with a `HesabeConfigurationError`, "the context has no Navigator
  above it": the `BuildContext` given as `from` is not under a `Navigator`.
- The sheet stays on your own return page: `returnURLs` does not match the `responseUrl`
  your server sent.
- `PaymentNotStarted` with a `HesabeRejectedError`, "the payment page answered HTTP 403":
  Hesabe refused to serve the card form, which it does to a desktop user agent. A screen
  you draw yourself has to ask for the mobile page.
- An Android release build reaches no server, yours included, and the debug build does:
  the manifest in `android/app/src/main` has no `INTERNET` permission.
- The card form says "Authentication failed. Please try again or use a different card.":
  3-D Secure refused the card. The form stays open for another card. If the customer
  taps Cancel, the sheet returns `PaymentFailed`.
- The card form has no "save" checkbox: the session has no `customer_id`, or `saveCard`
  is not `true`.
- The card form says "This card is already saved": charge the saved card from your server.
- Your server gets "Too Many Attempts": the saved-card calls allow 30 a minute.
- `PaymentUnconfirmed` with a `HesabeNoTransactionError` after the customer returned:
  Hesabe had not recorded the payment within ten seconds. Look it up from your server.
- A web view elsewhere in your app is signed out by a payment: the sheet cleared the
  store the web views share, before the payment page opened and when the payment ended.
  Set `clearsWebData: false`.
- The Apple Pay button shows "Try again": the message beside it says why. The usual
  causes are a missing `applePayPageURL` and an Apple Pay type that is not enabled.
- The Apple Pay sheet shows "Payment Not Completed" without asking to confirm: the domain
  is not registered for that payment type, or it was verified before the association file
  was live.
- The Apple Pay button's place is empty on Android: the button is drawn on iOS only.
- KNET opens and nothing happens after the bank app: the bank app did not return. The
  payment is settled at the next launch by `recoverPayments()`.
- The method list shows names without logos: the app or the network blocks
  `hesabe-assets-ir.s3.eu-west-1.amazonaws.com`.
