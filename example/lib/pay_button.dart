// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hesabe/hesabe_ui.dart';

/// A row that starts something on a server and says so at once: the spinner is
/// inside the row from the tap, so the customer never wonders whether the tap
/// worked.
///
/// The view that owns it disables it while anything is in flight, which is
/// what keeps a second tap from starting a second payment.
final class PayButton extends StatelessWidget {
  const PayButton({
    super.key,
    required this.title,
    this.caption,
    this.logos = const [],
    required this.isBusy,
    required this.onTap,
  });

  final String title;

  /// One line under the title saying what the button does.
  final String? caption;

  /// The methods the button pays with. Their logos close the row.
  final List<PaymentMethod> logos;
  final bool isBusy;

  /// `null` while the row takes no taps.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final caption = this.caption;
    return ListTile(
      title: Text(title),
      subtitle: caption == null ? null : Text(caption),
      enabled: onTap != null || isBusy,
      onTap: onTap,
      // The spinner takes the logos' place, so the row never outgrows the
      // screen.
      trailing: isBusy
          ? const SmallSpinner()
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [for (final method in logos) HesabeMethodLogo(method)],
            ),
    );
  }
}

/// The spinner of a row that is waiting for a server.
final class SmallSpinner extends StatelessWidget {
  const SmallSpinner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2.5),
  );
}

/// A group of rows under a heading, with a note below it: the demo's screens
/// are lists of these.
final class Section extends StatelessWidget {
  const Section({
    super.key,
    this.header,
    this.headerAction,
    this.footer,
    required this.children,
  });

  final String? header;

  /// A small button at the end of the heading.
  final Widget? headerAction;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final header = this.header;
    final footer = this.footer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      header,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  ?headerAction,
                ],
              ),
            ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, child) in children.indexed) ...[
                  if (index > 0) const Divider(height: 1, indent: 16),
                  child,
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, top: 6),
              child: Text(footer, style: note),
            ),
        ],
      ),
    );
  }
}
