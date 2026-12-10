/// Which Hesabe gateway a session belongs to. A session only works on the
/// gateway that created it.
enum HesabeEnvironment {
  sandbox,
  production;

  /// The gateway's base URL.
  Uri get baseURL => switch (this) {
    HesabeEnvironment.sandbox => Uri.parse('https://sandbox.hesabe.com'),
    HesabeEnvironment.production => Uri.parse('https://api.hesabe.com'),
  };
}
