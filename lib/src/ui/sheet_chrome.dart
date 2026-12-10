import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The colours and the text style of the SDK's own screens.
///
/// The SDK draws with `package:flutter/widgets.dart` alone, so it fits an app
/// on either Material library, on Cupertino or on a design system of its own,
/// and takes nothing from the app's theme. These are the platform's plain
/// system colours, light and dark.
@immutable
final class SheetPalette {
  const SheetPalette._({
    required this.brightness,
    required this.accent,
    required this.background,
    required this.groupedBackground,
    required this.cell,
    required this.label,
    required this.secondaryLabel,
    required this.separator,
    required this.success,
    required this.warning,
  });

  factory SheetPalette(Brightness brightness, {Color? accent}) =>
      brightness == Brightness.dark
      ? SheetPalette._(
          brightness: brightness,
          accent: accent ?? const Color(0xFF0A84FF),
          background: const Color(0xFF1C1C1E),
          groupedBackground: const Color(0xFF1C1C1E),
          cell: const Color(0xFF2C2C2E),
          label: const Color(0xFFFFFFFF),
          secondaryLabel: const Color(0x99EBEBF5),
          separator: const Color(0x99545458),
          success: const Color(0xFF30D158),
          warning: const Color(0xFFFF9F0A),
        )
      : SheetPalette._(
          brightness: brightness,
          accent: accent ?? const Color(0xFF007AFF),
          background: const Color(0xFFFFFFFF),
          groupedBackground: const Color(0xFFF2F2F7),
          cell: const Color(0xFFFFFFFF),
          label: const Color(0xFF000000),
          secondaryLabel: const Color(0x993C3C43),
          separator: const Color(0x4A3C3C43),
          success: const Color(0xFF34C759),
          warning: const Color(0xFFFF9500),
        );

  final Brightness brightness;
  final Color accent;
  final Color background;
  final Color groupedBackground;
  final Color cell;
  final Color label;
  final Color secondaryLabel;
  final Color separator;
  final Color success;
  final Color warning;

  /// The style every text of the SDK starts from. It inherits nothing: under a
  /// Material app, text outside a `Material` widget is otherwise drawn with
  /// the framework's red and yellow error style.
  TextStyle get body => TextStyle(
    inherit: false,
    color: label,
    fontSize: 17,
    height: 1.3,
    fontWeight: FontWeight.w400,
    fontFamily: defaultTargetPlatform == TargetPlatform.iOS
        ? 'CupertinoSystemText'
        : null,
    decoration: TextDecoration.none,
    textBaseline: TextBaseline.alphabetic,
  );

  TextStyle get headline => body.copyWith(fontWeight: FontWeight.w600);

  @override
  bool operator ==(Object other) =>
      other is SheetPalette &&
      other.brightness == brightness &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(brightness, accent);
}

/// Hands the palette to every widget of the sheet, and sets the text style and
/// the direction they are drawn in.
final class SheetTheme extends InheritedWidget {
  SheetTheme({
    super.key,
    required this.palette,
    required TextDirection textDirection,
    required Widget child,
  }) : super(
         child: Directionality(
           textDirection: textDirection,
           child: DefaultTextStyle(style: palette.body, child: child),
         ),
       );

  final SheetPalette palette;

  static SheetPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetTheme>()!.palette;

  @override
  bool updateShouldNotify(SheetTheme oldWidget) => oldWidget.palette != palette;
}

/// A turning arc: the SDK's loader. It turns for as long as it is on screen.
final class Spinner extends StatefulWidget {
  const Spinner({super.key, this.size = 36, this.color});

  /// 36 for the full-screen loader, 20 inside the bar and inside a row.
  final double size;
  final Color? color;

  @override
  State<Spinner> createState() => _SpinnerState();
}

final class _SpinnerState extends State<Spinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? SheetTheme.of(context).secondaryLabel;
    return Semantics(
      // The line of text under it says what is being waited for.
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: widget.size,
        child: RotationTransition(
          turns: _turn,
          child: CustomPaint(painter: _ArcPainter(color)),
        ),
      ),
    );
  }
}

final class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide / 9;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      (Offset.zero & size).deflate(stroke / 2),
      0,
      math.pi * 1.5,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) => oldDelegate.color != color;
}

/// The mark of a settled payment: a tick on green, or an exclamation mark on
/// orange.
final class ResultIcon extends StatelessWidget {
  const ResultIcon({super.key, required this.succeeded});

  final bool succeeded;

  @override
  Widget build(BuildContext context) {
    final palette = SheetTheme.of(context);
    return SizedBox.square(
      dimension: 60,
      child: CustomPaint(
        painter: _ResultPainter(
          succeeded: succeeded,
          color: succeeded ? palette.success : palette.warning,
        ),
      ),
    );
  }
}

final class _ResultPainter extends CustomPainter {
  const _ResultPainter({required this.succeeded, required this.color});

  final bool succeeded;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.drawCircle(
      size.center(Offset.zero),
      side / 2,
      Paint()..color = color,
    );

    final mark = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.09
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (succeeded) {
      canvas.drawPath(
        Path()
          ..moveTo(side * 0.29, side * 0.52)
          ..lineTo(side * 0.44, side * 0.67)
          ..lineTo(side * 0.72, side * 0.36),
        mark,
      );
    } else {
      canvas.drawLine(
        Offset(side * 0.5, side * 0.27),
        Offset(side * 0.5, side * 0.56),
        mark,
      );
      canvas.drawCircle(
        Offset(side * 0.5, side * 0.73),
        side * 0.055,
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(_ResultPainter oldDelegate) =>
      oldDelegate.succeeded != succeeded || oldDelegate.color != color;
}

/// The arrow at the end of a row. It points the way the text runs.
final class Chevron extends StatelessWidget {
  const Chevron({super.key});

  @override
  Widget build(BuildContext context) {
    final rightToLeft = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      width: 8,
      height: 14,
      child: CustomPaint(
        painter: _ChevronPainter(
          color: SheetTheme.of(context).secondaryLabel,
          rightToLeft: rightToLeft,
        ),
      ),
    );
  }
}

final class _ChevronPainter extends CustomPainter {
  const _ChevronPainter({required this.color, required this.rightToLeft});

  final Color color;
  final bool rightToLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final near = rightToLeft ? size.width - 1 : 1.0;
    final far = rightToLeft ? 1.0 : size.width - 1;
    canvas.drawPath(
      Path()
        ..moveTo(near, 1)
        ..lineTo(far, size.height / 2)
        ..lineTo(near, size.height - 1),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.rightToLeft != rightToLeft;
}

/// Something to tap. It dims while a finger is on it, and is announced as a
/// button. With no [onTap] it is drawn faded and takes no taps.
final class Tappable extends StatefulWidget {
  const Tappable({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<Tappable> createState() => _TappableState();
}

final class _TappableState extends State<Tappable> {
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        child: Opacity(
          opacity: !enabled
              ? 0.35
              : _pressed
              ? 0.4
              : 1,
          child: widget.child,
        ),
      ),
    );
  }
}

/// The bar at the top of every screen of the sheet: Cancel at the start, the
/// title in the middle, and room at the end for the loader of a later page.
final class SheetBar extends StatelessWidget {
  const SheetBar({
    super.key,
    required this.title,
    required this.cancelTitle,
    required this.onCancel,
    this.trailing,
  });

  final String? title;
  final String cancelTitle;

  /// `null` while Cancel takes no taps: Hesabe is being asked how the payment
  /// ended.
  final VoidCallback? onCancel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = SheetTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(bottom: BorderSide(color: palette.separator, width: 0)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 96),
                child: Text(
                  title ?? '',
                  style: palette.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Tappable(
                  onTap: onCancel,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      cancelTitle,
                      style: palette.body.copyWith(color: palette.accent),
                      maxLines: 1,
                    ),
                  ),
                ),
              ),
              if (trailing != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 16),
                    child: trailing,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
