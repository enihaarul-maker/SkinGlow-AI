import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_model.dart';
import 'api_service.dart';
import 'database_service.dart';

class AuthService {
  static final AuthService instance = AuthService._internal();
  final DatabaseService _db = DatabaseService.instance;

  AuthService._internal();

  // ==========================================
  // Backend FastAPI Authentication
  // ==========================================

  Future<({bool success, String message, UserModel? user})> registerWithBackend({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final res = await ApiService.instance.register(
        name: name,
        email: email,
        password: password,
      );

      // Automatically authenticate to store tokens in FlutterSecureStorage
      final loginRes = await ApiService.instance.login(
        email: email,
        password: password,
      );

      final user = UserModel(
        id: 0,
        name: res['full_name'] as String? ?? name,
        email: res['email'] as String? ?? email,
        passwordHash: '',
        salt: '',
        createdAt: DateTime.now(),
        profileCompleted: (loginRes['profile_completed'] ?? false) as bool,
      );

      return (
        success: true,
        message: 'Account created successfully',
        user: user,
      );
    } catch (e) {
      return (
        success: false,
        message: e.toString(),
        user: null,
      );
    }
  }

  Future<({bool success, String message, UserModel? user, bool profileCompleted})> loginWithBackend({
    required String email,
    required String password,
  }) async {
    try {
      final res = await ApiService.instance.login(
        email: email,
        password: password,
      );
      final profileCompleted = (res['profile_completed'] ?? false) as bool;
      final fullName = (res['full_name'] as String?) ?? 'User';
      final user = UserModel(
        id: 0,
        name: fullName,
        email: email,
        passwordHash: '',
        salt: '',
        createdAt: DateTime.now(),
        profileCompleted: profileCompleted,
      );
      return (
        success: true,
        message: 'Login successful',
        user: user,
        profileCompleted: profileCompleted,
      );
    } catch (e) {
      return (
        success: false,
        message: e.toString(),
        user: null,
        profileCompleted: false,
      );
    }
  }

  Future<bool> isLoggedInBackend() async {
    return await ApiService.instance.hasValidToken();
  }

  Future<void> logoutBackend({bool logoutAll = false}) async {
    await ApiService.instance.logout(logoutAll: logoutAll);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.setBool('is_logged_in', false);
  }

  Future<
      ({
        bool success,
        String message,
        bool emailSent,
        String deliveryMode,
        int expiresInMinutes,
      })> requestPasswordReset({required String email}) async {
    try {
      final res = await ApiService.instance.forgotPassword(email: email);
      return (
        success: true,
        message: (res['message'] as String?) ??
            'Password reset request submitted.',
        emailSent: (res['email_sent'] as bool?) ?? false,
        deliveryMode: (res['delivery_mode'] as String?) ?? 'unavailable',
        expiresInMinutes: (res['expires_in_minutes'] as num?)?.toInt() ?? 15,
      );
    } catch (e) {
      return (
        success: false,
        message: e.toString(),
        emailSent: false,
        deliveryMode: 'error',
        expiresInMinutes: 15,
      );
    }
  }

  Future<({bool success, String message})> confirmPasswordReset({
    required String token,
    required String newPassword,
  }) async {
    try {
      final msg = await ApiService.instance.resetPassword(
        token: token,
        newPassword: newPassword,
      );
      return (success: true, message: msg);
    } catch (e) {
      return (success: false, message: e.toString());
    }
  }

  Future<({bool success, String message, bool sessionExpired})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final res = await ApiService.instance.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return (
        success: true,
        message: (res['message'] as String?) ?? 'Password updated successfully.',
        sessionExpired: false,
      );
    } on ApiException catch (e) {
      final expired = e.statusCode == 401 || e.errorCode == 'SESSION_EXPIRED';
      if (expired) {
        await logoutBackend();
      }
      return (
        success: false,
        message: e.message,
        sessionExpired: expired,
      );
    } catch (e) {
      return (
        success: false,
        message: e.toString(),
        sessionExpired: false,
      );
    }
  }

  Future<UserModel?> getCurrentUserFromBackend() async {
    try {
      final me = await ApiService.instance.getMe();
      return UserModel(
        id: 0,
        name: me['full_name'] as String? ?? 'User',
        email: me['email'] as String? ?? '',
        passwordHash: '',
        salt: '',
        createdAt: DateTime.now(),
        profileCompleted: (me['profile_completed'] ?? false) as bool,
      );
    } catch (e) {
      if (e is ApiException && e.statusCode == 401) {
        await logoutBackend();
        return null;
      }
      final hasToken = await ApiService.instance.hasValidToken();
      if (!hasToken) {
        return null;
      }
      final name = await ApiService.instance.getUserName();
      final email = await ApiService.instance.getUserEmail();
      final profileCompleted = await ApiService.instance.isProfileCompleted();
      if (name != null) {
        return UserModel(
          id: 0,
          name: name,
          email: email ?? '',
          passwordHash: '',
          salt: '',
          createdAt: DateTime.now(),
          profileCompleted: profileCompleted,
        );
      }
      return null;
    }
  }

  // ==========================================
  // Legacy Local SQLite Methods (Kept for compatibility)
  // ==========================================

  String _generateSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64.encode(bytes);
  }

  String _hashPassword(String password, String salt) {
    final bytes = utf8.encode(password + salt);
    return sha256.convert(bytes).toString();
  }

  Future<({bool success, String message, UserModel? user})> register({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final existing = await _db.getUserByEmail(email.toLowerCase());
      if (existing != null) {
        return (
          success: false,
          message: 'Email already registered',
          user: null,
        );
      }

      final salt = _generateSalt();
      final hash = _hashPassword(password, salt);

      final user = UserModel(
        name: name,
        email: email.toLowerCase(),
        passwordHash: hash,
        salt: salt,
        createdAt: DateTime.now(),
        profileCompleted: false,
      );

      final id = await _db.insertUser(user);
      final createdUser = user.copyWith(id: id);

      await _saveSession(id);

      return (
        success: true,
        message: 'Account created successfully',
        user: createdUser,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Registration failed: ${e.toString()}',
        user: null,
      );
    }
  }

  Future<({bool success, String message, UserModel? user})> login({
    required String email,
    required String password,
  }) async {
    try {
      final user = await _db.getUserByEmail(email.toLowerCase());
      if (user == null) {
        return (
          success: false,
          message: 'No account found with this email',
          user: null,
        );
      }

      final hash = _hashPassword(password, user.salt);
      if (hash != user.passwordHash) {
        return (
          success: false,
          message: 'Incorrect password',
          user: null,
        );
      }

      await _saveSession(user.id!);

      return (
        success: true,
        message: 'Login successful',
        user: user,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Login failed: ${e.toString()}',
        user: null,
      );
    }
  }

  Future<void> _saveSession(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('user_id', userId);
    await prefs.setBool('is_logged_in', true);
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('is_logged_in') ?? false;
  }

  Future<int?> getCurrentUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('user_id');
  }

  Future<UserModel?> getCurrentUser() async {
    final userId = await getCurrentUserId();
    if (userId == null) return null;
    return await _db.getUserById(userId);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.setBool('is_logged_in', false);
  }
}
