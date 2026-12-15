# Hesabe Flutter SDK: KNET, cards, saved cards and Apple Pay with no keys in the app

The SDK takes one payment session from your server and does the rest, on Android and on
iOS: it shows the payment, follows the customer through KNET, 3-D Secure or Apple Pay,
asks Hesabe how the payment ended, and returns that to your app. Cards are entered in
Hesabe's embedded card form inside the app, which can also save the card for your server
to charge later. The Apple Pay button is for iOS.

Your merchant keys stay on your server. The app holds the session's `data` string, which
opens one payment and cannot create another. The SDK does no encryption.

`lib/` is the Dart package. [`example/`](example) is a complete app that runs against the
sandbox from `flutter run` with nothing else to start: one file in it stands in for your
server. [`hosting/apple-pay.html`](hosting/apple-pay.html) is the page behind the Apple
Pay button, the one file that is hosted.

[`docs/INTEGRATION.md`](docs/INTEGRATION.md) is the integration guide, with every use
case and its code. [`docs/HOW-IT-WORKS.md`](docs/HOW-IT-WORKS.md) explains what happens
at each step of a payment.

The SDK is a port of the
[Hesabe iOS SDK](https://github.com/hesabe-tech-team/api2-kit-swift-ios): the same
keyless design, the same public names and the same results.

Status, December 2026:

- The SDK supports Flutter 3.35.3 and later. Unit tests: 63, of which 26 are the iOS
  SDK's tests ported with the same fixtures. They run on every push in GitHub Actions on
  Flutter 3.35.3 and on Flutter 3.50.1, with `flutter analyze` for the SDK and the
  example.
- The example is the app Flutter 3.35.3 builds. GitHub Actions builds it for Android and
  for the iOS simulator with Flutter 3.35.3, and with Flutter 3.50.1 after creating its
  `android/` and `ios/` folders again, as
  [the example's README](example/README.md#the-flutter-version) describes.
- Run through the example on an Android emulator (Android 16, web view 133) against
  Hesabe's sandbox on 9 December 2026, from a build of commit `17e090c` with Flutter
  3.35.3, the last commit that changes what the code does: KNET paid, canceled and
  failed; a card paid in the card form through 3-D Secure, and a card failed; the method
  list; the Indirect Method page; a card saved with and without a charge, charged and
  removed; a payment settled at the next launch; KNET paid through a release build.
- American Express, on the same build and emulator on 14 December 2026, the day after
  Hesabe turned it on for the sandbox account: paid in the card form, paid from the
  method list, and a test card the gateway declines.
- Run on 4 December from a build of commit `227b146` with Flutter 3.50.1: KNET paid and
  canceled, a card paid in the card form, the Indirect Method page, and a card saved,
  charged and removed.
- Run through the example on an iPhone simulator (iOS 26.2) in GitHub Actions against
  the sandbox, on 9 December 2026 from a build of commit `17e090c` with Flutter 3.35.3
  and on 4 December from a build of commit `227b146` with Flutter 3.50.1: KNET paid and
  canceled, a card paid in the card form through 3-D Secure, and the method list. On
  each build every one of them passed in at least one run. In four of the runs one
  test did not finish: WebKit's processes on the simulator started late or stopped
  responding, or the test's typing missed a field.
- [What has been run](docs/HOW-IT-WORKS.md#what-has-been-run) lists each run and its
  result.
- Not run: an Android version other than 16 or an iOS version other than 26.2; a phone
  or a tablet in the hand, on either platform; the Apple Pay button; an iPad; saved cards
  and American Express on iOS; a production account; a hand-off to a banking app; a
  Flutter version between 3.35.3 and 3.50.1.

## What you need before starting

1. A Hesabe merchant account with its keys from Merchant Panel, Profile, Merchant Keys:
   merchant code, access code, secret key (32 characters), IV key (16 characters). They go
   on your server, never in the app.
2. A server endpoint that calls Hesabe's Checkout API. Step 1 describes it.
3. For cards in the embedded form and for saved cards: the Direct Method enabled on your
   account (email support@hesabe.com).
4. For the Apple Pay button, on iOS: Apple Pay enabled on your account (email
   support@hesabe.com), and a domain of yours that Hesabe has registered with Apple (email
   itsupport@hesabe.com), where you host
   [`hosting/apple-pay.html`](hosting/apple-pay.html).
5. Flutter 3.35.3 or later. The example builds for Android 7.0 (API 24) and later and for
   iOS 13 and later. Payments were run on Android 16 and on iOS 26.2 only.

## Step 1. Create the session on your server

Your server sends the usual Checkout API request, encrypted with your keys, to
`POST https://api.hesabe.com/checkout` (`https://sandbox.hesabe.com/checkout` for the
sandbox). This is the payload before encryption:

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

- `paymentType` is `0`. The app chooses the method, so one session serves every method.
- `responseUrl` and `failureUrl` are the same two URLs for every payment. Nothing has to
  exist at them: the SDK ends the payment when Hesabe navigates to either, and the page
  behind them is never shown.
- `amount` is a string with exactly three decimals.

Hesabe answers with a `token` and `response.data`. Return `response.data` to the app. It
is a hex string of about 190 characters.

The endpoint your app calls is yours to shape. The app says what was ordered, never what
it costs, and gets the session back. This is the one the example is written against:

```http
POST /payments/session
{"quantity": 2}

200 OK
{"data": "9e5a960d...", "token": "842217...", "reference": "ORDER-1001", "amount": "0.500"}
```

`data` is all the SDK takes. `token` is what your server looks the payment up by
afterwards, and `reference` and `amount` name the payment in the app.

Check: open `https://sandbox.hesabe.com/payment?data=` followed by that string in a
browser. Hesabe's payment page appears.

## Step 2. Add the package

Add the SDK to your app's `pubspec.yaml`, from Hesabe's repository by its release tag,
and run `flutter pub get`:

```yaml
dependencies:
  hesabe:
    git:
      url: https://github.com/hesabe-tech-team/api2-kit-flutter.git
      ref: v1.2.0
```

The package is pure Dart, with no native code of its own. An Android release build needs
this line in `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

Nothing is added to `Info.plist`. The
[integration guide](docs/INTEGRATION.md#step-1-add-the-sdk) has the steps for each
platform.

Check: `import 'package:hesabe/hesabe_ui.dart';` compiles.

## Step 3. Configure the SDK

```dart
import 'package:hesabe/hesabe_ui.dart';

final configuration = HesabeConfiguration(
  environment: HesabeEnvironment.sandbox,
  returnURLs: ReturnURLs(Uri.parse('https://example.com/hesabe/return')),
  merchantDisplayName: 'Example Store',
);
```

`returnURLs` are the `responseUrl` and `failureUrl` from Step 1. The SDK ends the payment
when Hesabe navigates to either.

## Step 4. Present the checkout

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

`present` is one call from any widget. `from` is a `BuildContext` under your app's
`Navigator`. `HesabeSession(data:)` throws a `HesabeError` when the string is not
`response.data`.

`methods` decides what the customer sees:

| `methods` | The customer sees |
|---|---|
| one method, `[PaymentMethod.knet]` | That method's page directly. |
| `[PaymentMethod.card]` | Hesabe's embedded card form: the card fields and a pay button, with 3-D Secure in the same sheet. |
| several, `[PaymentMethod.knet, PaymentMethod.card, PaymentMethod.amex]` | A list, drawn by the SDK, of those enabled on your account, each with its logo, then the chosen method. |
| none | Hesabe's Indirect Method: its own hosted page, where the customer chooses among every enabled method. |

A payment method is Hesabe's payment type id: `PaymentMethod.knet` is 1,
`PaymentMethod.card` is 2, `PaymentMethod.amex` is 7. Any other id works as
`PaymentMethod(18)`. Google Pay, type 16, is not part of the SDK: the method list never
offers it. On Android the list never offers the Apple Pay types, 9 to 14, either.

Hesabe has one card type per card gateway: 2 is Visa and Mastercard through MPGS, and 5
is the same cards through CyberSource. Which one an account has is Hesabe's setting, so
`PaymentMethod.card` means Visa and Mastercard on either. On an account with 5 and not 2,
the sheet offers 5 for it. `PaymentMethod.amex`, type 7, stands for type 8 the same way.

The logos are Hesabe's own, fetched from Hesabe's assets bucket by payment type id
(`PaymentMethod.logoURL`) and drawn on a white badge. For your own buttons and rows,
`HesabeMethodLogo(PaymentMethod.knet)` is the same badge as a widget. A method Hesabe has
no logo for shows its name alone.

The sheet is on screen as soon as you call it: a full-screen page that rises from the
bottom over the whole app. It shows a loader while it reads the session, while the
payment page opens ("Connecting to KNET…", "Opening secure card form…") and while it asks
Hesabe how the payment ended, so a tap is always answered. A lost connection while the
session is read is reported in the sheet with a "Try again" button. The texts are in
`HesabeStrings`, in English and Arabic.

The SDK draws the sheet with `package:flutter/widgets.dart` alone, with no Material and
no Cupertino widgets, so it fits an app on any design system.

The card form is Hesabe's page at `pay/webview`, shown in the sheet under its title bar.
The card number is typed into Hesabe's page and sent by it to Hesabe: it never passes
through your app's code or your server. The sheet shows the form for a card on every
account with the Direct Method. American Express opens Hesabe's payment page until the
form lists it for the account, and so does every card on an account without the Direct
Method.

Check: on the sandbox, pay with KNET test card `8888880000000001`, expiry `09/30`, PIN
`1234`. The sheet shows "Payment complete" and returns `PaymentPaid`. Then pay with
`[PaymentMethod.card]` and test card `5123450000000008`, expiry `01/39`, security code
`100`. The sandbox shows a 3-D Secure emulator page: tap Submit. The card is paid in the
form and the sheet returns `PaymentPaid`.

### The seven results

`PaymentResult` is a sealed class with seven subclasses, so a `switch` over them is
exhaustive.

| Result | Meaning | What the app does |
|---|---|---|
| `PaymentPaid` | Hesabe confirms the payment. | Show the receipt. |
| `PaymentCardSaved` | Hesabe stored the card and charged nothing. See Step 6. | Reload the saved cards. |
| `PaymentFailed` | Hesabe recorded the attempt and it did not go through. | Offer to pay again with a new session. |
| `PaymentPending` | Hesabe has the payment and has not settled it. | Do not charge again. Check later. |
| `PaymentCanceled` | The customer closed the payment and Hesabe has no transaction. | Nothing was charged. |
| `PaymentUnconfirmed` | The flow ended and the SDK could not learn how: Hesabe could not be asked, or it had no transaction after a return or after a page that failed mid-payment. | The customer may have been charged. Check from your server. |
| `PaymentNotStarted` | The session was refused, or the first page never loaded. | Nothing was charged. Create a new session. |

`PaymentPaid`, `PaymentCardSaved`, `PaymentFailed` and `PaymentPending` carry Hesabe's
record of the payment as a `HesabeTransaction`: the status, amount, order reference,
payment and transaction ids, track id, terminal, authorisation code and Hesabe's own
date. Its `rawJSON` is the whole record for a developer to read. It includes the
customer's name, email and mobile number, so keep it out of logs.

## Step 5. Add the Apple Pay button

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

Give the configuration from Step 3 the address of the hosted button page:

```dart
final configuration = HesabeConfiguration(
  environment: HesabeEnvironment.production,
  returnURLs: ReturnURLs(Uri.parse('https://example.com/hesabe/return')),
  merchantDisplayName: 'Example Store',
  applePayPageURL: Uri.parse('https://example.com/apple-pay.html'),
);
```

- The button is for iOS. On Android it takes its room and draws nothing, so build it on
  iOS only, as the example does.
- `method` is the Apple Pay payment type on your account: `11` KNET debit, `13` KNET
  international, `9` MPGS.
- `type` is the wording (`plain`, `buy`, `checkout`, `book`, `subscribe`, `donate`,
  `order`). `style` is `automatic`, `black`, `white` or `whiteOutline`.
- Closing the Apple Pay sheet is not a result. The button stays ready.
- `onProcessing` is called when the customer has authorised the payment and Hesabe is
  taking it. Keep the customer from changing the order until `onResult` follows, as the
  example does. The result is reported even when the button was removed in between.
- Apple Pay is tested on production with a small amount: Apple Pay test cards do not work
  on Hesabe's sandbox at the time of writing (Hesabe, November 2026).

### Why the button is a web view

Apple Pay through Hesabe starts from a web page on a domain registered with Apple, and
WebKit refuses to start it from a page inside the app. So the button is WebKit's own
Apple Pay button, drawn by [`hosting/apple-pay.html`](hosting/apple-pay.html) in a web
view the size of the button. The page is the same file for every payment and holds no
keys. The payment's settings travel in the URL fragment, which browsers never send to a
server.

You host the page, on the domain Hesabe registered with Apple for your account. Each
Apple Pay payment type has its own registration: in the iOS SDK's runs on a production
account in November 2026 the same domain was accepted for type `11` and refused for type
`13`.

The page is the same file as in the Hesabe iOS SDK, so a domain that already serves it
needs nothing new. The button of this SDK has not been run on a device.

## Step 6. Save cards and charge them later

Saved cards belong to a Hesabe customer, and every call that touches them needs your
keys, so they are your server's. The app shows the card form and the list.

| What happens | Who does it | Hesabe call |
|---|---|---|
| Create the customer, once per user | Your server | `POST api/direct-payment/customer` |
| Offer to save the card during a payment | Your server, in the session | `POST checkout` with `saveCard` and `customer_id` |
| Save a card without a charge | Your server, in the session | `POST checkout` with amount `0.000`, `saveCard` and `customer_id` |
| Enter the card | The SDK | Hesabe's card form |
| List the customer's cards | Your server | `GET api/direct-payment/cards` |
| Pay with a saved card | Your server | `POST api/direct-payment/charge-card` |
| Remove a card | Your server | `DELETE api/direct-payment/cards/{cardId}` |

### On your server

A session that offers to save the card carries the customer. These three fields join the
payload from Step 1, and `version` becomes `"3.0"`:

```json
{
  "saveCard": true,
  "customer_id": 4026,
  "version": "3.0"
}
```

The card form then shows "I agree that my card details will be securely saved". With
amount `"0.000"` the form's button reads "Save Card", nothing is charged, and the SDK
returns `PaymentCardSaved`.

[`sandbox_merchant_server.dart`](example/lib/sandbox_merchant_server.dart) in the example
makes each of these calls, in the place of your server. This is its saved-card charge:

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
The answer to your server is the result, `CAPTURED` when paid.

### In the app

Add a card with the same sheet. The session decides what the sheet shows:

```dart
final session = HesabeSession(data: zeroAmountSessionFromYourServer);
final result = await sheet.present(session, from: context);
if (result is PaymentCardSaved) reloadSavedCards();
```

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

To pay with a saved card, the app sends its `id` to your server, and your server charges
it. The card form does not list saved cards in an app, and it refuses a card the customer
has already saved: "This card is already saved. Please use your saved card to proceed."

Check: on the sandbox, add card `5123450000000008`. The sheet shows "Card saved", your
server's list has one card, and a charge of `0.250` on it answers `CAPTURED`.

## Step 7. Settle payments the app never saw finish

A customer can pay in a banking app and never come back, and the system can close the
app during 3-D Secure. The SDK writes each session token down before the payment page
opens. Call this once at launch:

```dart
final settled = await HesabeClient(environment: HesabeEnvironment.sandbox)
    .recoverPayments();
```

It returns the payments that have since been paid, saved or failed.

## Run the example

The example is the integration above as a complete app: one product, a quantity, the
checkout sheet four ways, saved cards, and the Apple Pay button on iOS. Start it from the
`example` folder, with an Android emulator, an iOS simulator or a device connected:

```sh
cd example
flutter run
```

There is nothing else to install or start.

### The keys in the example are for the sandbox only

An example that runs by itself has no server to keep the keys on, so
[`sandbox_merchant_server.dart`](example/lib/sandbox_merchant_server.dart) does a
server's work inside the app: it holds Hesabe's published sandbox keys, encrypts with
them and calls `https://sandbox.hesabe.com`. It is fixed to the sandbox and it is not
part of the SDK. `lib/` holds no keys and no encryption: the file encrypts with
`pointycastle`, a dependency of the example only.

Do not ship that file and do not copy it into an app. Anything compiled into an app can
be read out of it, so keys in an app are keys anyone can use: to create sessions for any
amount, to read your transactions and to charge your customers' saved cards. In a live
app the merchant keys and that code are on your server, and each of the file's methods
is one endpoint the app calls over HTTPS:

| The app calls | It sends | Your server answers |
|---|---|---|
| `POST /payments/session` | `{"quantity": 2, "saveCard": false}` | `{"data": "9e5a960d...", "token": "842217...", "reference": "ORDER-1001", "amount": "0.500"}` |
| `POST /payments/confirm` | `{"token": "842217..."}` | `{"paid": true, "status": "SUCCESSFUL", "transaction": {...}}` |
| `POST /cards/session` | `{}` | The same answer as `/payments/session`, with amount `"0.000"`. |
| `GET /cards` | | `{"cards": [...]}`, Hesabe's list unchanged. |
| `POST /cards/charge` | `{"cardId": 2001, "quantity": 2}` | `{"paid": true, "status": "CAPTURED", "amount": "0.500", "reference": "ORDER-1002"}` |
| `POST /cards/remove` | `{"cardId": 2001}` | `{"removed": true}` |

The paths are yours to name. Your server takes the customer from its own login, never
from a value the app sends.

### What the example shows

- The stand-in server holds the price. The app sends a quantity and receives a session.
  The stand-in's order references start with `FLT-`.
- A pay button shows a spinner from the tap until the payment has a result, and nothing
  else can be started meanwhile.
- "Indirect Method" opens Hesabe's hosted payment page, where the customer chooses the
  method.
- The pay buttons, the saved cards and the result screen show Hesabe's logo for the
  method, with `HesabeMethodLogo`.
- Every payment ends on a result screen: the status, Hesabe's details of the payment,
  what the SDK reported beside what the server confirmed with Hesabe, and Hesabe's
  answers as JSON with a Copy button. Only the server's answer may release an order.
- A payment that did not go through offers "Try again", which takes a new session. A
  pending or unconfirmed one offers "Check status again".
- "Payment history" keeps the last 50 results on the device and reopens any of them.
- "Offer to save the card" puts the example's customer on the session. "Add a card" saves
  one without a charge. Tapping a saved card asks "Pay KWD 0.250 with Mastercard ••••
  0008?", then the server charges it. Edit shows a Remove button on every card, which
  removes it after a confirmation. The example creates one Hesabe customer and remembers
  it on the device.
- A payment the app never saw finish is settled at the next launch and opens as a
  result.
- The Apple Pay button shows on iOS once `applePayPage` is set. On Android the example
  leaves it out.
- What the app is told is in `example/lib/config.dart`: the return URL, the Apple Pay
  page and the price it shows.
- In a debug build on Android the example turns web view debugging on, in
  `example/lib/main.dart`, so the payment pages can be inspected from a desktop browser.

## How the SDK works

| File | What it does |
|---|---|
| `lib/src/hesabe_session.dart` | Holds the session's `data`. Unwraps an embedded session. |
| `lib/src/hesabe_client.dart` | The keyless calls: session details, payment page and card form addresses, outcome. |
| `lib/src/hesabe_transaction.dart` | A payment as Hesabe recorded it, and the seven results. |
| `lib/src/ui/hesabe_checkout_sheet.dart` | Reads the session, shows the method list, the card form or the page, settles the result. |
| `lib/src/ui/hesabe_logos.dart` | Hesabe's logo for each method, fetched once and drawn on a badge, for the method list and for your own screens. |
| `lib/src/ui/payment_web_view.dart` | Hesabe's page or card form in a web view: bank app hand-off, return detection, clearing what the page stored. |
| `lib/src/ui/status_view.dart` | What the sheet shows between pages: a loader with a line of text, the settled result, a failure with "Try again". |
| `lib/src/hesabe_saved_card.dart` | One saved card as Hesabe lists it, for your server to pass through. |
| `lib/src/ui/hesabe_apple_pay_button.dart` | The Apple Pay button and its loading, processing and retry states. |
| `lib/src/hesabe_pending_payments.dart` | The tokens of payments in flight, kept across launches. |

An app imports one of two libraries: `package:hesabe/hesabe_ui.dart` for the sheet, the
logos and the Apple Pay button, or `package:hesabe/hesabe.dart` for the same calls and
results with no widgets.

The Hesabe calls, as run on the sandbox in December 2026:

| Call | Answer |
|---|---|
| `GET api/checkout-details?data=<data>` | The session's token, amount, currency and enabled payment types. |
| `GET payment?data=<data>` | Hesabe's page with every method. |
| `GET payment?data=<data>&paymentType=1` | A redirect straight to KNET. |
| `GET pay/webview?data=<data>&locale=en` | The embedded card form. HTTP 403 to a desktop user agent. |
| `GET api/transaction/enquire/<token>` | The transaction once one exists, "not found" before. `SUCCESSFUL` when paid, `FAILED` when it did not go through, `AUTHORIZED` with amount `0.000` for a saved card. |

### Things that matter

- The result comes from `api/transaction/enquire`, never from the redirect. Reaching
  `responseUrl` proves nothing, and the Apple Pay sheet says "Done" before Hesabe answers.
- The result is for the screen. Release the order from your server, which asks Hesabe's
  Transaction Enquiry itself or acts on the webhook by looking the payment up.
- A session is single use. After any result except `PaymentNotStarted`, the next attempt
  needs a new session.
- Send `response.data` to the app, not `token`. The payment page does not open with the
  token.
- Hesabe answers a card form request that carries a desktop user agent with HTTP 403. An
  iPad web view asks for desktop pages by default, so on a tablet-sized iOS display the
  SDK gives the web view the user agent an iPad sends for mobile pages. That has not been
  run on an iPad. An Android web view needs no change.
- The card form works with the plain session from Step 1. `channel` and `paymentType` 2
  are not needed for it.
- The card gateway behind the form is Hesabe's setting, and it can change: the iOS SDK's
  runs saw the sandbox's form on MPGS on 17 November 2026 and on CyberSource on 26
  November, and on 3 December it was on MPGS. The SDK reads it from the session, so pass
  `PaymentMethod.card` and build nothing on the gateway's id.
- A saved-card charge is one request with no page. Your server sends it once and never
  retries it: Hesabe has no idempotency keys.
- The SDK injects no script into its web views. WebKit turns Apple Pay off in a web view
  the app has injected script into.
- An app's web views share one store of cookies, cache and local storage, on Android and
  on iOS. The sheet clears it before a payment page opens and when the payment ends,
  which also clears what your app's other web views stored. An app that signs customers
  in through a web view sets `clearsWebData: false` in `HesabeConfiguration`.
  [How it works](docs/HOW-IT-WORKS.md#what-the-clearing-removes) lists what the clearing
  removes on each platform and what it leaves.
- Amounts are shown as Hesabe reports them, never computed on the device.
- The logos come from `hesabe-assets-ir.s3.eu-west-1.amazonaws.com`, a host other than
  the gateway. Where an app or a network allows only named hosts, the list shows the
  names alone until that host is allowed.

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
- KNET opens and nothing happens after the bank app: the bank app did not return. The
  payment is settled by Step 7 at the next launch.

## Licence

MIT
