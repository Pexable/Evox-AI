class AppException implements Exception {
  const AppException(this.code, this.message, {this.statusCode});

  /// Machine readable code from the server (e.g. `not_invited`) or `network`.
  final String code;

  /// Human readable message that can be shown to the user.
  final String message;
  final int? statusCode;

  bool get isAuthProblem =>
      code == 'invalid_token' ||
      code == 'not_authenticated' ||
      code == 'account_suspended' ||
      code == 'invalid_refresh';

  @override
  String toString() => message;
}
