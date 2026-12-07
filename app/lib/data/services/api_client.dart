import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/constants.dart';

class AuthSession {
  const AuthSession({
    required this.serverUrl,
    required this.username,
    required this.displayName,
    required this.isLoggedIn,
    required this.skippedAuth,
  });

  final String serverUrl;
  final String? username;
  final String? displayName;
  final bool isLoggedIn;
  final bool skippedAuth;
}

class ApiClient {
  ApiClient({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
        headers: {'Content-Type': 'application/json'},
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final baseUrl = await getServerUrl();
          options.baseUrl = baseUrl;
          final token = await _storage.read(key: _kAccessToken);
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401 &&
              !error.requestOptions.path.contains('/auth/')) {
            final refreshed = await _tryRefresh();
            if (refreshed) {
              final token = await _storage.read(key: _kAccessToken);
              final req = error.requestOptions;
              req.headers['Authorization'] = 'Bearer $token';
              final clone = await _dio.fetch(req);
              handler.resolve(clone);
              return;
            }
          }
          handler.next(error);
        },
      ),
    );
  }

  static const _kAccessToken = 'iqube_access_token';
  static const _kRefreshToken = 'iqube_refresh_token';
  static const _kUsername = 'iqube_username';
  static const _kDisplayName = 'iqube_display_name';
  static const _kServerUrl = 'iqube_server_url';
  static const _kLastSyncedAt = 'iqube_last_synced_at';
  static const _kSkippedAuth = 'iqube_skipped_auth';

  final FlutterSecureStorage _storage;
  late final Dio _dio;

  Future<String> getServerUrl() async {
    final saved = await _storage.read(key: _kServerUrl);
    if (saved == null ||
        saved.trim().isEmpty ||
        saved.trim() == 'http://10.0.2.2:8000' ||
        saved.trim() == 'http://127.0.0.1:8000') {
      return AppConstants.defaultServerUrl;
    }
    return saved.trim().replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> setServerUrl(String url) async {
    await _storage.write(
      key: _kServerUrl,
      value: url.trim().replaceAll(RegExp(r'/+$'), ''),
    );
  }

  Future<void> setSkippedAuth(bool skipped) async {
    await _storage.write(key: _kSkippedAuth, value: skipped ? '1' : '0');
  }

  Future<AuthSession> getAuthSession() async {
    final serverUrl = await getServerUrl();
    final token = await _storage.read(key: _kAccessToken);
    final username = await _storage.read(key: _kUsername);
    final displayName = await _storage.read(key: _kDisplayName);
    final skipped = await _storage.read(key: _kSkippedAuth) == '1';
    return AuthSession(
      serverUrl: serverUrl,
      username: username,
      displayName: displayName,
      isLoggedIn: token != null && token.isNotEmpty,
      skippedAuth: skipped,
    );
  }

  Future<String?> getLastSyncedAt() => _storage.read(key: _kLastSyncedAt);

  Future<void> setLastSyncedAt(String iso) =>
      _storage.write(key: _kLastSyncedAt, value: iso);

  Future<void> _saveAuthResponse(Map<String, dynamic> data) async {
    await _storage.write(
      key: _kAccessToken,
      value: data['accessToken'] as String,
    );
    await _storage.write(
      key: _kRefreshToken,
      value: data['refreshToken'] as String,
    );
    await _storage.write(
      key: _kUsername,
      value: data['username'] as String,
    );
    if (data['displayName'] != null) {
      await _storage.write(
        key: _kDisplayName,
        value: data['displayName'] as String,
      );
    }
    await setSkippedAuth(false);
  }

  Future<void> register({
    required String email,
    required String password,
    String? displayName,
    String? inviteCode,
    String? serverUrl,
  }) async {
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
    }
    final cleanUrl = await getServerUrl();
    final resp = await _dio.post<Map<String, dynamic>>(
      '$cleanUrl/auth/register',
      data: {
        'email': email.trim(),
        'password': password,
        if (displayName != null && displayName.trim().isNotEmpty)
          'displayName': displayName.trim(),
        if (inviteCode != null && inviteCode.trim().isNotEmpty)
          'inviteCode': inviteCode.trim(),
      },
    );
    await _saveAuthResponse(resp.data!);
  }

  Future<void> login({
    required String emailOrUsername,
    required String password,
    String? serverUrl,
  }) async {
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
    }
    final cleanUrl = await getServerUrl();
    final resp = await _dio.post<Map<String, dynamic>>(
      '$cleanUrl/auth/login',
      data: {'email': emailOrUsername.trim(), 'password': password},
    );
    await _saveAuthResponse(resp.data!);
  }

  Future<bool> _tryRefresh() async {
    final refreshToken = await _storage.read(key: _kRefreshToken);
    if (refreshToken == null || refreshToken.isEmpty) return false;
    try {
      final cleanUrl = await getServerUrl();
      final resp = await Dio(
        BaseOptions(baseUrl: cleanUrl),
      ).post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      await _saveAuthResponse(resp.data!);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> logout() async {
    try {
      final refreshToken = await _storage.read(key: _kRefreshToken);
      final token = await _storage.read(key: _kAccessToken);
      if (token != null && token.isNotEmpty) {
        await _dio.post<void>(
          '/auth/logout',
          data: {
            if (refreshToken != null && refreshToken.isNotEmpty)
              'refreshToken': refreshToken,
          },
        );
      }
    } catch (_) {
      // Clear local credentials even if server is offline
    }
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
    await _storage.delete(key: _kUsername);
    await _storage.delete(key: _kDisplayName);
    await _storage.delete(key: _kLastSyncedAt);
    await setSkippedAuth(false);
  }

  Future<Map<String, dynamic>> postSync(Map<String, dynamic> payload) async {
    final resp = await _dio.post<Map<String, dynamic>>('/sync', data: payload);
    return resp.data!;
  }

  Future<void> uploadDocumentFile({
    required String docId,
    required String filePath,
    required String fileName,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    await _dio.post<Map<String, dynamic>>(
      '/documents/$docId/file',
      data: formData,
    );
  }

  Future<void> downloadDocumentFile({
    required String docId,
    required String destPath,
  }) async {
    await _dio.download('/documents/$docId/file', destPath);
  }

  Future<Map<String, dynamic>> createTrackerDevice(String name) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/tracker/devices',
      data: {'name': name},
    );
    return resp.data!;
  }

  Future<void> deleteTrackerDevice(String deviceId) async {
    await _dio.delete<void>('/tracker/devices/$deviceId');
  }

  Future<Map<String, dynamic>> updateTrackerGeofence({
    String? deviceId,
    required bool armed,
    double? lat,
    double? lng,
    double radiusM = 150.0,
    bool theftAlertEnabled = true,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/tracker/geofence',
      data: {
        'deviceId': ?deviceId,
        'armed': armed,
        'geofenceLat': ?lat,
        'geofenceLng': ?lng,
        'geofenceRadiusM': radiusM,
        'theftAlertEnabled': theftAlertEnabled,
      },
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> getTrackerLatest({String? deviceId}) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/tracker/latest',
      queryParameters: {
        'deviceId': ?deviceId,
      },
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> acknowledgeTrackerAlert(String alertId) async {
    final resp =
        await _dio.post<Map<String, dynamic>>('/tracker/alerts/$alertId/ack');
    return resp.data!;
  }
}
