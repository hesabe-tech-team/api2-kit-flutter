import 'dart:async';

// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hesabe/hesabe_ui.dart';

import 'config.dart';
import 'history_view.dart';
import 'pay_button.dart';
import 'payment_record.dart';
import 'result_view.dart';
import 'sandbox_merchant_server.dart';
import 'saved_cards_section.dart';

/// What the home screen is waiting for. It puts the spinner on the control
/// that was tapped and keeps every other control from starting a second
/// payment.
sealed class _Busy {
  const _Busy();
}

/// From the tap on a pay button, or from the authorisation in the Apple Pay
/// sheet, until that payment has a result.
final class _Paying extends _Busy {
  const _Paying(this.flow);

  final PaymentFlow flow;
}

final class _Charging extends _Busy {
  const _Charging(this.cardID);

  final int cardID;
}

final class _Removing extends _Busy {
  const _Removing(this.cardID);

  final int cardID;
}

/// One product, a quantity, and every way of paying for it the SDK offers.
/// Every payment ends on `ResultView`, and every result stays in the payment
/// history.
final class CheckoutView extends StatefulWidget {
  const CheckoutView({super.key});

  @override
  State<CheckoutView> createState() => _CheckoutViewState();
}

final class _CheckoutViewState extends State<CheckoutView> {
  /// Stands in for your server. In your app each of these calls goes to your
  /// own server over HTTPS, and the keys stay there.
  static const _server = SandboxMerchantServer();

  final _history = PaymentHistory();
  final _sheet = HesabeCheckoutSheet(configuration: Config.hesabe);

  int _quantity = 1;

  /// Asks the server for a session whose card form offers to save the card.
  bool _offersCardSaving = false;
  _Busy? _busy;

  /// The order behind the Apple Pay button. A session is single use, so the
  /// button gets a new one whenever the quantity changes or a payment ends.
  Order? _applePayOrder;
  int _applePayRound = 0;

  /// The customer's saved cards, as the server lists them. `null` until it
  /// answers.
  List<HesabeSavedCard>? _cards;
  String? _cardsError;

  int get _total => Config.unitPrice * _quantity;

  bool get _showsApplePay =>
      Config.applePayPage != null &&
      Theme.of(context).platform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    unawaited(_history.load().then((_) => _recover()));
    unawaited(_loadCards());
    unawaited(_prepareApplePay());
  }

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isIdle = _busy == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Hesabe Demo')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Section(
            header: 'Your order',
            children: [
              ListTile(
                title: Text('Sticker pack × $_quantity'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'One fewer',
                      icon: const Icon(Icons.remove),
                      onPressed: isIdle && _quantity > 1
                          ? () => _setQuantity(_quantity - 1)
                          : null,
                    ),
                    IconButton(
                      tooltip: 'One more',
                      icon: const Icon(Icons.add),
                      onPressed: isIdle && _quantity < 20
                          ? () => _setQuantity(_quantity + 1)
                          : null,
                    ),
                  ],
                ),
              ),
              ListTile(
                title: const Text('Total'),
                trailing: Text(
                  'KWD ${hesabeAmount(_total)}',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ],
          ),
          Section(
            header: 'Pay',
            footer: "A card is entered in Hesabe's card form, inside the app.",
            children: [
              if (_showsApplePay) _applePayButton(),
              _payButton(
                'Choose a method',
                methods: const [
                  PaymentMethod.knet,
                  PaymentMethod.card,
                  PaymentMethod.amex,
                ],
              ),
              _payButton('KNET', methods: const [PaymentMethod.knet]),
              _payButton('Card', methods: const [PaymentMethod.card]),
              _payButton(
                'Indirect Method',
                methods: const [],
                caption:
                    "Opens Hesabe's hosted payment page, where the customer "
                    'chooses the method.',
              ),
              SwitchListTile(
                title: const Text('Offer to save the card'),
                value: _offersCardSaving,
                onChanged: isIdle
                    ? (value) => setState(() => _offersCardSaving = value)
                    : null,
              ),
            ],
          ),
          SavedCardsSection(
            cards: _cards,
            loadError: _cardsError,
            busyCard: switch (_busy) {
              _Charging(:final cardID) || _Removing(:final cardID) => cardID,
              _Paying() || null => null,
            },
            isAdding: _isPaying(const PaymentFlow.addCard()),
            isEnabled: isIdle,
            onPay: _askToCharge,
            onRemove: _askToRemove,
            onAdd: () => _start(const PaymentFlow.addCard()),
            onReload: _loadCards,
          ),
          ListenableBuilder(
            listenable: _history,
            builder: (context, _) => Section(
              children: [
                ListTile(
                  title: const Text('Payment history'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Text('${_history.records.length}'),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: _openHistory,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _setQuantity(int quantity) {
    setState(() => _quantity = quantity);
    unawaited(_prepareApplePay());
  }

  bool _isPaying(PaymentFlow flow) => switch (_busy) {
    _Paying(flow: final paying) => paying == flow,
    _ => false,
  };

  // Checkout sheet

  Widget _payButton(
    String title, {
    required List<PaymentMethod> methods,
    String? caption,
  }) {
    final flow = PaymentFlow.checkout(methods);
    return PayButton(
      title: title,
      caption: caption,
      logos: methods,
      isBusy: _isPaying(flow),
      onTap: _busy == null ? () => _start(flow) : null,
    );
  }

  /// Asks the server for a session and hands it to the checkout sheet. The
  /// spinner is on the button from the tap until the payment has a result, so
  /// no payment can be started twice.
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

  /// A payment that did not go through starts again with a new session: a
  /// session is single use. Apple Pay and a saved card start again from the
  /// home screen.
  VoidCallback? _retry(PaymentRecord record) => switch (record.flow) {
    CheckoutFlow() || AddCardFlow() => () {
      Navigator.of(context).popUntil((route) => route.isFirst);
      _start(record.flow);
    },
    ApplePayFlow() || SavedCardFlow() || RecoveredFlow() => null,
  };

  // Apple Pay

  Widget _applePayButton() {
    final order = _applePayOrder;
    if (order == null) {
      return const Padding(
        padding: EdgeInsets.all(15),
        child: Center(child: SmallSpinner()),
      );
    }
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
  }

  Future<void> _prepareApplePay() async {
    if (Config.applePayPage == null) return;
    final round = ++_applePayRound;
    if (_applePayOrder != null) setState(() => _applePayOrder = null);
    try {
      final order = await _server.createSession(quantity: _quantity);
      if (mounted && round == _applePayRound) {
        setState(() => _applePayOrder = order);
      }
    } on MerchantServerError catch (error) {
      if (!mounted || round != _applePayRound) return;
      _showFailure(
        title: 'Could not prepare Apple Pay',
        message: error.description,
        retry: _prepareApplePay,
      );
    }
  }

  // Saved cards

  Future<void> _loadCards() async {
    try {
      final cards = await _server.savedCards();
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _cardsError = null;
      });
    } on MerchantServerError catch (error) {
      if (!mounted) return;
      // A list that was read once stays on screen: paying with a card still
      // works.
      setState(() => _cardsError = _cards == null ? error.description : null);
    }
  }

  /// "Pay KWD 0.250 with Mastercard •••• 0008?"
  Future<void> _askToCharge(HesabeSavedCard card) async {
    final confirmed = await _ask(
      'Pay KWD ${hesabeAmount(_total)} with ${card.displayName}?',
      action: 'Pay',
    );
    if (confirmed) unawaited(_charge(card));
  }

  Future<void> _askToRemove(HesabeSavedCard card) async {
    final confirmed = await _ask(
      'Remove ${card.displayName}?',
      action: 'Remove card',
      isDestructive: true,
    );
    if (confirmed) unawaited(_remove(card));
  }

  Future<void> _charge(HesabeSavedCard card) async {
    setState(() => _busy = _Charging(card.id));
    PaymentRecord record;
    try {
      record = PaymentRecord.charge(
        await _server.charge(card, quantity: _quantity),
        card: card,
      );
    } on MerchantServerError catch (error) {
      record = PaymentRecord.unansweredCharge(
        card: card,
        error: error.description,
      );
    }
    if (!mounted) return;
    setState(() => _busy = null);
    _show(record);
  }

  Future<void> _remove(HesabeSavedCard card) async {
    setState(() => _busy = _Removing(card.id));
    try {
      await _server.remove(card);
    } on MerchantServerError catch (error) {
      if (mounted) {
        _showFailure(
          title: 'Could not remove the card',
          message: error.description,
          retry: () => _remove(card),
        );
      }
    }
    if (!mounted) return;
    setState(() => _busy = null);
    await _loadCards();
  }

  // Results

  /// Opens the result screen for a payment that has ended, then has the
  /// server ask Hesabe about it.
  void _show(PaymentRecord record) {
    _history.add(record);
    Navigator.of(context).popUntil((route) => route.isFirst);
    _open(record);
    unawaited(() async {
      await _verify(record.id);
      // A payment can save a card, and a charge can be a card's last.
      await _loadCards();
    }());
  }

  void _open(PaymentRecord record) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ResultView(
          history: _history,
          recordID: record.id,
          onRetry: _retry(record),
          onCheckAgain: record.token == null
              ? null
              : () => _checkAgain(record.id),
        ),
      ),
    );
  }

  void _openHistory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => HistoryView(history: _history, onOpen: _open),
      ),
    );
  }

  /// Has the server ask Hesabe about a payment. What the SDK reported
  /// travelled through the customer's device, so only this answer may release
  /// an order.
  Future<void> _verify(String id) async {
    // A saved-card charge is already the server's own answer from Hesabe.
    final record = _history[id];
    final token = record?.token;
    if (record == null || record.charge != null || token == null) return;
    _history.setChecking(id, true);
    try {
      final confirmation = await _server.confirm(token: token);
      _history.update(id, (record) {
        record.confirmation = confirmation;
        record.confirmationError = null;
      });
    } on MerchantServerError catch (error) {
      _history.update(id, (record) {
        record.confirmation = null;
        record.confirmationError = error.description;
      });
    } finally {
      _history.setChecking(id, false);
    }
  }

  /// "Check status again": asks Hesabe from the device, then from the server.
  Future<void> _checkAgain(String id) async {
    final token = _history[id]?.token;
    if (token == null) return;
    _history.setChecking(id, true);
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
    _history.update(id, (record) => record.apply(result));
    await _verify(id);
    if (mounted) await _loadCards();
  }

  /// A customer can pay in a banking app and never come back, and the system
  /// can close the app during 3-D Secure. Hesabe is asked at every launch,
  /// and a payment it has settled since opens as a result.
  Future<void> _recover() async {
    final settled = await HesabeClient(
      environment: Config.environment,
    ).recoverPayments();
    if (settled.isEmpty || !mounted) return;
    final records = [
      for (final result in settled)
        PaymentRecord.result(result, flow: const PaymentFlow.recovered()),
    ];
    records.forEach(_history.add);
    final isHome = ModalRoute.of(context)?.isCurrent ?? false;
    if (isHome && _busy == null) _open(records.last);
    for (final record in records) {
      await _verify(record.id);
    }
    if (mounted) await _loadCards();
  }

  // Dialogs

  /// A question with one action and Cancel. True when the action was chosen.
  Future<bool> _ask(
    String question, {
    required String action,
    bool isDestructive = false,
  }) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(question),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: isDestructive
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  )
                : null,
            child: Text(action),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  /// A step that failed before any payment existed, and a way to run it
  /// again.
  void _showFailure({
    required String title,
    required String message,
    required VoidCallback retry,
  }) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              retry();
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
