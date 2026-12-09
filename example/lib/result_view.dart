// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hesabe/hesabe_ui.dart';

import 'pay_button.dart';
import 'payment_record.dart';

/// The screen every payment ends on: how it ended, what Hesabe recorded,
/// whether the server agrees, and Hesabe's answers in full.
final class ResultView extends StatelessWidget {
  const ResultView({
    super.key,
    required this.history,
    required this.recordID,
    this.onRetry,
    this.onCheckAgain,
  });

  /// The record is read from here on every change, so the server's answer
  /// appears when it arrives.
  final PaymentHistory history;
  final String recordID;

  /// Starts the same payment again with a new session. `null` when the home
  /// screen is where it starts again.
  final VoidCallback? onRetry;

  /// Asks Hesabe again, from the device and from the server. `null` when there
  /// is no token to ask by.
  final VoidCallback? onCheckAgain;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Result')),
      body: ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          final record = history[recordID];
          if (record == null) return const SizedBox.shrink();
          final isChecking = history.isChecking(recordID);
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Section(children: [_header(context, record)]),
              Section(
                header: 'Payment details',
                children: _rows(context, _paymentDetails(record)),
              ),
              Section(
                header: 'Bank and gateway details',
                children: _rows(
                  context,
                  _gatewayDetails(record),
                  whenEmpty: 'Hesabe has no transaction for this session.',
                ),
              ),
              Section(
                header: 'Verification',
                children: _verification(context, record, isChecking),
              ),
              Section(
                header: 'Raw response',
                children: _rawResponses(context, record),
              ),
              Section(children: _actions(context, record, isChecking)),
            ],
          );
        },
      ),
    );
  }

  // Status

  Widget _header(BuildContext context, PaymentRecord record) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: MergeSemantics(
        child: Column(
          spacing: 8,
          children: [
            Icon(record.outcome.icon, size: 56, color: record.outcome.color),
            Text(
              record.outcome.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              record.outcome.meaning,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Details

  List<_Detail> _paymentDetails(PaymentRecord record) {
    final amount = record.amount;
    final flow = record.flow;
    return [
      _Detail('Amount', amount == null ? null : 'KWD $amount'),
      _Detail(
        'Method',
        record.transaction?.paymentType ?? record.method?.displayName,
        logo: record.method,
      ),
      _Detail(
        'Card',
        record.transaction?.maskedCard ??
            (flow is SavedCardFlow ? flow.name : null),
      ),
      _Detail('Order reference', record.reference),
      _Detail(
        'Payment ID',
        record.transaction?.paymentID ?? record.charge?.paymentId,
      ),
      _Detail(
        'Transaction ID',
        record.transaction?.transactionID ?? record.charge?.transactionId,
      ),
      _Detail('Payment token', record.token),
      // Hesabe's own clock, which is Kuwait time with no zone.
      _Detail(
        'Date and time',
        record.transaction?.datetime ?? record.charge?.paidOn,
      ),
      _Detail('Started with', record.flow.title),
    ];
  }

  List<_Detail> _gatewayDetails(PaymentRecord record) => [
    _Detail('Status', record.transaction?.status),
    _Detail('Result code', record.charge?.status),
    _Detail('Auth code', record.transaction?.authCode ?? record.charge?.auth),
    _Detail('Track ID', record.transaction?.trackID ?? record.charge?.trackId),
    _Detail('Terminal', record.transaction?.terminal),
    _Detail('Card type', record.transaction?.cardType),
    _Detail('Response message', record.message),
  ];

  /// One row for each detail Hesabe gave a value for.
  List<Widget> _rows(
    BuildContext context,
    List<_Detail> details, {
    String? whenEmpty,
  }) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final known = [
      for (final detail in details)
        if ((detail.value ?? '').isNotEmpty) detail,
    ];
    return [
      if (known.isEmpty && whenEmpty != null)
        ListTile(
          title: Text(whenEmpty, style: TextStyle(color: secondary)),
        ),
      for (final detail in known)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              Text(detail.label),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    if (detail.logo case final logo?) HesabeMethodLogo(logo),
                    Flexible(
                      child: SelectableText(
                        detail.value ?? '',
                        textAlign: TextAlign.end,
                        style: TextStyle(color: secondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }

  // Verification

  /// The SDK's answer travelled through the customer's device. The server's
  /// did not, so the two are shown apart and only the server's may release an
  /// order.
  List<Widget> _verification(
    BuildContext context,
    PaymentRecord record,
    bool isChecking,
  ) {
    const serverTitle = 'What the server confirmed with Hesabe';
    final answer = record.serverReport;
    final verdict = record.verdict;
    final color = switch (verdict.agrees) {
      true => Colors.green,
      false => Theme.of(context).colorScheme.error,
      null => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return [
      _report(context, 'What the SDK reported', record.sdkReport),
      if (answer != null)
        _report(context, serverTitle, answer)
      else if (isChecking)
        const ListTile(title: Text(serverTitle), trailing: SmallSpinner())
      else
        _report(context, serverTitle, 'Not asked: there is no token to ask by'),
      ListTile(
        leading: Icon(switch (verdict.agrees) {
          true => Icons.verified,
          false => Icons.warning,
          null => Icons.info_outline,
        }, color: color),
        title: Text(verdict.text, style: TextStyle(color: color)),
      ),
    ];
  }

  Widget _report(BuildContext context, String title, String answer) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            title,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(answer, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }

  // Raw response

  List<Widget> _rawResponses(BuildContext context, PaymentRecord record) {
    final serverAnswer =
        record.confirmation?.transaction?.rawJSON ?? record.charge?.raw;
    final answers = [
      if (record.transaction?.rawJSON case final json?)
        _RawResponse(title: "Hesabe's answer to the SDK", json: json),
      if (serverAnswer != null)
        _RawResponse(
          title: "Hesabe's answer to the server",
          json: serverAnswer,
        ),
    ];
    if (answers.isNotEmpty) return answers;
    return [
      ListTile(
        title: Text(
          'Hesabe sent nothing about this payment.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ];
  }

  // Actions

  List<Widget> _actions(
    BuildContext context,
    PaymentRecord record,
    bool isChecking,
  ) {
    final onRetry = this.onRetry;
    final onCheckAgain = this.onCheckAgain;
    return [
      ...switch (record.outcome) {
        Outcome.paid || Outcome.cardSaved => const <Widget>[],
        Outcome.failed || Outcome.canceled || Outcome.notStarted => [
          if (onRetry != null)
            ListTile(title: const Text('Try again'), onTap: onRetry),
        ],
        Outcome.pending || Outcome.unconfirmed => [
          if (onCheckAgain != null)
            PayButton(
              title: 'Check status again',
              isBusy: isChecking,
              onTap: isChecking ? null : onCheckAgain,
            ),
        ],
      },
      ListTile(
        title: const Text('Done'),
        onTap: () => Navigator.of(context).pop(),
      ),
    ];
  }
}

/// One labelled value. Those Hesabe gave nothing for are left off the screen.
final class _Detail {
  const _Detail(this.label, this.value, {this.logo});

  final String label;
  final String? value;

  /// The payment method whose logo sits beside the value.
  final PaymentMethod? logo;
}

/// One of Hesabe's answers as JSON, folded away until a developer asks for it.
final class _RawResponse extends StatelessWidget {
  const _RawResponse({required this.title, required this.json});

  final String title;
  final String json;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: Text(title),
      shape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: json)),
          child: const Text('Copy'),
        ),
        SelectableText(
          json,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ],
    );
  }
}

/// How each result looks.
extension OutcomeLook on Outcome {
  String get title => switch (this) {
    Outcome.paid => 'Payment successful',
    Outcome.cardSaved => 'Card saved',
    Outcome.failed => 'Payment failed',
    Outcome.pending => 'Pending',
    Outcome.canceled => 'Canceled',
    Outcome.unconfirmed => 'Could not confirm',
    Outcome.notStarted => 'Could not start',
  };

  IconData get icon => switch (this) {
    Outcome.paid => Icons.check_circle,
    Outcome.cardSaved => Icons.credit_score,
    Outcome.failed => Icons.cancel,
    Outcome.pending => Icons.watch_later,
    Outcome.canceled => Icons.remove_circle,
    Outcome.unconfirmed => Icons.help,
    Outcome.notStarted => Icons.warning,
  };

  Color get color => switch (this) {
    Outcome.paid => Colors.green,
    Outcome.cardSaved => Colors.blue,
    Outcome.failed => Colors.red,
    Outcome.pending => Colors.orange,
    Outcome.canceled => Colors.grey,
    Outcome.unconfirmed => Colors.purple,
    Outcome.notStarted => Colors.brown,
  };

  /// What the result means for the customer's money.
  String get meaning => switch (this) {
    Outcome.paid => 'Hesabe confirms the payment.',
    Outcome.cardSaved => 'Hesabe stored the card and charged nothing.',
    Outcome.failed =>
      'Hesabe recorded the attempt and it did not go through. Nothing was '
          'charged.',
    Outcome.pending =>
      'Hesabe has the payment and has not settled it. Do not pay again yet.',
    Outcome.canceled =>
      'The payment was closed and Hesabe has no transaction. Nothing was '
          'charged.',
    Outcome.unconfirmed =>
      'Hesabe could not be asked how it ended. The customer may have been '
          'charged.',
    Outcome.notStarted => 'The payment never started. Nothing was charged.',
  };
}
