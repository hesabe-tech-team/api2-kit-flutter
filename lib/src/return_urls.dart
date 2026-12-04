/// The `responseUrl` and `failureUrl` your server puts in every Checkout API
/// request.
///
/// Hesabe sends the customer to one of them when the payment ends. The SDK
/// covers the page as soon as either shows, so neither has to exist, and both
/// may be the same URL. Which one was reached proves nothing: the outcome
/// comes from a lookup.
final class ReturnURLs {
  /// One URL used as both `responseUrl` and `failureUrl`.
  const ReturnURLs(Uri url) : success = url, failure = url;

  /// A different URL for each.
  const ReturnURLs.separate({required this.success, required this.failure});

  final Uri success;
  final Uri failure;

  /// True when [url] is one of the two, whatever query Hesabe added to it.
  bool matches(Uri url) => _same(url, success) || _same(url, failure);

  static bool _same(Uri candidate, Uri target) =>
      candidate.scheme.toLowerCase() == target.scheme.toLowerCase() &&
      candidate.host.toLowerCase() == target.host.toLowerCase() &&
      candidate.port == target.port &&
      _normalized(candidate.path) == _normalized(target.path);

  static String _normalized(String path) {
    final trimmed = path.length > 1 && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    return trimmed.isEmpty ? '/' : trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is ReturnURLs &&
      other.success == success &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(success, failure);
}
