import 'dart:ui' show PlatformDispatcher;

import '../hesabe_transaction.dart';
import '../payment_method.dart';

/// The few words the SDK shows itself. English or Arabic by the device
/// language; replace any of them with [copyWith] to match your app.
final class HesabeStrings {
  const HesabeStrings({
    required this.languageCode,
    required this.cancel,
    required this.chooseMethod,
    required this.addCard,
    required this.preparing,
    required this.connecting,
    required this.openingCardForm,
    required this.openingPaymentPage,
    required this.confirming,
    required this.processing,
    required this.paid,
    required this.cardSaved,
    required this.notPaid,
    required this.pending,
    required this.unconfirmed,
    required this.tryAgain,
  });

  /// The language Hesabe's card form is asked for: `en` or `ar`. A code that
  /// starts with `ar` also lays the sheet out right to left.
  final String languageCode;
  final String cancel;
  final String chooseMethod;

  /// The title above the card form when the session saves a card and charges
  /// nothing.
  final String addCard;

  /// Under the loader while the session is read, before any payment page
  /// opens.
  final String preparing;

  /// Under the loader while one method's page opens. `%@` is the method's
  /// name: "Connecting to KNET…".
  final String connecting;

  /// Under the loader while Hesabe's embedded card form opens.
  final String openingCardForm;

  /// Under the loader while Hesabe's own page, with every method, opens.
  final String openingPaymentPage;
  final String confirming;
  final String processing;
  final String paid;
  final String cardSaved;
  final String notPaid;
  final String pending;
  final String unconfirmed;
  final String tryAgain;

  static const english = HesabeStrings(
    languageCode: 'en',
    cancel: 'Cancel',
    chooseMethod: 'Pay with',
    addCard: 'Add a card',
    preparing: 'Preparing your payment…',
    connecting: 'Connecting to %@…',
    openingCardForm: 'Opening secure card form…',
    openingPaymentPage: 'Opening the payment page…',
    confirming: 'Confirming your payment…',
    processing: 'Processing',
    paid: 'Payment complete',
    cardSaved: 'Card saved',
    notPaid: 'Payment not completed',
    pending: 'Your payment is being processed',
    unconfirmed: "We couldn't confirm this payment yet",
    tryAgain: 'Try again',
  );

  static const arabic = HesabeStrings(
    languageCode: 'ar',
    cancel: 'إلغاء',
    chooseMethod: 'ادفع بواسطة',
    addCard: 'إضافة بطاقة',
    preparing: 'جارٍ تجهيز الدفع…',
    connecting: 'جارٍ الاتصال بـ %@…',
    openingCardForm: 'جارٍ فتح نموذج البطاقة الآمن…',
    openingPaymentPage: 'جارٍ فتح صفحة الدفع…',
    confirming: 'جارٍ تأكيد الدفع…',
    processing: 'جارٍ المعالجة',
    paid: 'تم الدفع',
    cardSaved: 'تم حفظ البطاقة',
    notPaid: 'لم يكتمل الدفع',
    pending: 'عملية الدفع قيد المعالجة',
    unconfirmed: 'تعذّر تأكيد الدفع حتى الآن',
    tryAgain: 'أعد المحاولة',
  );

  /// Arabic when the device's first language is Arabic, English otherwise.
  static HesabeStrings get automatic =>
      PlatformDispatcher.instance.locale.languageCode == 'ar'
      ? arabic
      : english;

  /// True when the sheet is laid out right to left.
  bool get isRightToLeft => languageCode.startsWith('ar');

  /// These strings with some of them replaced.
  HesabeStrings copyWith({
    String? languageCode,
    String? cancel,
    String? chooseMethod,
    String? addCard,
    String? preparing,
    String? connecting,
    String? openingCardForm,
    String? openingPaymentPage,
    String? confirming,
    String? processing,
    String? paid,
    String? cardSaved,
    String? notPaid,
    String? pending,
    String? unconfirmed,
    String? tryAgain,
  }) => HesabeStrings(
    languageCode: languageCode ?? this.languageCode,
    cancel: cancel ?? this.cancel,
    chooseMethod: chooseMethod ?? this.chooseMethod,
    addCard: addCard ?? this.addCard,
    preparing: preparing ?? this.preparing,
    connecting: connecting ?? this.connecting,
    openingCardForm: openingCardForm ?? this.openingCardForm,
    openingPaymentPage: openingPaymentPage ?? this.openingPaymentPage,
    confirming: confirming ?? this.confirming,
    processing: processing ?? this.processing,
    paid: paid ?? this.paid,
    cardSaved: cardSaved ?? this.cardSaved,
    notPaid: notPaid ?? this.notPaid,
    pending: pending ?? this.pending,
    unconfirmed: unconfirmed ?? this.unconfirmed,
    tryAgain: tryAgain ?? this.tryAgain,
  );

  /// The line under the loader while a payment page opens.
  ///
  /// [method] is the method whose page opens, `null` for Hesabe's own page.
  /// [inCardForm] is `true` when the page is Hesabe's embedded card form.
  String opening(PaymentMethod? method, {required bool inCardForm}) {
    if (inCardForm) return openingCardForm;
    if (method == null) return openingPaymentPage;
    return connecting.replaceAll('%@', method.displayName);
  }

  /// The line shown for a settled payment, and whether it reads as a success.
  /// `null` for a result the sheet closes on without a word.
  ({bool succeeded, String message})? summary(PaymentResult result) =>
      switch (result) {
        PaymentPaid() => (succeeded: true, message: paid),
        PaymentCardSaved() => (succeeded: true, message: cardSaved),
        PaymentFailed() => (succeeded: false, message: notPaid),
        PaymentPending() => (succeeded: false, message: pending),
        PaymentUnconfirmed() => (succeeded: false, message: unconfirmed),
        PaymentCanceled() || PaymentNotStarted() => null,
      };

  @override
  bool operator ==(Object other) =>
      other is HesabeStrings &&
      other.languageCode == languageCode &&
      other.cancel == cancel &&
      other.chooseMethod == chooseMethod &&
      other.addCard == addCard &&
      other.preparing == preparing &&
      other.connecting == connecting &&
      other.openingCardForm == openingCardForm &&
      other.openingPaymentPage == openingPaymentPage &&
      other.confirming == confirming &&
      other.processing == processing &&
      other.paid == paid &&
      other.cardSaved == cardSaved &&
      other.notPaid == notPaid &&
      other.pending == pending &&
      other.unconfirmed == unconfirmed &&
      other.tryAgain == tryAgain;

  @override
  int get hashCode => Object.hash(
    languageCode,
    cancel,
    chooseMethod,
    addCard,
    preparing,
    connecting,
    openingCardForm,
    openingPaymentPage,
    confirming,
    processing,
    paid,
    cardSaved,
    notPaid,
    pending,
    unconfirmed,
    tryAgain,
  );
}
