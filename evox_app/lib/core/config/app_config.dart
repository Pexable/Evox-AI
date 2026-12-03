class AppConfig {
  AppConfig._();

  /// Default server address. Override at build time:
  /// flutter build apk --dart-define=API_BASE_URL=https://your-server.example.com
  /// The user can also change it from the login screen ("Server address").
  /// NEVER put API keys or secrets in the app: only the server holds them.
  static const String defaultServerUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  static const String appName = 'EVOX AI';
  static const String tagline = 'Learn. Adapt. Evolve.';
}
