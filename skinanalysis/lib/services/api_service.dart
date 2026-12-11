import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../utils/constants.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? errorCode;

  ApiException(this.message, {this.statusCode, this.errorCode});

  @override
  String toString() => message;
}

class SecureStorageException implements Exception {
  final String message;

  SecureStorageException(this.message);

  @override
  String toString() => message;
}

class ApiService {
  static final ApiService instance = ApiService._internal();

  ApiService._internal();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
  );

  static const String _keyAccessToken = 'access_token';
  static const String _keyRefreshToken = 'refresh_token';
  static const String _keyUserUuid = 'user_uuid';
  static const String _keyUserEmail = 'user_email';
  static const String _keyUserName = 'user_name';
  static const String _keyProfileCompleted = 'profile_completed';

  String get baseUrl => AppConstants.apiBaseUrl;

  Completer<bool>? _refreshCompleter;

  @visibleForTesting
  http.Client? testHttpClient;

  /// Test-only in-memory overrides when FlutterSecureStorage channel is unavailable in unit tests.
  @visibleForTesting
  Map<String, String>? testSecureMemoryStore;

  Future<String?> _storageRead(String key) async {
    if (testSecureMemoryStore != null) {
      return testSecureMemoryStore![key];
    }
    return await _secureStorage.read(key: key);
  }

  Future<void> _storageWrite(String key, String value) async {
    if (testSecureMemoryStore != null) {
      testSecureMemoryStore![key] = value;
      return;
    }
    await _secureStorage.write(key: key, value: value);
  }

  Future<void> _storageDelete(String key) async {
    if (testSecureMemoryStore != null) {
      testSecureMemoryStore!.remove(key);
      return;
    }
    await _secureStorage.delete(key: key);
  }

  Future<http.Response> _httpGet(Uri url, {Map<String, String>? headers}) {
    final client = testHttpClient;
    if (client != null) {
      return client.get(url, headers: headers);
    }
    return http.get(url, headers: headers);
  }

  Future<http.Response> _httpPost(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
  }) {
    final client = testHttpClient;
    if (client != null) {
      return client.post(url, headers: headers, body: body);
    }
    return http.post(url, headers: headers, body: body);
  }

  /// Checks client-side JWT expiration (`exp` claim) with optional leeway in seconds.
  static bool isJwtExpired(String token, {int leewaySeconds = 30}) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final payloadJson = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadJson);
      if (payload is! Map || payload['exp'] is! num) {
        return true;
      }
      final expMs = ((payload['exp'] as num).toDouble() * 1000).round();
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      return nowMs >= (expMs - (leewaySeconds * 1000));
    } catch (_) {
      return true;
    }
  }

  // ==========================================
  // Secure Storage Management (Fail-Safe)
  // ==========================================

  Future<void> saveAuthSession({
    required String accessToken,
    required String refreshToken,
    String? userUuid,
    String? email,
    String? fullName,
    bool? profileCompleted,
  }) async {
    try {
      await _storageWrite(_keyAccessToken, accessToken);
      await _storageWrite(_keyRefreshToken, refreshToken);
      if (userUuid != null) {
        await _storageWrite(_keyUserUuid, userUuid);
      }
      if (email != null) {
        await _storageWrite(_keyUserEmail, email);
      }
      if (fullName != null) {
        await _storageWrite(_keyUserName, fullName);
      }
      if (profileCompleted != null) {
        await _storageWrite(_keyProfileCompleted, profileCompleted.toString());
      }
    } catch (e) {
      debugPrint('Secure storage write error: $e');
      throw SecureStorageException(
        'Device secure storage failure: Unable to safely store your session. '
        'Please check device security settings and try again.',
      );
    }
  }

  Future<String?> getAccessToken() async {
    try {
      return await _storageRead(_keyAccessToken);
    } catch (e) {
      debugPrint('Secure storage read error: $e');
      throw SecureStorageException(
        'Device secure storage access failure. Please restart the app.',
      );
    }
  }

  Future<String?> getRefreshToken() async {
    try {
      return await _storageRead(_keyRefreshToken);
    } catch (e) {
      debugPrint('Secure storage read error: $e');
      throw SecureStorageException(
        'Device secure storage access failure. Please restart the app.',
      );
    }
  }

  Future<String?> getUserUuid() async {
    try {
      return await _storageRead(_keyUserUuid);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getUserName() async {
    try {
      return await _storageRead(_keyUserName);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getUserEmail() async {
    try {
      return await _storageRead(_keyUserEmail);
    } catch (_) {
      return null;
    }
  }

  Future<bool> isProfileCompleted() async {
    try {
      final val = await _storageRead(_keyProfileCompleted);
      return val == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> setProfileCompleted(bool completed) async {
    try {
      await _storageWrite(_keyProfileCompleted, completed.toString());
    } catch (e) {
      debugPrint('Error writing profile_completed: $e');
    }
  }

  Future<void> clearAuthSession() async {
    try {
      await _storageDelete(_keyAccessToken);
      await _storageDelete(_keyRefreshToken);
      await _storageDelete(_keyUserUuid);
      await _storageDelete(_keyUserEmail);
      await _storageDelete(_keyUserName);
      await _storageDelete(_keyProfileCompleted);
    } catch (e) {
      debugPrint('Error clearing secure storage: $e');
    }
  }

  Future<bool> hasValidToken() async {
    try {
      final token = await getAccessToken();
      if (token != null && token.isNotEmpty && !isJwtExpired(token, leewaySeconds: 30)) {
        return true;
      }
      final refreshToken = await getRefreshToken();
      if (refreshToken != null &&
          refreshToken.isNotEmpty &&
          !isJwtExpired(refreshToken, leewaySeconds: 5)) {
        return await refreshAccessToken();
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ==========================================
  // HTTP Helpers with Single-Retry Refresh
  // ==========================================

  Map<String, String> _buildHeaders({String? token, bool isJson = true}) {
    final headers = <String, String>{};
    if (isJson) {
      headers['Content-Type'] = 'application/json';
      headers['Accept'] = 'application/json';
    }
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  String? _parseErrorCode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['detail'] is Map) {
        return decoded['detail']['error_code']?.toString();
      }
    } catch (_) {}
    return null;
  }

  String _parseErrorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        if (decoded['detail'] != null) {
          final detail = decoded['detail'];
          if (detail is String) return detail;
          if (detail is Map && detail['message'] != null) {
            return detail['message'].toString();
          }
          if (detail is List && detail.isNotEmpty) {
            final first = detail.first;
            if (first is Map && first['msg'] != null) {
              return first['msg'].toString();
            }
          }
          return detail.toString();
        }
        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }
    } catch (_) {}
    return 'Request failed with status ${response.statusCode}';
  }

  Future<http.Response> _authenticatedRequest(
    Future<http.Response> Function(String token) requestFn,
  ) async {
    var token = await getAccessToken();
    if (token == null || token.isEmpty || isJwtExpired(token, leewaySeconds: 30)) {
      final refreshed = await refreshAccessToken();
      if (!refreshed) {
        throw ApiException(
          'Session expired. Please log in again.',
          statusCode: 401,
          errorCode: 'SESSION_EXPIRED',
        );
      }
      token = await getAccessToken();
      if (token == null || token.isEmpty) {
        throw ApiException(
          'Session expired. Please log in again.',
          statusCode: 401,
          errorCode: 'SESSION_EXPIRED',
        );
      }
    }

    http.Response response;
    try {
      response = await requestFn(token);
    } on SocketException {
      throw ApiException(
        'Cannot connect to the server at $baseUrl. Please verify the backend is running.',
      );
    } on TimeoutException {
      throw ApiException('Connection timed out. Please check your network.');
    }

    // Single-flight automatic refresh on 401 Unauthorized
    if (response.statusCode == 401) {
      final refreshed = await refreshAccessToken();
      if (refreshed) {
        final newToken = await getAccessToken();
        if (newToken != null && newToken.isNotEmpty) {
          final retryResponse = await requestFn(newToken);
          if (retryResponse.statusCode != 401) {
            return retryResponse;
          }
          await clearAuthSession();
        }
      }
      throw ApiException(
        'Session expired. Please log in again.',
        statusCode: 401,
        errorCode: 'SESSION_EXPIRED',
      );
    }

    return response;
  }

  // ==========================================
  // Authentication Endpoints
  // ==========================================

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final url = Uri.parse('$baseUrl/api/v1/auth/register');
    final body = jsonEncode({
      'email': email.trim().toLowerCase(),
      'password': password,
      'full_name': name.trim(),
    });

    try {
      final response = await _httpPost(
        url,
        headers: _buildHeaders(),
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 201) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw ApiException(
          _parseErrorMessage(response),
          statusCode: response.statusCode,
        );
      }
    } on SocketException {
      throw ApiException('Cannot connect to the server at $baseUrl.');
    } on TimeoutException {
      throw ApiException('Registration timed out. Please try again.');
    }
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final url = Uri.parse('$baseUrl/api/v1/auth/login');
    final body = jsonEncode({
      'email': email.trim().toLowerCase(),
      'password': password,
    });

    try {
      final response = await _httpPost(
        url,
        headers: _buildHeaders(),
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final accessToken = data['access_token'] as String;
        final refreshToken = data['refresh_token'] as String;

        // Fetch user profile info
        final meUrl = Uri.parse('$baseUrl/api/v1/auth/me');
        final meRes = await _httpGet(
          meUrl,
          headers: _buildHeaders(token: accessToken),
        ).timeout(const Duration(seconds: 10));

        String? userUuid;
        String? fullName;
        bool profileCompleted = false;

        if (meRes.statusCode == 200) {
          final meData = jsonDecode(meRes.body) as Map<String, dynamic>;
          userUuid = meData['id'] as String?;
          fullName = meData['full_name'] as String?;
          profileCompleted = (meData['profile_completed'] ?? false) as bool;
        }

        await saveAuthSession(
          accessToken: accessToken,
          refreshToken: refreshToken,
          userUuid: userUuid,
          email: email,
          fullName: fullName,
          profileCompleted: profileCompleted,
        );

        return {
          ...data,
          'user_uuid': userUuid,
          'full_name': fullName,
          'profile_completed': profileCompleted,
        };
      } else {
        throw ApiException(
          _parseErrorMessage(response),
          statusCode: response.statusCode,
        );
      }
    } on SocketException {
      throw ApiException('Cannot connect to the server at $baseUrl.');
    } on TimeoutException {
      throw ApiException('Login request timed out.');
    }
  }

  /// Refreshes expired access token using the stored refresh token.
  /// Uses a single-flight lock so concurrent 401 requests await one rotation.
  Future<bool> refreshAccessToken() async {
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }

    final completer = Completer<bool>();
    _refreshCompleter = completer;

    try {
      final refreshToken = await getRefreshToken();
      if (refreshToken == null ||
          refreshToken.isEmpty ||
          isJwtExpired(refreshToken, leewaySeconds: 5)) {
        await clearAuthSession();
        completer.complete(false);
        return false;
      }

      final url = Uri.parse('$baseUrl/api/v1/auth/refresh');
      final body = jsonEncode({'refresh_token': refreshToken});

      final response = await _httpPost(
        url,
        headers: _buildHeaders(),
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final newAccessToken = data['access_token'] as String;
        final newRefreshToken = data['refresh_token'] as String;

        // Update rotated tokens securely
        await _storageWrite(_keyAccessToken, newAccessToken);
        await _storageWrite(_keyRefreshToken, newRefreshToken);
        completer.complete(true);
        return true;
      } else {
        await clearAuthSession();
        completer.complete(false);
        return false;
      }
    } catch (_) {
      completer.complete(false);
      return false;
    } finally {
      _refreshCompleter = null;
    }
  }

  /// Signs out from the backend session (single device or all devices) and clears local storage.
  Future<void> logout({bool logoutAll = false}) async {
    final accessToken = await getAccessToken();
    final refreshToken = await getRefreshToken();

    try {
      if ((accessToken != null && accessToken.isNotEmpty) ||
          (refreshToken != null && refreshToken.isNotEmpty)) {
        final url = Uri.parse('$baseUrl/api/v1/auth/logout');
        final body = jsonEncode({
          if (refreshToken != null && refreshToken.isNotEmpty)
            'refresh_token': refreshToken,
          'logout_all': logoutAll,
        });
        await _httpPost(
          url,
          headers: _buildHeaders(token: accessToken),
          body: body,
        ).timeout(const Duration(seconds: 6));
      }
    } catch (_) {
      // Proceed to clear local credentials even when offline/timed out
    } finally {
      await clearAuthSession();
    }
  }

  /// Requests a password reset token for [email].
  Future<Map<String, dynamic>> forgotPassword({required String email}) async {
    final url = Uri.parse('$baseUrl/api/v1/auth/forgot-password');
    final body = jsonEncode({'email': email.trim().toLowerCase()});

    try {
      final response = await _httpPost(
        url,
        headers: _buildHeaders(),
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
        errorCode: _parseErrorCode(response),
      );
    } on SocketException {
      throw ApiException('Cannot connect to the server at $baseUrl.');
    } on TimeoutException {
      throw ApiException('Password reset request timed out. Please try again.');
    }
  }

  /// Completes a password reset with a single-use [token] and [newPassword].
  Future<String> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    final url = Uri.parse('$baseUrl/api/v1/auth/reset-password');
    final body = jsonEncode({
      'token': token.trim(),
      'new_password': newPassword,
    });

    try {
      final response = await _httpPost(
        url,
        headers: _buildHeaders(),
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['message'] as String?) ??
            'Password has been reset successfully.';
      }
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
        errorCode: _parseErrorCode(response),
      );
    } on SocketException {
      throw ApiException('Cannot connect to the server at $baseUrl.');
    } on TimeoutException {
      throw ApiException('Password reset timed out. Please try again.');
    }
  }

  /// Changes password for the currently signed-in user and saves rotated tokens.
  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final body = jsonEncode({
      'current_password': currentPassword,
      'new_password': newPassword,
    });

    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/auth/change-password');
      return _httpPost(
        url,
        headers: _buildHeaders(token: token),
        body: body,
      ).timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final newAccess = data['access_token'] as String?;
      final newRefresh = data['refresh_token'] as String?;
      if (newAccess != null && newRefresh != null) {
        await _storageWrite(_keyAccessToken, newAccess);
        await _storageWrite(_keyRefreshToken, newRefresh);
      }
      return data;
    }

    throw ApiException(
      _parseErrorMessage(response),
      statusCode: response.statusCode,
      errorCode: _parseErrorCode(response),
    );
  }

  Future<Map<String, dynamic>> getMe() async {
    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/auth/me');
      return _httpGet(url, headers: _buildHeaders(token: token))
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['profile_completed'] != null) {
        await setProfileCompleted(data['profile_completed'] as bool);
      }
      return data;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
      );
    }
  }

  // ==========================================
  // Profile Endpoints
  // ==========================================

  Future<Map<String, dynamic>> createOrUpdateProfile({
    required int age,
    required String gender,
    required double heightCm,
    required double weightKg,
    required String skinType,
    String? allergies,
  }) async {
    final body = jsonEncode({
      'age': age,
      'gender': gender,
      'height_cm': heightCm,
      'weight_kg': weightKg,
      'skin_type': skinType,
      'allergies': allergies != null && allergies.trim().isNotEmpty
          ? allergies.trim()
          : null,
    });

    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/profile');
      return _httpPost(url, headers: _buildHeaders(token: token), body: body)
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200 || response.statusCode == 201) {
      await setProfileCompleted(true);
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>?> getProfile() async {
    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/profile/me');
      return _httpGet(url, headers: _buildHeaders(token: token))
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else if (response.statusCode == 404) {
      return null;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
      );
    }
  }

  // ==========================================
  // Analysis Endpoints
  // ==========================================

  /// Sends facial image to POST /api/v1/analysis/upload for backend validation
  /// (face detection, resolution, blur, illumination) without running analysis.
  Future<Map<String, dynamic>> validateImage({
    List<int>? imageBytes,
    File? imageFile,
    String? filename,
  }) async {
    return _postAnalysisImageMultipart(
      '/api/v1/analysis/upload',
      imageBytes: imageBytes,
      imageFile: imageFile,
      filename: filename,
      requestLabel: 'Image validation',
    );
  }

  /// Sends facial image to POST /api/v1/analysis/scan for complete analysis.
  /// Supports both imageBytes (Web & Native) and imageFile (Native).
  Future<Map<String, dynamic>> scanSkin({
    List<int>? imageBytes,
    File? imageFile,
    String? filename,
  }) async {
    return _postAnalysisImageMultipart(
      '/api/v1/analysis/scan',
      imageBytes: imageBytes,
      imageFile: imageFile,
      filename: filename,
      requestLabel: 'Skin scan',
    );
  }

  Future<Map<String, dynamic>> _postAnalysisImageMultipart(
    String endpointPath, {
    List<int>? imageBytes,
    File? imageFile,
    String? filename,
    required String requestLabel,
  }) async {
    var token = await getAccessToken();
    if (token == null || token.isEmpty || isJwtExpired(token, leewaySeconds: 30)) {
      final refreshed = await refreshAccessToken();
      if (!refreshed) {
        throw ApiException(
          'Session expired. Please log in again.',
          statusCode: 401,
          errorCode: 'SESSION_EXPIRED',
        );
      }
      token = await getAccessToken();
      if (token == null || token.isEmpty) {
        throw ApiException(
          'Session expired. Please log in again.',
          statusCode: 401,
          errorCode: 'SESSION_EXPIRED',
        );
      }
    }

    final url = Uri.parse('$baseUrl$endpointPath');

    List<int> bytes;
    String finalName = filename ?? 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg';

    if (imageBytes != null && imageBytes.isNotEmpty) {
      bytes = imageBytes;
    } else if (imageFile != null) {
      bytes = await imageFile.readAsBytes();
      if (filename == null) {
        finalName = imageFile.path.split(RegExp(r'[/\\]')).last;
      }
    } else {
      throw ApiException('No image data selected for analysis.');
    }

    Future<http.Response> sendMultipart(String authToken) async {
      final request = http.MultipartRequest('POST', url);
      request.headers['Authorization'] = 'Bearer $authToken';
      request.headers['Accept'] = 'application/json';

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: finalName,
        ),
      );

      final streamedRes = await request.send().timeout(const Duration(seconds: 45));
      return await http.Response.fromStream(streamedRes);
    }

    http.Response response;
    try {
      response = await sendMultipart(token);
    } on SocketException {
      throw ApiException('Cannot connect to the backend server at $baseUrl.');
    } on TimeoutException {
      throw ApiException('$requestLabel request timed out. Please try again.');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('Failed to send image: $e');
    }

    // Refresh if 401 using single-flight refresh lock
    if (response.statusCode == 401) {
      final refreshed = await refreshAccessToken();
      if (refreshed) {
        final newToken = await getAccessToken();
        if (newToken != null && newToken.isNotEmpty) {
          response = await sendMultipart(newToken);
        }
      }
      if (response.statusCode == 401) {
        await clearAuthSession();
        throw ApiException(
          'Session expired. Please log in again.',
          statusCode: 401,
          errorCode: 'SESSION_EXPIRED',
        );
      }
    }

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
        errorCode: _parseErrorCode(response),
      );
    }
  }

  /// Retrieves user's latest analysis for dashboard display.
  Future<Map<String, dynamic>?> getLatestAnalysis() async {
    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/analysis/latest');
      return http
          .get(url, headers: _buildHeaders(token: token))
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else if (response.statusCode == 404) {
      return null;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
      );
    }
  }

  /// Retrieves analysis history ordered by date.
  Future<Map<String, dynamic>> getHistory({
    int limit = 20,
    int offset = 0,
  }) async {
    final response = await _authenticatedRequest((token) {
      final url = Uri.parse(
        '$baseUrl/api/v1/analysis/history?limit=$limit&offset=$offset',
      );
      return http
          .get(url, headers: _buildHeaders(token: token))
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
        errorCode: _parseErrorCode(response),
      );
    }
  }

  /// Downloads the private facial scan image for [analysisId] via the secure
  /// backend endpoint. Returns raw image bytes, or null on failure.
  /// Never exposes the JWT token to any third party.
  Future<Uint8List?> getAnalysisImageBytes(String analysisId) async {
    try {
      final response = await _authenticatedRequest((token) {
        final url = Uri.parse('$baseUrl/api/v1/analysis/$analysisId/image');
        return http
            .get(url, headers: _buildHeaders(token: token))
            .timeout(const Duration(seconds: 20));
      });
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Retrieves a specific analysis record by UUID.
  Future<Map<String, dynamic>> getAnalysisById(String id) async {
    final response = await _authenticatedRequest((token) {
      final url = Uri.parse('$baseUrl/api/v1/analysis/$id');
      return http
          .get(url, headers: _buildHeaders(token: token))
          .timeout(const Duration(seconds: 15));
    });

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw ApiException(
        _parseErrorMessage(response),
        statusCode: response.statusCode,
        errorCode: _parseErrorCode(response),
      );
    }
  }
}
