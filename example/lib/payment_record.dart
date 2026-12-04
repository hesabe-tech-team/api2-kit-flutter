import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hesabe/hesabe.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'sandbox_merchant_server.dart';

/// The SDK's seven results, as a value that can be stored.
enum Outcome {
  paid,
  cardSaved,
  failed,
  pending,
  canceled,
  unconfirmed,
  notStarted,
}

/// How the payment was started.
sealed class PaymentFlow {
  const PaymentFlow();

  /// The checkout sheet. No methods is the Indirect Method: Hesabe's own page.
  const factory PaymentFlow.checkout(List<PaymentMethod> methods) =
      CheckoutFlow;
  const factory PaymentFlow.applePay() = ApplePayFlow;

  /// A session with amount `0.000`, which saves a card and charges nothing.
  const factory PaymentFlow.addCard() = AddCardFlow;

  /// The server charged a saved card: no page, and no SDK.
  const factory PaymentFlow.savedCard(String name) = SavedCardFlow;

  /// Settled by `recoverPayments()` at launch.
  const factory PaymentFlow.recovered() = RecoveredFlow;

  factory PaymentFlow.fromJson(Map<String, dynamic> json) =>
      switch (json['kind']) {
        'checkout' => CheckoutFlow([
          for (final id in json['methods'] as List<dynamic>? ?? const [])
            if (id is int) PaymentMethod(id),
        ]),
        'applePay' => const ApplePayFlow(),
        'addCard' => const AddCardFlow(),
        'savedCard' => SavedCardFlow(json['name'] as String? ?? ''),
        _ => const RecoveredFlow(),
      };

  /// The methods the checkout sheet is asked for.
  List<PaymentMethod> get methods => const [];

  String get title;

  Map<String, dynamic> toJson();
}

final class CheckoutFlow extends PaymentFlow {
  const CheckoutFlow(this._methods);

  final List<PaymentMethod> _methods;

  @override
  List<PaymentMethod> get methods => _methods;

  @override
  String get title => switch (_methods) {
    [] => 'Indirect Method',
    [PaymentMethod.knet] => 'KNET',
    [PaymentMethod.card] => 'Card',
    _ => 'Choose a method',
  };

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'checkout',
    'methods': [for (final method in _methods) method.rawValue],
  };

  @override
  bool operator ==(Object other) =>
      other is CheckoutFlow && listEquals(other._methods, _methods);

  @override
  int get hashCode => Object.hashAll(_methods);
}

final class ApplePayFlow extends PaymentFlow {
  const ApplePayFlow();

  @override
  String get title => 'Apple Pay';

  @override
  Map<String, dynamic> toJson() => {'kind': 'applePay'};
}

final class AddCardFlow extends PaymentFlow {
  const AddCardFlow();

  @override
  String get title => 'Add a card';

  @override
  Map<String, dynamic> toJson() => {'kind': 'addCard'};
}

final class SavedCardFlow extends PaymentFlow {
  const SavedCardFlow(this.name);

  final String name;

  @override
  String get title => 'Saved card';

  @override
  Map<String, dynamic> toJson() => {'kind': 'savedCard', 'name': name};
}

final class RecoveredFlow extends PaymentFlow {
  const RecoveredFlow();

  @override
  String get title => 'Recovered at launch';

  @override
  Map<String, dynamic> toJson() => {'kind': 'recovered'};
}

/// Whether the SDK and the server say the same thing, and what that means for
/// the order.
final class Verdict {
  const Verdict({required this.agrees, required this.text});

  /// `null` when there are not two answers to compare.
  final bool? agrees;
  final String text;
}

/// One result as the demo shows and keeps it: what the SDK reported, what the
/// server found when it asked Hesabe itself, and everything Hesabe said about
/// the payment.
final class PaymentRecord {
  PaymentRecord._({
    required this.id,
    required this.date,
    required this.flow,
    required this.outcome,
    this.message,
    this.token,
    this.reference,
    this.amount,
    this.transaction,
    this.confirmation,
    this.confirmationError,
    this.charge,
  });

  /// A result of the checkout sheet, the Apple Pay button or
  /// `recoverPayments()`.
  ///
  /// [order] is the session the payment ran on. It names the payment when
  /// Hesabe has no transaction to name it by.
  factory PaymentRecord.result(
    PaymentResult result, {
    required PaymentFlow flow,
    Order? order,
  }) => PaymentRecord._(
    id: _newID(),
    date: DateTime.now(),
    flow: flow,
    outcome: Outcome.canceled,
    token: order?.token,
    reference: order?.reference,
    amount: order?.amount,
  )..apply(result);

  /// The server's answer to charging a saved card. It is Hesabe's own answer
  /// to the server, so there is nothing further to confirm.
  factory PaymentRecord.charge(
    Charge charge, {
    required HesabeSavedCard card,
  }) => PaymentRecord._(
    id: _newID(),
    date: DateTime.now(),
    flow: PaymentFlow.savedCard(card.displayName),
    outcome: charge.paid ? Outcome.paid : Outcome.failed,
    message: charge.message,
    token: charge.token,
    reference: charge.reference,
    amount: charge.amount,
    charge: charge,
  );

  /// A saved-card charge whose answer never arrived. The request may have
  /// reached Hesabe before the answer was lost, so it is never reported as not
  /// paid.
  factory PaymentRecord.unansweredCharge({
    required HesabeSavedCard card,
    required String error,
  }) => PaymentRecord._(
    id: _newID(),
    date: DateTime.now(),
    flow: PaymentFlow.savedCard(card.displayName),
    outcome: Outcome.unconfirmed,
    message:
        '$error The card may have been charged. Check before paying again.',
  );

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? object(String key) {
      final value = json[key];
      return value is Map<String, dynamic> ? value : null;
    }

    final transaction = object('transaction');
    final confirmation = object('confirmation');
    final charge = object('charge');
    return PaymentRecord._(
      id: json['id'] as String,
      date: DateTime.fromMillisecondsSinceEpoch(json['date'] as int),
      flow: PaymentFlow.fromJson(object('flow') ?? const {}),
      outcome: Outcome.values.byName(json['outcome'] as String),
      message: json['message'] as String?,
      token: json['token'] as String?,
      reference: json['reference'] as String?,
      amount: json['amount'] as String?,
      transaction: transaction == null
          ? null
          : HesabeTransaction.fromJson(transaction),
      confirmation: confirmation == null
          ? null
          : Confirmation.fromJson(confirmation),
      confirmationError: json['confirmationError'] as String?,
      charge: charge == null ? null : Charge.fromJson(charge),
    );
  }

  final String id;

  /// When the demo learned the result.
  final DateTime date;
  final PaymentFlow flow;
  Outcome outcome;

  /// Why, in the SDK's or the server's words, when there is something to
  /// explain.
  String? message;

  /// Hesabe's token for the session. A later check asks Hesabe by it.
  String? token;
  String? reference;

  /// With three decimals, as Hesabe or the server wrote it.
  String? amount;

  /// Hesabe's record as the SDK read it. `null` when Hesabe has none, and for
  /// a saved-card charge, which the SDK takes no part in.
  HesabeTransaction? transaction;

  /// What the server found when it asked Hesabe itself.
  Confirmation? confirmation;

  /// Why the server could not be asked.
  String? confirmationError;

  /// Hesabe's answer to the server's saved-card charge.
  Charge? charge;

  static int _created = 0;

  /// The time to the microsecond and a count, so two records made in the same
  /// instant still differ.
  static String _newID() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_created++}';

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.millisecondsSinceEpoch,
    'flow': flow.toJson(),
    'outcome': outcome.name,
    'message': message,
    'token': token,
    'reference': reference,
    'amount': amount,
    'transaction': transaction?.toJson(),
    'confirmation': confirmation?.toJson(),
    'confirmationError': confirmationError,
    'charge': charge?.toJson(),
  };

  /// Takes what the SDK now says about the same payment.
  void apply(PaymentResult result) {
    switch (result) {
      case PaymentPaid(:final transaction):
        _settle(Outcome.paid, transaction);
      case PaymentCardSaved(:final transaction):
        _settle(Outcome.cardSaved, transaction);
      case PaymentFailed(:final transaction):
        _settle(Outcome.failed, transaction);
      case PaymentPending(:final transaction):
        _settle(Outcome.pending, transaction);
      case PaymentCanceled():
        outcome = Outcome.canceled;
        message = null;
      case PaymentUnconfirmed(:final error):
        outcome = Outcome.unconfirmed;
        message = error.description;
      case PaymentNotStarted(:final error):
        outcome = Outcome.notStarted;
        message = error.description;
    }
  }

  void _settle(Outcome outcome, HesabeTransaction transaction) {
    this.outcome = outcome;
    this.transaction = transaction;
    message = null;
    token = transaction.token ?? token;
    reference = transaction.orderReference ?? reference;
    amount = transaction.amount ?? amount;
  }

  // Method

  /// The method the payment was made with, when the demo can tell. Its logo is
  /// shown beside the result.
  PaymentMethod? get method {
    switch (flow) {
      case CheckoutFlow(methods: [final only]):
        return only;
      case ApplePayFlow():
        return Config.applePayMethod;
      case AddCardFlow() || SavedCardFlow():
        return PaymentMethod.card;
      case CheckoutFlow() || RecoveredFlow():
        break;
    }
    // The customer chose in the list or on Hesabe's page. Hesabe's name for
    // the gateway says which: `KNET`, and `MPGS` or `CYBS` for a card
    // (sandbox, November 2026).
    return switch (transaction?.paymentType?.toUpperCase()) {
      'KNET' => PaymentMethod.knet,
      'MPGS' || 'CYBS' => PaymentMethod.card,
      _ => null,
    };
  }

  // Verification

  /// What the SDK learned from Hesabe on the device, in one line.
  String get sdkReport {
    if (flow is SavedCardFlow) {
      return 'Not involved. Your server charged the card.';
    }
    return switch (outcome) {
      Outcome.paid ||
      Outcome.cardSaved ||
      Outcome.failed ||
      Outcome.pending => transaction?.status ?? 'No status',
      Outcome.canceled => 'No transaction at Hesabe',
      Outcome.unconfirmed => 'Could not ask Hesabe',
      Outcome.notStarted => 'The payment never started',
    };
  }

  /// What the server learned by asking Hesabe itself. `null` until it has
  /// answered.
  String? get serverReport =>
      charge?.status ?? confirmation?.status ?? confirmationError;

  Verdict get verdict {
    final charge = this.charge;
    if (charge != null) {
      final consequence = charge.paid
          ? 'The order can be released.'
          : 'Nothing was charged.';
      return Verdict(
        agrees: null,
        text: 'Hesabe answered your server directly. $consequence',
      );
    }
    final confirmation = this.confirmation;
    if (confirmation == null) {
      return const Verdict(
        agrees: null,
        text:
            'Your server has not confirmed this payment. Do not release the '
            'order.',
      );
    }
    final consequence = confirmation.paid
        ? 'The order can be released.'
        : 'There is nothing to release.';
    final sdkStatus = _sdkStatus;
    if (sdkStatus == null) {
      return Verdict(
        agrees: null,
        text: "Only your server's answer counts here. $consequence",
      );
    }
    return sdkStatus.toUpperCase() == confirmation.status.toUpperCase()
        ? Verdict(agrees: true, text: 'They agree. $consequence')
        : Verdict(
            agrees: false,
            text: "They disagree. Act on your server's answer. $consequence",
          );
  }

  /// Hesabe's status word as the SDK read it, in the server's terms. `null`
  /// when the SDK has nothing to compare.
  String? get _sdkStatus => switch (outcome) {
    Outcome.paid ||
    Outcome.cardSaved ||
    Outcome.failed ||
    Outcome.pending => transaction?.status,
    Outcome.canceled => Confirmation.notFound,
    Outcome.unconfirmed || Outcome.notStarted => null,
  };
}

/// Every result the demo has shown, newest first, kept on the device so an
/// earlier one can be reopened. It tells its listeners when a record changes,
/// and when Hesabe is being asked about one.
final class PaymentHistory extends ChangeNotifier {
  static const _storageKey = 'com.hesabe.demo.paymentHistory';

  /// Enough for a demo. Each record holds Hesabe's answers in full.
  static const _limit = 50;

  List<PaymentRecord> _records = [];

  /// The payments Hesabe is being asked about right now.
  final Set<String> _checking = {};

  List<PaymentRecord> get records => List.unmodifiable(_records);

  Future<void> load() async {
    final text = await SharedPreferencesAsync().getString(_storageKey);
    if (text == null) return;
    try {
      _records = [
        for (final entry in jsonDecode(text) as List<dynamic>)
          PaymentRecord.fromJson(entry as Map<String, dynamic>),
      ];
    } on Object {
      // A history written by another version of the demo. It starts again.
      _records = [];
    }
    notifyListeners();
  }

  PaymentRecord? operator [](String id) =>
      _records.where((record) => record.id == id).firstOrNull;

  bool isChecking(String id) => _checking.contains(id);

  void setChecking(String id, bool isChecking) {
    isChecking ? _checking.add(id) : _checking.remove(id);
    notifyListeners();
  }

  void add(PaymentRecord record) {
    _records = [record, ..._records.take(_limit - 1)];
    _save();
  }

  /// Changes one record in place. Nothing happens when it is no longer kept.
  void update(String id, void Function(PaymentRecord record) change) {
    final record = this[id];
    if (record == null) return;
    change(record);
    _save();
  }

  void clear() {
    _records = [];
    _save();
  }

  void _save() {
    notifyListeners();
    SharedPreferencesAsync().setString(
      _storageKey,
      jsonEncode([for (final record in _records) record.toJson()]),
    );
  }
}
