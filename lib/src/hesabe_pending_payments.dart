import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show internal;
import 'package:shared_preferences/shared_preferences.dart';

import 'hesabe_environment.dart';

/// A payment that was started on this device and whose end the app never saw.
final class PendingPayment {
  PendingPayment({
    required this.token,
    required this.environment,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();

  final String token;
  final HesabeEnvironment environment;
  final DateTime startedAt;

  static PendingPayment? _fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final token = json['token'];
    final startedAt = json['startedAt'];
    final environment = HesabeEnvironment.values
        .where((value) => value.name == json['environment'])
        .firstOrNull;
    if (token is! String || startedAt is! int || environment == null) {
      return null;
    }
    return PendingPayment(
      token: token,
      environment: environment,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt),
    );
  }

  Map<String, dynamic> _toJson() => {
    'token': token,
    'environment': environment.name,
    'startedAt': startedAt.millisecondsSinceEpoch,
  };

  @override
  bool operator ==(Object other) =>
      other is PendingPayment &&
      other.token == token &&
      other.environment == environment &&
      other.startedAt == startedAt;

  @override
  int get hashCode => Object.hash(token, environment, startedAt);
}

/// The session tokens of payments in flight, kept across launches.
///
/// Hesabe has no idempotency keys, and a customer can pay in a banking app and
/// never come back. So a token is written here before the payment page opens
/// and removed only when Hesabe reports the payment paid, failed or never
/// attempted. What is left is settled by `HesabeClient.recoverPayments()` at
/// the next launch.
///
/// None of its calls throws. The list is a second way to learn how a payment
/// ended, and a device that cannot read or write it still takes the payment:
/// a list that cannot be read is empty, and a write that fails is dropped.
abstract final class HesabePendingPayments {
  /// This package's own key. On iOS the store is the app's `UserDefaults`,
  /// where the Hesabe iOS SDK keeps its list under a key of its own and in
  /// another form.
  static const _storageKey = 'com.hesabe.flutter.pendingPayments';

  static SharedPreferencesAsync get _store => SharedPreferencesAsync();

  /// The last call still in flight, `null` when there is none. The list is one
  /// string, read and written whole, and the store answers asynchronously. So
  /// every call waits for the one before it: a payment tracked while another
  /// is resolved is not lost between that call's read and its write.
  static Future<void>? _inFlight;

  static Future<T> _inTurn<T>(Future<T> Function() call) {
    final before = _inFlight;
    final result = before == null ? call() : before.then((_) => call());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _inFlight = done;
    unawaited(
      done.whenComplete(() {
        if (identical(_inFlight, done)) _inFlight = null;
      }),
    );
    return result;
  }

  /// Payments still waiting for an outcome, oldest first.
  static Future<List<PendingPayment>> all() => _inTurn(_read);

  static Future<List<PendingPayment>> _read() async {
    final Object? decoded;
    try {
      final text = await _store.getString(_storageKey);
      if (text == null) return [];
      decoded = jsonDecode(text);
    } catch (_) {
      return [];
    }
    if (decoded is! List) return [];
    return decoded.map(PendingPayment._fromJson).nonNulls.toList()
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  }

  /// Forgets a payment whose outcome is known.
  static Future<void> resolve(String token) => _inTurn(() async {
    final pending = await _read();
    await _write(pending.where((payment) => payment.token != token));
  });

  /// Drops payments older than [olderThan], a week by default: a session does
  /// not stay payable for ever.
  static Future<void> prune({Duration olderThan = const Duration(days: 7)}) =>
      _inTurn(() async {
        final cutoff = DateTime.now().subtract(olderThan);
        final pending = await _read();
        await _write(
          pending.where((payment) => payment.startedAt.isAfter(cutoff)),
        );
      });

  /// Records a payment before its page opens. The checkout sheet and the
  /// Apple Pay button call it; an app does not.
  @internal
  static Future<void> track(PendingPayment payment) => _inTurn(() async {
    final pending = await _read();
    if (pending.any((known) => known.token == payment.token)) return;
    await _write([...pending, payment]);
  });

  static Future<void> _write(Iterable<PendingPayment> pending) async {
    try {
      await _store.setString(
        _storageKey,
        jsonEncode([for (final payment in pending) payment._toJson()]),
      );
    } catch (_) {
      // See the class comment: the payment goes on without the list.
    }
  }
}
