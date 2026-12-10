// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'payment_record.dart';
import 'result_view.dart';

/// Every result the demo has shown, newest first. A row reopens its result
/// screen.
final class HistoryView extends StatelessWidget {
  const HistoryView({super.key, required this.history, required this.onOpen});

  final PaymentHistory history;

  /// Opens the result screen of a record.
  final ValueChanged<PaymentRecord> onOpen;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final records = history.records;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Payment history'),
            actions: [
              TextButton(
                onPressed: records.isEmpty ? null : history.clear,
                child: const Text('Clear'),
              ),
            ],
          ),
          body: records.isEmpty
              ? const _Empty()
              : ListView.separated(
                  itemCount: records.length,
                  separatorBuilder: (context, _) =>
                      const Divider(height: 1, indent: 72),
                  itemBuilder: (context, index) {
                    final record = records[index];
                    return ListTile(
                      leading: Icon(
                        record.outcome.icon,
                        color: record.outcome.color,
                        size: 32,
                      ),
                      title: Text(record.outcome.title),
                      subtitle: Text(_summary(context, record)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onOpen(record),
                    );
                  },
                ),
        );
      },
    );
  }

  /// `KNET · KWD 0.250 · 3 Dec 2026 at 14:02`
  String _summary(BuildContext context, PaymentRecord record) {
    final localizations = MaterialLocalizations.of(context);
    final amount = record.amount;
    return [
      record.flow.title,
      if (amount != null) 'KWD $amount',
      '${localizations.formatMediumDate(record.date)} at '
          '${TimeOfDay.fromDateTime(record.date).format(context)}',
    ].join(' · ');
  }
}

final class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(
              Icons.schedule,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            Text('No payments yet', style: theme.textTheme.titleLarge),
            Text(
              'Every result is kept here, so it can be opened again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
