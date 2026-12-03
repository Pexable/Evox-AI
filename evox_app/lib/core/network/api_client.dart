import 'package:dio/dio.dart';

import '../error/app_exception.dart';
import '../storage/token_storage.dart';

/// Thin HTTP client for the EVOX backend.
/// - adds the access token automatically
/// - refreshes it once on 401 (one refresh at a time, because refresh tokens rotate)
/// - converts every failure into an [AppException]
class ApiClient {
  ApiClient({required String serverUrl, required TokenStorage storage})
      : _storage = storage,
        _dio = Dio(
          BaseOptions(
            baseUrl: _apiBase(serverUrl),
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 75),
            contentType: 'application/json',
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onError: _onError),
    );
  }

  final Dio _dio;
  final TokenStorage _storage;
  Future<bool>? _refreshing;

  static String _apiBase(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return '$u/api/v1';
  }

  Future<Map<String, dynamic>> get(String path) =>
      _send(() => _dio.get<dynamic>(path));

  /// For endpoints that answer with a JSON array.
  Future<List<dynamic>> getList(String path) async {
    try {
      final response = await _dio.get<dynamic>(path);
      final body = response.data;
      return body is List ? body : <dynamic>[];
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _send(() => _dio.patch<dynamic>(path, data: data));

  Future<void> delete(String path) async {
    await _send(() => _dio.delete<dynamic>(path));
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    bool auth = true,
  }) =>
      _send(
        () => _dio.post<dynamic>(
          path,
          data: data,
          options: Options(extra: {'auth': auth}),
        ),
      );

  Future<Map<String, dynamic>> _send(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      final response = await call();
      final body = response.data;
      return body is Map<String, dynamic> ? body : <String, dynamic>{};
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  Future<void> _onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra['auth'] != false) {
      final token = await _storage.accessToken;
      if (token != null) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final request = error.requestOptions;
    final isAuthCall = request.extra['auth'] == false;
    if (error.response?.statusCode == 401 &&
        !isAuthCall &&
        request.extra['retried'] != true) {
      final refreshed = await (_refreshing ??=
          _refresh().whenComplete(() => _refreshing = null));
      if (refreshed) {
        request.extra['retried'] = true;
        try {
          final response = await _dio.fetch<dynamic>(request);
          return handler.resolve(response);
        } on DioException catch (retryError) {
          return handler.next(retryError);
        }
      }
    }
    handler.next(error);
  }

  Future<bool> _refresh() async {
    final refreshToken = await _storage.refreshToken;
    if (refreshToken == null) return false;
    final plain = Dio(
      BaseOptions(
        baseUrl: _dio.options.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
        contentType: 'application/json',
      ),
    );
    try {
      final response = await plain.post<dynamic>(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
      );
      final body = response.data as Map<String, dynamic>;
      await _storage.saveTokens(
        body['access_token'] as String,
        body['refresh_token'] as String,
      );
      return true;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        await _storage.clearTokens();
      }
      return false;
    }
  }

  AppException _toException(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    if (data is Map && data['detail'] is Map) {
      final detail = data['detail'] as Map;
      return AppException(
        (detail['code'] ?? 'error').toString(),
        (detail['message'] ?? 'Request failed').toString(),
        statusCode: status,
      );
    }
    if (status == 422) {
      return AppException(
        'invalid_input',
        'Please check the values you entered (password needs at least 8 characters).',
        statusCode: status,
      );
    }
    if (status != null) {
      return AppException(
        'http_$status',
        'Server error ($status). Please try again.',
        statusCode: status,
      );
    }
    return const AppException(
      'network',
      'Cannot reach the server. Check the server address and that the server is running.',
    );
  }
}
