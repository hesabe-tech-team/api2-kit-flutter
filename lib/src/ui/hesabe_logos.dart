import 'package:flutter/widgets.dart';

import '../payment_method.dart';

/// Hesabe's logos for payment methods, each on a white badge so it reads the
/// same in light and dark mode. The method list shows them, and your own
/// screens can too, with [HesabeMethodLogo].
///
/// A logo is fetched once from `PaymentMethod.logoURL` and kept in Flutter's
/// image cache while the app runs. The request carries nothing about the
/// payment or the customer.
abstract final class HesabeLogos {
  /// The size of a badge, in logical pixels.
  static const badgeSize = Size(46, 30);

  /// Starts fetching the logos of [methods], so they are there when a list
  /// shows them. A logo Hesabe does not have is skipped without a report.
  static void prefetch(List<PaymentMethod> methods, BuildContext context) {
    for (final method in methods) {
      precacheImage(_image(method), context, onError: (_, _) {});
    }
  }

  static ImageProvider _image(PaymentMethod method) =>
      NetworkImage(method.logoURL.toString());
}

/// A payment method's logo for your own buttons and rows: the badge the method
/// list shows. It keeps the badge's room while the logo is fetched, and when
/// Hesabe has none.
final class HesabeMethodLogo extends StatelessWidget {
  const HesabeMethodLogo(this.method, {super.key});

  final PaymentMethod method;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: HesabeLogos.badgeSize,
      // The method's name is beside it.
      child: ExcludeSemantics(
        child: Image(
          image: HesabeLogos._image(method),
          fit: BoxFit.contain,
          // A white rounded tile with the logo fitted inside it. Hesabe's
          // logos come in every size and shape, and several are dark artwork
          // on a clear background.
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame == null) return const SizedBox.shrink();
            return DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0x26000000)),
              ),
              child: Padding(padding: const EdgeInsets.all(4), child: child),
            );
          },
          // No logo for this method, or no network: the name stands alone.
          errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
