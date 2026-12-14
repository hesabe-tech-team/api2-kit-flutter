# Hesabe Flutter SDK: how it works

The SDK takes one payment session from your server and does the rest on the device, on
Android and on iOS: it shows the payment, follows the customer through KNET, 3-D Secure
or Apple Pay, asks Hesabe how the payment ended, and returns that to your app.

This page explains what happens at each step and why it is built that way. The
[integration guide](INTEGRATION.md) has the steps and the code.

## A session, not a key

Hesabe's APIs are called with a merchant's access code, secret key and IV key. Anything
compiled into an app can be read out of it, so keys in an app are keys anyone can use: to
create sessions for any amount, to read the merchant's transactions and to charge its
customers' saved cards.

So the SDK is built on a session. Your server creates it with the Checkout API and sends
the app one string, `response.data`. That string opens one payment and cannot create
another.

| | Your server | The app and the SDK | Hesabe |
|---|---|---|---|
| Merchant keys | Holds them. | Never sees them. | Issued them. |
| The price | Computes it. | Sends what was ordered, never what it costs. | Charges what the session says. |
| The session's `data` | Receives it from Hesabe. | Holds it for one payment. | Created it. |
| The session's `token` | Stores it with the order. | Reads it from the session, to ask for the outcome. | Records the payment under it. |
| The card number | Never sees it. | Never sees it: it is typed into Hesabe's page. | Receives it. |
| The result | Confirms it with its keys before releasing the order. | Shows it to the customer. | Is the source of it. |

The SDK contains no encryption. Everything it sends to Hesabe is the session's `data`
or the session's token.

## A payment, step by step

```text
Customer        App and SDK                Your server              Hesabe
   |  taps Pay      |                           |                      |
   |--------------->|  POST /payments/session   |                      |
   |                |-------------------------->|  POST /checkout      |
   |                |                           |--------------------->|
   |                |                           |  token, data         |
   |                |  data                     |<---------------------|
   |                |<--------------------------|                      |
   |                |  GET api/checkout-details?data=                  |
   |                |------------------------------------------------->|
   |                |  token, amount, enabled methods                  |
   |                |<-------------------------------------------------|
   |  method list   |                           |                      |
   |<---------------|                           |                      |
   |  chooses KNET  |  GET payment?data=&paymentType=1                 |
   |--------------->|------------------------------------------------->|
   |  KNET's page, in the sheet                                        |
   |<------------------------------------------------------------------|
   |  pays          |                           |                      |
   |------------------------------------------------------------------>|
   |                |  navigation to responseUrl, caught by the SDK    |
   |                |<-------------------------------------------------|
   |                |  GET api/transaction/enquire/<token>             |
   |                |------------------------------------------------->|
   |                |  SUCCESSFUL                                      |
   |                |<-------------------------------------------------|
   |  "Payment      |  POST /payments/confirm   |                      |
   |   complete"    |-------------------------->|  GET api/transaction/<token>
   |<---------------|                           |--------------------->|
   |                |  paid                     |  SUCCESSFUL          |
   |  receipt       |<--------------------------|<---------------------|
   |<---------------|                           |                      |
```

1. The app asks your server for a session. It sends what was ordered.
2. Your server computes the amount, calls `POST /checkout` with `paymentType` `0`, stores
   the `token` with the order and returns `response.data` to the app.
3. The app presents the checkout sheet with the session. The sheet is on screen at once,
   with a loader.
4. The SDK reads the session with `GET api/checkout-details?data=<data>`. Hesabe answers
   with the session's token, amount, currency and the payment types enabled for it.
5. The SDK writes the token down on the device, then opens the payment in a web view
   inside the sheet.
6. The customer pays on Hesabe's, KNET's or the bank's page.
7. Hesabe navigates to the session's `responseUrl` or `failureUrl`. The SDK ends the flow
   at that navigation, shows nothing of the page behind it, and covers the web view with
   "Confirming your payment…".
8. The SDK asks Hesabe how the payment ended, with
   `GET api/transaction/enquire/<token>`, and returns the result to the app.
9. The app shows the result. Your server confirms it with its own keys before it
   releases the order.

Steps 4 and 8 need no key. The session's `data` and token are enough for them and for
nothing else.

## What the checkout sheet shows

| The method list | Opening the method | KNET's page | Hesabe's card form |
|---|---|---|---|
| <img src="images/method-list.png" width="180" alt="The method list"> | <img src="images/sheet-connecting.png" width="180" alt="Connecting to KNET"> | <img src="images/knet-page.png" width="180" alt="KNET's page in the sheet"> | <img src="images/card-form.png" width="180" alt="Hesabe's card form in the sheet"> |

The screenshots are from an Android emulator.

- The sheet is presented the moment `present` is called. It is a full-screen page that
  rises from the bottom over the whole app, pushed on the app's root `Navigator`. The
  request for the session's details runs while the sheet rises, so the loader costs the
  customer no time.
- A lost connection while the session is read is reported in the sheet with a "Try
  again" button. Reading a session changes nothing at Hesabe, so it is safe to repeat.
  The button appears for a connection error only: a session Hesabe refused stays refused.
- The method list is drawn by the SDK. It shows the methods you asked for that the
  account has, each with Hesabe's logo on a white badge, under the amount.
- The payment page is Hesabe's, in a web view under the sheet's title bar. A loader with
  a line of text ("Connecting to KNET…", "Opening secure card form…") covers it until
  the first page has finished loading.
- When the flow ends the page is covered again, with "Confirming your payment…", while
  Hesabe is asked. The settled outcome then stays on screen for 1.2 seconds before the
  sheet closes: "Payment complete", "Card saved" or "Payment not completed".
- The customer cannot swipe the sheet away. Cancel is the way out, so the end of every
  payment is seen and looked up. On Android, Back does what Cancel does: one lookup, then
  the result.
- The SDK draws the bar, the loader, the list and the outcome with
  `package:flutter/widgets.dart` alone, in plain system colours, light or dark by the
  device setting. It takes nothing from the app's theme, so the sheet looks the same in
  an app on any design system. `brightness` fixes light or dark, and `accentColor`
  colours Cancel and the retry button.
- The words are the Hesabe iOS SDK's, in English and Arabic. Arabic lays the sheet out
  right to left.

## How each method opens

`methods` in `present` decides what the SDK opens. One session, created with
`paymentType` `0`, serves all of them.

| The app passes | The SDK opens | What Hesabe serves |
|---|---|---|
| `[PaymentMethod.knet]` | `GET payment?data=<data>&paymentType=1` | A redirect straight to KNET's page. |
| `[PaymentMethod.card]` | `GET pay/webview?data=<data>&locale=en` | The embedded card form: the card fields and a pay button, with 3-D Secure in the same page. |
| Several methods | The SDK's own list, then the chosen method as above. | |
| No methods | `GET payment?data=<data>` | Hesabe's Indirect Method page, with every method enabled on the account. |
| The Apple Pay button, on iOS | Your hosted button page, with the payment's settings in the URL fragment. | Hesabe's Apple Pay script validates the merchant and takes the payment. |

The list never offers Google Pay, type 16. On Android it never offers the Apple Pay
types, 9 to 14, either.

### Cards and card gateways

Hesabe has one payment type per card gateway: 2 is Visa and Mastercard through MPGS, 5
is the same cards through CyberSource, and 7 and 8 are American Express. Which gateway
an account has is Hesabe's setting, and it can change: the iOS SDK's runs saw the
sandbox's card form on MPGS on 17 November 2026 and on CyberSource on 26 November. On 3
December 2026 the sandbox listed types 2 and 5 together, and the form paid through MPGS.

The SDK reads the gateway from the session and does not ask the app to know it:

- `PaymentMethod.card` is offered as whichever of 2 and 5 the account has.
  `PaymentMethod.amex` stands for 7 and 8 the same way.
- A card opens in the embedded card form when the account has the Direct Method. The
  form uses the account's gateway whichever card type was asked for.
- A card on an account without the Direct Method, and American Express until the form
  lists it for the account, opens Hesabe's payment page for that card type instead.

Hesabe answers a card form request that carries a desktop user agent with HTTP 403: a
Windows browser's, and the Macintosh one an iPad web view sends when it asks for desktop
pages (curl, sandbox, December 2026). An Android web view is served the form on a phone
and on a tablet-sized display.
[What the web view has to do](#what-the-web-view-has-to-do) says how the SDK asks for
the mobile page.

## How the result is decided

The flow in the web view ends in one of three ways: Hesabe navigates to a return URL, the
customer taps Cancel, or the page fails to load. None of them says how the payment ended.
Reaching `responseUrl` proves nothing, and the Apple Pay sheet says "Done" before Hesabe
answers. So in every case the SDK asks Hesabe, with
`GET api/transaction/enquire/<token>`:

| What Hesabe has for the token | After a return | After Cancel | After a page failed to load |
|---|---|---|---|
| An attempt with status `SUCCESSFUL` | `PaymentPaid` | `PaymentPaid` | `PaymentPaid` |
| An attempt with status `AUTHORIZED` and amount `0.000` | `PaymentCardSaved` | `PaymentCardSaved` | `PaymentCardSaved` |
| An attempt with status `FAILED`, `CANCELLED` or `DECLINED` | `PaymentFailed` | `PaymentFailed` | `PaymentFailed` |
| An attempt with any other status | `PaymentPending` | `PaymentPending` | `PaymentPending` |
| No transaction: HTTP 404 "Transaction not found" | `PaymentUnconfirmed`, with a `HesabeNoTransactionError` | `PaymentCanceled` | `PaymentNotStarted` when no page had been shown. `PaymentUnconfirmed`, with a `HesabeNoTransactionError`, when one had. |
| No answer from Hesabe | `PaymentUnconfirmed` | `PaymentUnconfirmed` | `PaymentUnconfirmed` |

- After a return a transaction is expected, so the lookup is repeated for about ten
  seconds while Hesabe records it: five lookups at most, after waits of 0, 1, 2, 3 and 4
  seconds, because Hesabe limits lookups.
- After Cancel there is one lookup. A customer who paid and then tapped Cancel still gets
  `PaymentPaid`.
- When the first page fails to load there is one lookup. No page was shown, so no
  transaction means `PaymentNotStarted`: nothing was paid.
- When a page fails after one has been shown, the customer may have paid on it. The
  payment is looked up as after a return, and no transaction is `PaymentUnconfirmed`, not
  `PaymentNotStarted`. The token stays on the device for `recoverPayments()`.
- A session Hesabe has recorded several attempts for is paid if any of them is.

The statuses were read on the sandbox in December 2026: `SUCCESSFUL` for a paid KNET and
card payment, `FAILED` for a KNET payment the customer canceled on KNET's own page and
for a card that 3-D Secure refused, and `AUTHORIZED` with amount `0.000` for a card saved
without a charge.

### Why your server confirms it

The result the SDK returns is Hesabe's answer, read on the customer's device. A device
can be tampered with, so that answer is for the screen. Your server stored the session's
token when it created the session. It asks Hesabe's Transaction Enquiry API by that
token, with its keys, and releases the order when the record is paid and its amount and
order reference are the order's. A webhook from Hesabe is a prompt for the same lookup.

The example shows both answers on its result screen, "What the SDK reported" beside "What
the server confirmed with Hesabe".

## Payments the app never saw finish

A customer can pay in a banking app and never come back, and the system can close the
app during 3-D Secure. Hesabe has no idempotency keys, so a payment must never be sent
twice to find out.

The SDK writes the session's token to the device with `shared_preferences` before the
payment page opens. It removes the token when Hesabe reports the payment paid, failed or
never attempted. A token that is still there at the next launch is a payment whose end
the app did not see: `HesabeClient.recoverPayments()` asks Hesabe about each and returns
those that have since been paid, saved or failed. Tokens older than a week are dropped.

The token is the only thing the SDK itself writes to the device. The payment pages write
to the web views' store while a payment runs, and
[What the clearing removes](#what-the-clearing-removes) says what the SDK clears of it.
The logos are public images, kept in Flutter's image cache while the app runs.

## Saved cards

A saved card belongs to a Hesabe customer, and every call that creates the customer,
lists the cards, charges one or removes one needs the merchant keys. So those calls are
your server's, and the SDK has none of them.

| What happens | Who does it | Hesabe call |
|---|---|---|
| Create the customer, once per user | Your server | `POST api/direct-payment/customer` |
| Offer to save the card during a payment | Your server, in the session | `POST checkout` with `saveCard` and `customer_id` |
| Save a card without a charge | Your server, in the session | `POST checkout` with amount `0.000`, `saveCard` and `customer_id` |
| Enter the card | The SDK | Hesabe's card form |
| List the customer's cards | Your server | `GET api/direct-payment/cards` |
| Pay with a saved card | Your server | `POST api/direct-payment/charge-card` |
| Remove a card | Your server | `DELETE api/direct-payment/cards/{cardId}` |

The SDK's part is the card form. The session tells it what to show:

- A session with `saveCard` and a customer makes the form show "I agree that my card
  details will be securely saved".
- A session with amount `0.000` and a customer makes the form's button read "Save Card".
  Hesabe authenticates the card, stores it and charges nothing. It records that as
  `AUTHORIZED` with amount `0.000`, which the SDK returns as `PaymentCardSaved`.

A charge on a saved card is one request from your server with no page and no 3-D Secure:
Hesabe authenticated the card when it was saved. The answer is the result, `CAPTURED`
when paid. Your server sends it once and never retries it, because a retry is a second
charge.

## Apple Pay

Apple Pay through Hesabe starts from a web page on a domain that Hesabe has registered
with Apple for the merchant. WebKit starts Apple Pay only on a page fetched over HTTPS
from that domain, so the page cannot ship inside the app.

So `HesabeApplePayButton` is a web view the size of a button, on iOS. It loads
[`hosting/apple-pay.html`](../hosting/apple-pay.html) from your domain, and that page
draws WebKit's own Apple Pay button on a clear background. Around it the SDK draws its
own parts: a stand-in while the page loads, a dimmed press, "Processing" while Hesabe
charges, and "Try again" with the reason when the page cannot start. The stand-in is a
plain tile in the button's colour, since PassKit's artwork is not available to Dart. On
Android the widget takes its room and draws nothing.

1. The SDK reads the session, as the checkout sheet does, and checks that the Apple Pay
   payment type is enabled for it.
2. It loads the hosted page with the payment's settings in the URL fragment: the
   session's `data`, the environment, the payment type and the button's wording and
   colours. Browsers never send the fragment to a server, so the page is the same static
   file for every payment and holds no keys.
3. The page loads Hesabe's Apple Pay script, pinned to a version and checked with an
   integrity hash, and shows the button.
4. The customer taps the button. Hesabe's script opens the Apple Pay sheet and validates
   the merchant with Apple through Hesabe.
5. The customer authorises. The script sends the page to Hesabe with the payment, and
   Hesabe navigates to the session's `responseUrl`.
6. The SDK ends the flow at that navigation and asks Hesabe how the payment ended,
   exactly as the checkout sheet does.

- Closing the Apple Pay sheet sends the page to a cancel address that the SDK also
  stops. The button stays ready for another tap.
- If Hesabe has not come back 45 seconds after the customer authorised, the SDK asks
  Hesabe anyway and reports what it finds.
- A button the app removes from the screen while Hesabe charges still asks Hesabe and
  still calls `onResult`. `onProcessing` tells the app when that stretch begins.
- The SDK reads everything off navigations and injects no script into the page. WebKit
  turns Apple Pay off in a web view the app has injected script into.
- The plugin's switch that keeps a page from zooming is a user script, so the app does
  not keep the button's web view from pinch-zooming. The request for the page has the web
  view's default timeout and cache policy.

The hosted page is the same file as in the Hesabe iOS SDK, byte for byte. The button of
this SDK has not been run on a device.

## What the web view has to do

`PaymentWebView`, in `lib/src/ui/payment_web_view.dart`, is the web view behind the
sheet. It is built on the `webview_flutter` plugin. An app that draws its own screen with
`package:hesabe/hesabe.dart` has to do the same things:

- **Stop the return.** Hesabe returns to `responseUrl` with a server redirect. The SDK
  checks every address the plugin reports for the page and ends the flow at the first
  one that is a return URL, so a slow or missing page on the merchant's site cannot
  strand a customer who has paid. The plugin has no `stopLoading`: when the flow ends the
  SDK loads `about:blank`, which abandons the navigation in flight.
- **Hand off to banking apps.** KNET and several issuers send the customer to a banking
  app over a custom URL scheme. A web view drops those, or shows an error page. The SDK
  opens them with the system, through `url_launcher`. A link the system does not take
  leaves the customer on the page it was on. A `file:` or `content:` link is never
  opened, in the web view or outside it.
- **Open popups in place.** Some 3-D Secure pages open with `target="_blank"`. The page
  loads in the same view.
- **Ask for the mobile page.** An iPad web view asks for desktop pages by default, and
  Hesabe's card form answers a desktop user agent with HTTP 403. The plugin cannot set
  WKWebView's content mode. So on an iOS display whose shorter side is 600 logical pixels
  or more, the SDK gives the web view the user agent an iPad sends for mobile pages.
- **Lift the loader on a page, not on a redirect.** The loader covers the web view until
  the first page has finished loading. On Android the plugin cancels each main-frame
  navigation and loads the address again once the app has allowed it, and the web view
  reports the cancelled navigation as a page that finished. The SDK waits for the page
  that starts after the navigation it allowed, so the redirect that opens KNET does not
  lift the loader over an empty page.
- **Clear what the pages stored.** The plugin exposes neither WKWebView's non-persistent
  store nor a separate Android profile: both platforms have one store, on disk, shared by
  all of the app's web views. The payment pages write to it while a payment runs. The SDK
  clears cookies, cache and local storage before a payment page opens and again when the
  payment ends, before `present` returns. The page waits behind the loader until the
  first clearing is done, because a clear that landed later would take the page's own
  cookies. The result waits for the second for five seconds at most. The clearing also
  removes what the app's other web views stored, so a customer who is signed in through
  a web view is signed out by a payment.
  `clearsWebData: false` in `HesabeConfiguration` turns the clearing off for such an app.
  The payment pages' cookies then stay until the app clears them.
  [What the clearing removes](#what-the-clearing-removes) lists what goes and what stays.
- **Inject no script.** No JavaScript channel, no console forwarding, no zoom setting and
  no `runJavaScript`, on either platform. In `webview_flutter_wkwebview` 3.27.2 those are
  the features that add a user script or evaluate one, and WebKit turns Apple Pay off in
  a web view the app has injected script into. Everything is read from navigations.
- **Treat an early HTTP error as a refusal.** An error status before the first page has
  finished loading is Hesabe refusing the session. The customer has seen the loader and
  no page. The sheet shows "Confirming your payment…" for one lookup and closes with no
  message of its own. When Hesabe has no transaction, the result is `PaymentNotStarted`,
  and the app says what happened.

### What the clearing removes

The SDK calls the plugin's `clearCookies`, `clearCache` and `clearLocalStorage`. The
three do not remove the same things on the two platforms:

| What a page stored | iOS | Android |
|---|---|---|
| Cookies | Removed. | Removed. |
| Local storage | Removed. | Removed. |
| The HTTP cache | Removed: WebKit's memory cache, disk cache and offline application cache. | `WebView.clearCache(true)` is called. What it leaves was not read. |
| IndexedDB | Stays. | Removed. |
| Cache Storage, the store behind `caches` | Stays. | Stays. |
| WebSQL and service worker registrations | Stay. | Not read. |
| Session storage | Not among the types the plugin removes. It belongs to one web view, and every payment has a new one. | Gone with the payment's web view, with the clearing on or off. |

- The iOS column is read from `webview_flutter_wkwebview` 3.27.2, which names the WebKit
  data types each call removes. It was not run.
- The Android column was read on the emulator on 4 December 2026 (Android 16, web view
  133). One payment wrote a cookie, a local storage value, a session storage value, an
  IndexedDB record and a Cache Storage entry on KNET's test page, and the next payment
  read them there. [What has been run](#what-has-been-run) has the result.
- During a payment the pages' data is on disk in the app's own data, as any web view's
  is. An app that is stopped in the middle of a payment leaves it there until the next
  payment page opens.
- The Apple Pay button's web view, on iOS, uses the same store, and the button does not
  clear it. The next checkout sheet does.
- With `clearsWebData: false` nothing is cleared.

### iOS and Android

The plugin wraps WKWebView on iOS and the system WebView on Android, and the two do not
report the same things. This is what differs:

| | iOS | Android |
|---|---|---|
| Where the return URL shows | In the navigation request callback, which cancels the navigation, in the page-started callback and in the web view's URL change. A server redirect shows in the URL change: the plugin does not surface WebKit's server-redirect callback. In the simulator runs with the callbacks printed, KNET's return, a server redirect, showed first in the URL change, and the card form's return showed first in the navigation request. | In the navigation request callback, which Android calls for server redirects too. The page-started callback and the URL change are a second net. Every return in the runs below showed in the navigation request (Android 16, web view 133). |
| The request to your return URL | May already have left the device when the redirect shows. Its answer is never read or shown. | Is never made: the navigation is cancelled before the request. |
| When the first page counts as loaded | When the page finishes. | When a page that started after the last allowed navigation finishes. The web view reports each navigation the plugin cancelled as a finished page. |
| A custom-scheme link | Goes to the system through `url_launcher`. | Goes to the system through `url_launcher`. An `intent://` link is rebuilt with the scheme it names and opened the same way. The package, the action and the extras it names are not passed on. When no app takes it and the link names an https `S.browser_fallback_url`, that page opens in place. |
| `target="_blank"` | The plugin loads the page in the same view itself. | The new window's address goes through the same navigation callback and loads in the same view. |
| The mobile page | On a tablet-sized display the SDK sets the user agent an iPad sends for mobile pages. Not run on an iPad. | The web view keeps its own user agent. It is served the card form on a phone and on a tablet-sized display, where the user agent has no `Mobile` word. |
| An HTTP error on the first page | The plugin reports the status with no address and no frame. So until the first page has finished, an error status counts whether it is the page's own or that of a frame inside it. The customer sees the loader, then "Confirming your payment…" for one lookup, and the sheet closes. The app gets `PaymentNotStarted` with "the payment page answered HTTP" and the status, unless Hesabe has a transaction. | The plugin reports every resource with its address, so only an error for an address the main frame was sent to counts. The customer sees the same. |
| A stopped web content process | Ends the payment with a lookup. | The plugin does not surface a lost renderer process. |

## The Hesabe calls

As run on the sandbox in December 2026:

| Call | Who makes it | Answer |
|---|---|---|
| `POST checkout` | Your server | The session's `token` and `response.data`. |
| `GET api/checkout-details?data=<data>` | The SDK | The session's token, amount, currency and enabled payment types. A refusal with Hesabe's message otherwise: HTTP 400 "Invalid encrypted data format" for a string that is not a session, HTTP 404 "Checkout session not found or already processed" for a session that was paid (3 December 2026). |
| `GET payment?data=<data>` | The SDK | Hesabe's page with every method. |
| `GET payment?data=<data>&paymentType=1` | The SDK | A redirect straight to KNET. |
| `GET pay/webview?data=<data>&locale=en` | The SDK | The embedded card form. HTTP 403 to a desktop user agent. |
| `GET api/transaction/enquire/<token>` | The SDK | The transaction once one exists, "not found" before. |
| `GET api/transaction/<token>` | Your server | Hesabe's record of the payment, for the confirmation. |
| `POST api/direct-payment/customer` | Your server | The `customer_id` saved cards belong to. |
| `GET api/direct-payment/cards` | Your server | The customer's saved cards. |
| `POST api/direct-payment/charge-card` | Your server | The charge, `CAPTURED` when paid. |
| `DELETE api/direct-payment/cards/{cardId}` | Your server | The card is removed. |

The hosts an app using the SDK reaches:

| Host | For |
|---|---|
| `sandbox.hesabe.com` or `api.hesabe.com` | The session, the payment pages, the card form and the outcome. |
| KNET's, the bank's and the card gateway's own hosts | The pages the customer pays and authenticates on, inside the web view. |
| `hesabe-assets-ir.s3.eu-west-1.amazonaws.com` | The method logos. |
| Your Apple Pay page's host, and `unpkg.com` for Hesabe's Apple Pay script | The Apple Pay button only, on iOS. |

## The files

| File | What it does |
|---|---|
| `lib/hesabe.dart`, `lib/hesabe_ui.dart` | The two libraries an app imports: without widgets, and with the sheet, the logos and the Apple Pay button. |
| `lib/src/hesabe_session.dart` | Holds the session's `data`. Unwraps an embedded session. |
| `lib/src/hesabe_client.dart` | The keyless calls: session details, payment page and card form addresses, outcome. |
| `lib/src/checkout_details.dart` | What Hesabe says about a session: amount, enabled methods, the card gateway. |
| `lib/src/hesabe_transaction.dart` | A payment as Hesabe recorded it, and the seven results. |
| `lib/src/hesabe_pending_payments.dart` | The tokens of payments in flight, kept across launches. |
| `lib/src/hesabe_saved_card.dart` | One saved card as Hesabe lists it, for your server to pass through. |
| `lib/src/ui/hesabe_checkout_sheet.dart` | Reads the session, shows the method list, the card form or the page, settles the result. |
| `lib/src/ui/payment_web_view.dart` | Hesabe's page or card form in a web view: bank app hand-off, return detection, clearing what the page stored. |
| `lib/src/ui/status_view.dart` | What the sheet shows between pages: a loader with a line of text, the settled result, a failure with "Try again". |
| `lib/src/ui/sheet_chrome.dart` | The sheet's colours, its title bar and its loader, drawn without Material or Cupertino. |
| `lib/src/ui/hesabe_logos.dart` | Hesabe's logo for each method, fetched once and drawn on a badge. |
| `lib/src/ui/hesabe_apple_pay_button.dart` | The Apple Pay button and its loading, processing and retry states. |
| `lib/src/ui/hesabe_strings.dart` | The SDK's own texts, in English and Arabic. |
| `hosting/apple-pay.html` | The page behind the Apple Pay button, the one file that is hosted. |

## Things that matter

- The result comes from `api/transaction/enquire`, never from the redirect.
- The result is for the screen. Release the order from your server.
- A session is single use. After any result except `PaymentNotStarted`, the next attempt
  needs a new session.
- Send `response.data` to the app, not `token`. The payment page does not open with the
  token.
- A saved-card charge is one request with no page. Your server sends it once and never
  retries it.
- Amounts are shown as Hesabe reports them, never computed on the device.
  `CheckoutDetails.amount` is a `String` with three decimals, `1.000`: Dart has no
  decimal type, and money is not held in a `double`.
- The sheet clears the store that all of the app's web views share, before and after each
  payment. An app that signs customers in through a web view sets `clearsWebData: false`.
- The clearing leaves Cache Storage on both platforms, and IndexedDB on iOS.
- `HesabeTransaction.rawJSON` holds the customer's name, email and mobile number. Keep it
  out of logs.

## What has been run

The SDK was run as two commits, each built with a different Flutter:

- Commit `17e090c`, built with Flutter 3.35.3, on 9 December 2026, and on 14 December
  for American Express. It is the last commit that changes what the code in `lib/` or
  `example/` does. The commits after it change documents and one comment.
- Commit `227b146`, built with Flutter 3.50.1, on 4 December 2026.

Between the two the SDK's code changed in two places, and behaves the same: four
constructors are written the way Dart 3.9 reads them, with the same parameters, and a
result is read out to a screen reader with the call Flutter 3.35.3 has. The example moved
to `package:flutter/material.dart` and to the `android/` and `ios/` folders Flutter 3.35.3
creates.

In GitHub Actions, on every push: `dart format`, `flutter analyze` for the SDK and for
the example, and the 63 unit tests, each on Flutter 3.35.3 and on Flutter 3.50.1. The
example is built for Android and for the iOS simulator with Flutter 3.35.3 as it is
committed, and with Flutter 3.50.1 after its `android/` and `ios/` folders are created
again. Twenty-six of the tests are the Hesabe iOS SDK's, ported with the same fixtures.
The others drive the sheet, the web view's callbacks, the Apple Pay button and the
pending-payment store with a test standing in for the web view, the system's link
opener, the device's store and Hesabe.

### On Android, at commit `17e090c`, built with Flutter 3.35.3

Through the example on an Android emulator (Android 16, web view 133, a debug build of
commit `17e090c`) against Hesabe's sandbox, on 9 December 2026. The plugins were the
versions Flutter 3.35.3 resolves, `webview_flutter` 4.13.1 and `webview_flutter_android`
4.12.0. "The SDK" is the result `present` returned. "The server" is what the example's
stand-in server read from Hesabe by the session's token:

| Run | The SDK | The server |
|---|---|---|
| KNET, the test card, Submit and Confirm | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| KNET, Cancel in the sheet's bar before paying | `PaymentCanceled`, no transaction at Hesabe | `NOT_FOUND` |
| A card in the card form, 3-D Secure answering "(Y)" | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| A card saved with amount `0.000` | `PaymentCardSaved`, `AUTHORIZED` | `AUTHORIZED` |
| A charge on the saved card, by the stand-in server | Not involved | `CAPTURED` |
| The saved card removed | Not involved | The list is empty |
| A card paid with the consent box ticked | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL`, and the card is in the list |
| No methods: Hesabe's Indirect Method page, then KNET | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |

More runs on the same build. In each the server read the same status from Hesabe as the
SDK reported:

| Run | How it ended |
|---|---|
| KNET, Android's Back before paying | `PaymentCanceled`, no transaction at Hesabe |
| KNET, the Cancel button on KNET's own page | `PaymentFailed`, `FAILED` |
| A card in the card form, 3-D Secure answering "(N)", then Cancel | `PaymentFailed`, `FAILED` |
| The method list, then KNET | `PaymentPaid`, `SUCCESSFUL` |
| The method list, then Visa / Mastercard | The card form, then `PaymentPaid`, `SUCCESSFUL` |
| The app stopped after KNET's Confirm, then started again | `recoverPayments()` returned the payment as paid |

American Express, on the same build and emulator on 14 December 2026. Hesabe turned it on
for the sandbox account on 13 December. The card form lists it as `AMEX`, so the sheet
opens the form for it, and the form asked no 3-D Secure question for either test card:

| Run | The SDK | The server |
|---|---|---|
| "Card", test card `340000000002708` in the card form | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| The method list, then American Express, the same card | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| The method list, then American Express, test card `370000000000002`, which the test gateway declines | `PaymentFailed`, `FAILED` | `FAILED` |

A release build of the same commit, 46.6 MB, paid with KNET on the same emulator: the
result screen showed the payment as successful, with Hesabe's status `SUCCESSFUL`.

What the pages stored, on the debug build. One payment wrote each kind of data on KNET's
test page, and the next payment read it there, twice: the cookie, the local storage
value, the IndexedDB record and the session storage value were gone, and the Cache
Storage entry was there. That is what the build with Flutter 3.50.1 showed, in the table
below. Two of its runs were not repeated on this build: the one with
`clearsWebData: false`, and what the next payment read after the app was stopped in the
middle of a payment.

### On Android, at commit `227b146`, built with Flutter 3.50.1

Through the example on an Android emulator (Android 16, web view 133, Flutter 3.50.1, a
debug build of commit `227b146`) against Hesabe's sandbox, on 4 December 2026. The
plugins were `webview_flutter` 4.14.1 and `webview_flutter_android` 4.14.1:

| Run | The SDK | The server |
|---|---|---|
| KNET, the test card, Submit and Confirm | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| KNET, Cancel in the sheet's bar before paying | `PaymentCanceled`, no transaction at Hesabe | `NOT_FOUND` |
| A card in the card form, 3-D Secure answering "(Y)" | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |
| A card saved with amount `0.000` | `PaymentCardSaved`, `AUTHORIZED` | `AUTHORIZED` |
| A charge on the saved card, by the stand-in server | Not involved | `CAPTURED` |
| The saved card removed | Not involved | The list is empty |
| A card paid with the consent box ticked | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL`, and the card is in the list |
| No methods: Hesabe's Indirect Method page, then KNET | `PaymentPaid`, `SUCCESSFUL` | `SUCCESSFUL` |

What the pages stored, on the same emulator and the same build. One payment wrote each
kind of data on KNET's test page, and the next payment read it there:

| What was written | In the next payment | With `clearsWebData: false` |
|---|---|---|
| A cookie | Gone | There |
| A local storage value | Gone | There |
| An IndexedDB record | Gone | There |
| A Cache Storage entry | There | There |
| A session storage value | Gone | Gone |

With the clearing on, the app was also stopped in the middle of a payment that had
written all five. The next payment read the Cache Storage entry and nothing else. The
column for `clearsWebData: false` is from a build of `227b146` with that one line added
to the example's configuration.

### On Android, before commit `f74e1c0`

On 3 December 2026 the example ran these on the same emulator, against the sandbox.
They ran from builds of the working tree as it stood before commit `f74e1c0`, with
Flutter 3.50.1, not from a commit. Seven of them were repeated on `17e090c`, as the
section above says: the release build, Android's Back, KNET's own Cancel, the refused
3-D Secure, the two runs through the method list and the stopped app. The other six
were not repeated on a commit:

| Run | How it ended |
|---|---|
| KNET through a release build | `PaymentPaid`, `SUCCESSFUL` |
| KNET, Android's Back before paying | `PaymentCanceled`, after one lookup |
| KNET, the Cancel button on KNET's own page | `PaymentFailed`, `FAILED` |
| A card in the card form, 3-D Secure answering "(N)", then Cancel | `PaymentFailed`, `FAILED` |
| The method list, then KNET | `PaymentPaid` |
| The method list, then Visa / Mastercard | The card form, then `PaymentPaid` |
| A card the customer had already saved | The form refuses it: "This card is already saved." |
| The app stopped after KNET's Confirm, then started again | `recoverPayments()` returned the payment as paid |
| The network off while the sheet read the session | "Try again" in the sheet. With the network back, it opened KNET. |
| A session that was already paid | `PaymentNotStarted`, "Checkout session not found or already processed" |
| The card form asked for with a desktop user agent | `PaymentNotStarted`, "the payment page answered HTTP 403" |
| A card in the card form on a tablet-sized display, 800 by 1280 | `PaymentPaid`, `SUCCESSFUL` |
| Arabic as the app's language, in dark mode | The Arabic texts, laid out right to left, and the card form in Arabic |

Three of these runs used a build changed for the test: a delay before the session is
read, for the run with the network off, a session presented twice, for the paid session,
and a desktop user agent on the web view. The screenshots in these documents are from
the working-tree runs of that day.

### On an iPhone simulator

Through the example on an iPhone 16 simulator with iOS 26.2 in GitHub Actions, against
the sandbox, from a debug build made with Xcode 16.4 and its iOS 18.5 SDK. A UI test
typed into the pages. Every run booted a new simulator and installed the example on it.
The runs of 3 and 4 December were built with Flutter 3.50.1, the runs of 9 December with
Flutter 3.35.3.

At commit `17e090c`, on 9 December 2026, built with Flutter 3.35.3 and
`webview_flutter_wkwebview` 3.25.0, with nothing opened on the simulator before the
example. The four tests ran twice, each time on a newly booted simulator:

| Test | The first run | The second run |
|---|---|---|
| KNET, the test card, Submit and Confirm | No page was drawn, and the test could not read the screen. | KNET's page showed 34 seconds after the tap. The test's typing missed the card number field, and no payment was made. |
| A card in the card form, 3-D Secure answering "(Y)" | `PaymentPaid`, `SUCCESSFUL`. The server: `SUCCESSFUL`. | `PaymentPaid`, `SUCCESSFUL`. The server: `SUCCESSFUL`. |
| KNET, Cancel in the sheet's bar before paying | `PaymentCanceled`. The server: `NOT_FOUND`. | `PaymentCanceled`. The server: `NOT_FOUND`. |
| The method list, then Visa / Mastercard | The card form opened | The card form opened |

What the logs say about the two KNET tests, each the first payment after its simulator
started:

- The first run: WebKit's three processes took about 10 seconds to start. In the two and
  a half minutes after that WebKit reported its GPU process unresponsive eleven times,
  then ended the page's process with the reason `GPUProcessCrashedTooManyTimes`. The
  test's read of the screen timed out, and the test ended before the sheet's result
  could be captured.
- The second run: the page was drawn, and KNET's fields were there. The digits the test
  typed for the card number arrived after the test had moved to the expiry field. The
  card number stayed empty, the expiry read "08/88", and KNET's page answered "Please
  Enter The Card Number".

The KNET test then ran alone on two more newly booted simulators, changed to read back
what it typed. On the first the simulator refused to launch the test runner, and no test
ran. On the second KNET's page showed 35 seconds after the tap, the test paid, and the
payment ended as `PaymentPaid`, `SUCCESSFUL`. The server: `SUCCESSFUL`.

At commit `227b146`, on 4 December 2026, with nothing opened on the simulator before the
example. The four tests ran twice: on the code as it is, and with a print added to each
web view callback.

| Test | The code as it is | With the callbacks printed |
|---|---|---|
| KNET, the test card, Submit and Confirm | `PaymentPaid`, `SUCCESSFUL`. The server: `SUCCESSFUL`. | KNET's page loaded and was not drawn. The test could not type into it. |
| A card in the card form, 3-D Secure answering "(Y)" | The form opened about two minutes after the tap. The test waits 90 seconds and had stopped. | `PaymentPaid`, `SUCCESSFUL`. The server: `SUCCESSFUL`. |
| KNET, Cancel in the sheet's bar before paying | `PaymentCanceled`. The server: `NOT_FOUND`. | `PaymentCanceled`. The server: `NOT_FOUND`. |
| The method list, then Visa / Mastercard | The card form opened | The card form opened |

What WebKit's log says about the two tests that did not finish:

- KNET's page that was not drawn: every callback fired, the navigation request, the page
  start, the URL changes of the redirects and the page finish, 39 seconds after the web
  view was set up. After that WebKit reported its GPU process unresponsive twice and
  started it again.
- The card form that opened late: WebKit's networking process took 97 seconds to start
  and its GPU process 104 seconds. The page was asked for two seconds after the
  networking process was up, and it finished loading six seconds later.
- The machine the simulator ran on reached `sandbox.hesabe.com` and KNET's test host with
  curl in under two seconds, in both runs.

The clearing before the page, in the run with the prints: 20 seconds for the first
payment, while WebKit's networking process started, and 4 to 5 seconds for the next
three. On the Android emulator KNET's page showed about 7 seconds after the tap with the
clearing on and with it off. The clearing was not timed on a device.

Earlier simulator runs, on 3 and 4 December 2026:

- At commit `a145571`, with nothing opened first: the first payment page never loaded.
  The sheet stayed on "Connecting to KNET…" with Cancel in its bar. The three tests after
  it reached their pages. That run kept no log, and why the page did not load was not
  established.
- At commit `a145571`, with the simulator's browser opened once before the example was
  installed: all four tests passed.
- At commit `89ba0b0`, with nothing opened first, on the code as it is and with the
  callbacks printed: all four passed both times. KNET's page, the first after the
  simulator started, showed about 40 seconds after the tap, and WebKit's processes took
  12 to 22 seconds to start. One of the two had to be started twice: the first time the
  UI test runner timed out waiting for the simulator, before any test.

In the five runs of 3 and 4 December after the first, every first page loaded. One was
not drawn and one took two minutes, as the table says.

### Not run

- Android before 16 and iOS before 26.2. Android 7.0 (API 24) and iOS 13 are the floors
  the example builds for. No payment was run on them.
- A phone or a tablet in the hand. Every run was on an emulator or a simulator, and the
  tablet-sized run was the phone emulator with its display set to 800 by 1280 logical
  pixels.
- The Apple Pay button, on a device or a simulator. An iPad, and so the mobile user
  agent the SDK sets there. Saved cards, American Express, the Indirect Method page,
  Arabic and recovery at launch on iOS.
- The first payment after a cold start on an iPhone in the hand, and how long the
  clearing takes there.
- What the clearing leaves on iOS. The iOS column of
  [What the clearing removes](#what-the-clearing-removes) is read from the plugin's
  source. On Android the HTTP cache was not read back.
- A page that fails in the middle of a payment, a sheet the app takes off screen, a
  return URL with a custom scheme, and a link the page cannot hand to the system. The
  unit tests cover them with a test standing in for the web view.
- A production account.
- A hand-off to a banking app, an `intent://` link and a page opened with
  `target="_blank"`: the sandbox's pages have none.
- `PaymentPending` and `PaymentUnconfirmed` in a run. The unit tests cover how they are
  decided.
- The result the sheet gives when a web content process stops during a payment. WebKit
  ended one in the first simulator run of 9 December, and the test had ended before the
  result showed.
- A Flutter version between 3.35.3 and 3.50.1.

Taken from the Hesabe iOS SDK's runs in November 2026 and not repeated here: what the
documents say about Apple Pay and about a second customer with the same email or mobile
number.
