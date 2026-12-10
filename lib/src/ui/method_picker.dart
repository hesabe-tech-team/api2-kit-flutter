import 'package:flutter/widgets.dart';

import '../payment_method.dart';
import 'hesabe_logos.dart';
import 'sheet_chrome.dart';

/// The list of payment methods, drawn by the SDK and shown when the app offers
/// more than one. Each row is the method's name beside Hesabe's logo for it,
/// under the amount.
final class MethodPicker extends StatefulWidget {
  const MethodPicker({
    super.key,
    required this.methods,
    required this.amount,
    required this.onChoice,
  });

  final List<PaymentMethod> methods;

  /// The amount as Hesabe writes it, `KWD 1.000`, above the rows.
  final String amount;

  /// Called once, with the method tapped.
  final ValueChanged<PaymentMethod> onChoice;

  @override
  State<MethodPicker> createState() => _MethodPickerState();
}

final class _MethodPickerState extends State<MethodPicker> {
  PaymentMethod? _chosen;

  void _choose(PaymentMethod method) {
    // The row answers the tap at once, and no second row can be tapped while
    // the payment page takes the list's place.
    setState(() => _chosen = method);
    widget.onChoice(method);
  }

  @override
  Widget build(BuildContext context) {
    final palette = SheetTheme.of(context);
    final methods = widget.methods;

    return ColoredBox(
      color: palette.groupedBackground,
      child: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
              child: Text(
                widget.amount,
                style: palette.body.copyWith(
                  fontSize: 15,
                  color: palette.secondaryLabel,
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: palette.cell,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, method) in methods.indexed) ...[
                      if (index > 0)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 74),
                          child: SizedBox(
                            height: 0.5,
                            child: ColoredBox(color: palette.separator),
                          ),
                        ),
                      _Row(
                        method: method,
                        isChosen: _chosen == method,
                        onTap: _chosen == null ? () => _choose(method) : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _Row extends StatelessWidget {
  const _Row({
    required this.method,
    required this.isChosen,
    required this.onTap,
  });

  final PaymentMethod method;
  final bool isChosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                HesabeMethodLogo(method),
                const SizedBox(width: 12),
                Expanded(child: Text(method.displayName)),
                const SizedBox(width: 12),
                if (isChosen) const Spinner(size: 20) else const Chevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
