import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'sheet_chrome.dart';

/// What the status screen shows.
sealed class Status {
  const Status();

  /// A spinner over one line saying what the customer is waiting for.
  const factory Status.loading(String message) = StatusLoading;

  /// The settled outcome, the way a card terminal shows its result before
  /// printing.
  const factory Status.result({
    required bool succeeded,
    required String message,
  }) = StatusResult;

  /// What went wrong, with a button that runs `onRetry`.
  const factory Status.failure(
    String message, {
    required String retryTitle,
    required VoidCallback onRetry,
  }) = StatusFailure;
}

final class StatusLoading extends Status {
  const StatusLoading(this.message);

  final String message;
}

final class StatusResult extends Status {
  const StatusResult({required this.succeeded, required this.message});

  final bool succeeded;
  final String message;
}

final class StatusFailure extends Status {
  const StatusFailure(
    this.message, {
    required this.retryTitle,
    required this.onRetry,
  });

  final String message;
  final String retryTitle;
  final VoidCallback onRetry;
}

/// The SDK's one full-screen status: a loader with a line of text, a settled
/// result, or a failure with a way to try again. The sheet shows it while it
/// reads the session, while a payment page opens, and while Hesabe is asked
/// how the payment ended, so the customer never looks at a screen that does
/// not answer a tap.
final class StatusView extends StatefulWidget {
  const StatusView({super.key, required this.status});

  final Status status;

  @override
  State<StatusView> createState() => _StatusViewState();
}

final class _StatusViewState extends State<StatusView> {
  @override
  void initState() {
    super.initState();
    _announce();
  }

  @override
  void didUpdateWidget(StatusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.status, widget.status)) _announce();
  }

  /// Reads a result or a failure out to a customer who uses a screen reader:
  /// it replaces the loader without a tap.
  void _announce() {
    final message = switch (widget.status) {
      StatusLoading() => null,
      StatusResult(:final message) => message,
      StatusFailure(:final message) => message,
    };
    if (message == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Flutter 3.35 has no `sendAnnouncement`, which later versions prefer.
      // `announce` is in every version from 3.35 to 3.50. It speaks to the
      // app's one view.
      // ignore: deprecated_member_use
      SemanticsService.announce(message, Directionality.of(context));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = SheetTheme.of(context);
    final status = widget.status;
    final message = switch (status) {
      StatusLoading(:final message) => message,
      StatusResult(:final message) => message,
      StatusFailure(:final message) => message,
    };

    return ColoredBox(
      color: palette.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              switch (status) {
                StatusLoading() => const Spinner(),
                StatusResult(:final succeeded) => ResultIcon(
                  succeeded: succeeded,
                ),
                StatusFailure() => const SizedBox.shrink(),
              },
              if (status is! StatusFailure) const SizedBox(height: 16),
              Text(
                message,
                style: palette.headline,
                textAlign: TextAlign.center,
              ),
              if (status is StatusFailure) ...[
                const SizedBox(height: 16),
                Tappable(
                  onTap: status.onRetry,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 11,
                      ),
                      child: Text(
                        status.retryTitle,
                        style: palette.headline.copyWith(
                          color: const Color(0xFFFFFFFF),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
