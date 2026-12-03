/// Everything the SDK can report going wrong. It never carries a key or a card
/// number.
///
/// It is a sealed class, so a `switch` over the four cases is exhaustive.
sealed class HesabeError implements Exception {
  const HesabeError._(this.message);

  /// The app set something up wrongly. Raised before any payment page opens.
  const factory HesabeError.configuration(String message) =
      HesabeConfigurationError;

  /// Hesabe could not be reached, or the connection dropped.
  const factory HesabeError.connection(String message) = HesabeConnectionError;

  /// Hesabe refused the session: it is malformed, already used, or from the
  /// other environment. Create a new one on your server.
  const factory HesabeError.rejected(String message) = HesabeRejectedError;

  /// The payment flow ended and Hesabe has no transaction for the session yet.
  const factory HesabeError.noTransaction() = HesabeNoTransactionError;

  /// What went wrong, without the sentence around it. Empty for
  /// [HesabeError.noTransaction].
  final String message;

  /// A sentence for a developer or a support screen.
  String get description;

  @override
  bool operator ==(Object other) =>
      other is HesabeError &&
      other.runtimeType == runtimeType &&
      other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, message);

  @override
  String toString() => description;
}

/// [HesabeError.configuration].
final class HesabeConfigurationError extends HesabeError {
  const HesabeConfigurationError(super.message) : super._();

  @override
  String get description => 'Hesabe is not set up correctly: $message';
}

/// [HesabeError.connection].
final class HesabeConnectionError extends HesabeError {
  const HesabeConnectionError(super.message) : super._();

  @override
  String get description => 'Could not reach Hesabe: $message';
}

/// [HesabeError.rejected].
final class HesabeRejectedError extends HesabeError {
  const HesabeRejectedError(super.message) : super._();

  @override
  String get description =>
      'Hesabe did not accept the payment session: $message';
}

/// [HesabeError.noTransaction].
final class HesabeNoTransactionError extends HesabeError {
  const HesabeNoTransactionError() : super._('');

  @override
  String get description => 'Hesabe has no record of this payment yet.';
}
