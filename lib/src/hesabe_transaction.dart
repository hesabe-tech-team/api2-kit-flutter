import 'dart:convert';

import 'hesabe_error.dart';

/// A payment as Hesabe recorded it. Read from
/// `api/transaction/enquire/<token>`.
///
/// It encodes back to Hesabe's own record, so an app can store a result and
/// read it again unchanged.
final class HesabeTransaction {
  HesabeTransaction._(this._record, this.status)
    : token = _text(_record, 'token'),
      amount = _amount(_record['amount']),
      orderReference = _text(_record, 'reference_number'),
      paymentID = _text(_record, 'PaymentID'),
      transactionID = _text(_record, 'TransactionID'),
      trackID = _text(_record, 'TrackID'),
      terminal = _text(_record, 'Terminal'),
      authCode = _text(_record, 'auth_code'),
      paymentType = _text(_record, 'payment_type'),
      cardType = _unlessNotApplicable(_text(_record, 'customerCardType')),
      maskedCard = _unlessNotApplicable(_text(_record, 'customerCard')),
      datetime = _text(_record, 'datetime');

  /// Reads one entry of Hesabe's enquiry answer.
  ///
  /// Throws a [FormatException] when it has no `status`.
  factory HesabeTransaction.fromJson(Map<String, dynamic> json) {
    final status = json['status'];
    if (status is! String) throw const FormatException('status is missing');
    return HesabeTransaction._(Map.unmodifiable(json), status);
  }

  /// Hesabe's status word. Observed so far: `SUCCESSFUL`, `FAILED` (a declined
  /// card, an abandoned 3-D Secure) and `AUTHORIZED` (a card saved without a
  /// charge).
  final String status;
  final String? token;

  /// The amount charged, with three decimals, as Hesabe writes it.
  final String? amount;

  /// The order reference your server sent as `orderReferenceNumber`.
  final String? orderReference;
  final String? paymentID;
  final String? transactionID;

  /// The gateway's track id for the attempt.
  final String? trackID;

  /// The gateway terminal that took the payment.
  final String? terminal;

  /// The authorisation code the bank gave the payment, when Hesabe reports
  /// one: `B00400` for a KNET payment (sandbox, November 2026).
  final String? authCode;

  /// Hesabe's name for the method used, for example `KNET`.
  final String? paymentType;

  /// The card scheme, when Hesabe reports one. The sandbox writes `-NA-` for
  /// KNET and for MPGS, which is read as `null` (November 2026).
  final String? cardType;

  /// The card number as Hesabe masks it, when Hesabe reports one.
  final String? maskedCard;

  /// Kuwait time (UTC+3) with no zone, as Hesabe writes it.
  final String? datetime;

  /// Hesabe's whole record of the attempt, every field as sent.
  final Map<String, dynamic> _record;

  /// Hesabe's record unchanged, so a stored transaction reads back to the same
  /// value with [HesabeTransaction.fromJson].
  Map<String, dynamic> toJson() => _record;

  /// Hesabe's whole record as indented JSON with its keys sorted, for a
  /// developer to read. It holds the customer's name, email and mobile number
  /// as your server sent them to Hesabe: keep it out of logs and off the
  /// screens your customers see.
  String get rawJSON =>
      const JsonEncoder.withIndent('  ').convert(_sorted(_record));

  /// True only when Hesabe says the money moved.
  bool get isPaid => status.toUpperCase() == 'SUCCESSFUL';

  /// True for a card verification that went through: the card is authenticated
  /// and stored, and nothing was charged. Hesabe records it as `AUTHORIZED`
  /// with amount `0.000` (sandbox, November 2026).
  bool get isCardSaved {
    final amount = this.amount;
    if (status.toUpperCase() != 'AUTHORIZED' || amount == null) return false;
    return _zero.hasMatch(amount.trim());
  }

  /// True when Hesabe recorded the attempt as over without a payment.
  bool get isFailed => const {
    'FAILED',
    'CANCELLED',
    'CANCELED',
    'DECLINED',
  }.contains(status.toUpperCase());

  /// Zero, written with at least one digit: `0`, `0.000`, `.0`. An empty
  /// amount is not zero.
  static final _zero = RegExp(r'^(?:0+(?:\.0*)?|\.0+)$');

  /// The amount as text. Hesabe writes it as a string, `"0.000"`. Written as a
  /// number, `0.000` reaches Dart as the double `0.0`, so it is put back in
  /// the three decimals Hesabe's amounts have.
  static String? _amount(Object? value) => switch (value) {
    final String text => text,
    final int whole => whole.toString(),
    final double number when number.isFinite => number.toStringAsFixed(3),
    _ => null,
  };

  /// Hesabe sends ids as strings in some answers and as numbers in others.
  static String? _text(Map<String, dynamic> record, String key) =>
      switch (record[key]) {
        final String value => value,
        final int value => value.toString(),
        _ => null,
      };

  /// Hesabe fills a card field it has nothing for with `-NA-`.
  static String? _unlessNotApplicable(String? value) =>
      value == '-NA-' ? null : value;

  static Object? _sorted(Object? value) => switch (value) {
    final Map<String, dynamic> map => {
      for (final key in map.keys.toList()..sort()) key: _sorted(map[key]),
    },
    final List<dynamic> list => [for (final item in list) _sorted(item)],
    _ => value,
  };

  @override
  bool operator ==(Object other) =>
      other is HesabeTransaction && other.rawJSON == rawJSON;

  @override
  int get hashCode => rawJSON.hashCode;
}

/// How a payment ended. Every case comes from asking Hesabe, never from the
/// redirect and never from a wallet sheet saying "Done".
///
/// Show it to the customer. Release the order from your server, which asks
/// Hesabe itself: a result that travelled through the device is not proof for
/// fulfilment.
///
/// It is a sealed class, so a `switch` over the seven cases is exhaustive.
sealed class PaymentResult {
  const PaymentResult._();

  /// Hesabe confirms the payment.
  const factory PaymentResult.paid(HesabeTransaction transaction) = PaymentPaid;

  /// Hesabe authenticated the card and stored it for the session's customer.
  /// Nothing was charged. Your server finds the card in its list of the
  /// customer's cards.
  const factory PaymentResult.cardSaved(HesabeTransaction transaction) =
      PaymentCardSaved;

  /// Hesabe recorded the attempt and it did not go through. Nothing was
  /// charged.
  const factory PaymentResult.failed(HesabeTransaction transaction) =
      PaymentFailed;

  /// Hesabe has the payment and has not settled it. Do not charge again.
  const factory PaymentResult.pending(HesabeTransaction transaction) =
      PaymentPending;

  /// The customer closed the payment and Hesabe has no transaction for the
  /// session.
  const factory PaymentResult.canceled() = PaymentCanceled;

  /// The flow ended and the SDK could not find out how. The customer may have
  /// been charged. Ask again with `HesabeClient.settle` or from your server.
  const factory PaymentResult.unconfirmed(HesabeError error) =
      PaymentUnconfirmed;

  /// The payment never started. Nothing was charged.
  const factory PaymentResult.notStarted(HesabeError error) = PaymentNotStarted;
}

/// [PaymentResult.paid].
final class PaymentPaid extends PaymentResult {
  const PaymentPaid(this.transaction) : super._();

  final HesabeTransaction transaction;

  @override
  bool operator ==(Object other) =>
      other is PaymentPaid && other.transaction == transaction;

  @override
  int get hashCode => Object.hash(PaymentPaid, transaction);
}

/// [PaymentResult.cardSaved].
final class PaymentCardSaved extends PaymentResult {
  const PaymentCardSaved(this.transaction) : super._();

  final HesabeTransaction transaction;

  @override
  bool operator ==(Object other) =>
      other is PaymentCardSaved && other.transaction == transaction;

  @override
  int get hashCode => Object.hash(PaymentCardSaved, transaction);
}

/// [PaymentResult.failed].
final class PaymentFailed extends PaymentResult {
  const PaymentFailed(this.transaction) : super._();

  final HesabeTransaction transaction;

  @override
  bool operator ==(Object other) =>
      other is PaymentFailed && other.transaction == transaction;

  @override
  int get hashCode => Object.hash(PaymentFailed, transaction);
}

/// [PaymentResult.pending].
final class PaymentPending extends PaymentResult {
  const PaymentPending(this.transaction) : super._();

  final HesabeTransaction transaction;

  @override
  bool operator ==(Object other) =>
      other is PaymentPending && other.transaction == transaction;

  @override
  int get hashCode => Object.hash(PaymentPending, transaction);
}

/// [PaymentResult.canceled].
final class PaymentCanceled extends PaymentResult {
  const PaymentCanceled() : super._();

  @override
  bool operator ==(Object other) => other is PaymentCanceled;

  @override
  int get hashCode => (PaymentCanceled).hashCode;
}

/// [PaymentResult.unconfirmed].
final class PaymentUnconfirmed extends PaymentResult {
  const PaymentUnconfirmed(this.error) : super._();

  final HesabeError error;

  @override
  bool operator ==(Object other) =>
      other is PaymentUnconfirmed && other.error == error;

  @override
  int get hashCode => Object.hash(PaymentUnconfirmed, error);
}

/// [PaymentResult.notStarted].
final class PaymentNotStarted extends PaymentResult {
  const PaymentNotStarted(this.error) : super._();

  final HesabeError error;

  @override
  bool operator ==(Object other) =>
      other is PaymentNotStarted && other.error == error;

  @override
  int get hashCode => Object.hash(PaymentNotStarted, error);
}
