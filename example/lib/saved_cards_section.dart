// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hesabe/hesabe_ui.dart';

import 'pay_button.dart';

/// The customer's saved cards: pay with one, remove one, add one. The cards
/// belong to your server, so every action here is a request to it, and each
/// shows a spinner on the row it was asked from.
final class SavedCardsSection extends StatefulWidget {
  const SavedCardsSection({
    super.key,
    required this.cards,
    required this.loadError,
    required this.busyCard,
    required this.isAdding,
    required this.isEnabled,
    required this.onPay,
    required this.onRemove,
    required this.onAdd,
    required this.onReload,
  });

  /// `null` until the server has answered.
  final List<HesabeSavedCard>? cards;

  /// Why the list could not be read.
  final String? loadError;

  /// The card being charged or removed.
  final int? busyCard;

  /// True while the session for a new card is being created.
  final bool isAdding;

  /// False while anything is in flight: no row takes a tap.
  final bool isEnabled;
  final ValueChanged<HesabeSavedCard> onPay;
  final ValueChanged<HesabeSavedCard> onRemove;
  final VoidCallback onAdd;
  final VoidCallback onReload;

  @override
  State<SavedCardsSection> createState() => _SavedCardsSectionState();
}

final class _SavedCardsSectionState extends State<SavedCardsSection> {
  /// Editing swaps "tap to pay" for a Remove button on every card.
  bool _isEditing = false;

  @override
  void didUpdateWidget(SavedCardsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // An empty list has no Done button to leave editing with.
    if (widget.cards?.isEmpty ?? true) _isEditing = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final cards = widget.cards;
    final loadError = widget.loadError;

    return Section(
      header: 'Saved cards',
      headerAction: cards != null && cards.isNotEmpty
          ? TextButton(
              onPressed: () => setState(() => _isEditing = !_isEditing),
              child: Text(_isEditing ? 'Done' : 'Edit'),
            )
          : null,
      footer:
          'Tap a card to pay with it. The server charges it: no page, no 3-D '
          'Secure.',
      children: [
        if (cards != null) ...[
          if (cards.isEmpty)
            ListTile(
              title: Text(
                'No saved cards yet. Add one to pay without typing it again.',
                style: secondary,
              ),
            ),
          for (final card in cards) _row(card),
        ] else if (loadError != null) ...[
          ListTile(title: Text(loadError, style: secondary)),
          ListTile(
            title: const Text('Try again'),
            onTap: widget.isEnabled ? widget.onReload : null,
          ),
        ] else
          const ListTile(
            title: Text('Loading your cards…'),
            trailing: SmallSpinner(),
          ),
        PayButton(
          title: 'Add a card',
          isBusy: widget.isAdding,
          onTap: widget.isEnabled ? widget.onAdd : null,
        ),
      ],
    );
  }

  /// One saved card: Hesabe's card logo, the scheme and the last four digits,
  /// then the expiry.
  Widget _row(HesabeSavedCard card) {
    final isBusy = widget.busyCard == card.id;
    return ListTile(
      leading: const HesabeMethodLogo(PaymentMethod.card),
      title: Text(card.displayName),
      subtitle: Text('Expires ${card.expiry}'),
      onTap: widget.isEnabled && !_isEditing ? () => widget.onPay(card) : null,
      trailing: isBusy
          ? const SmallSpinner()
          : _isEditing
          ? TextButton(
              onPressed: widget.isEnabled ? () => widget.onRemove(card) : null,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Remove'),
            )
          : null,
    );
  }
}
