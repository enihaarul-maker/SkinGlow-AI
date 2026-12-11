import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skinanalysis/screens/auth/change_password_screen.dart';
import 'package:skinanalysis/screens/auth/forgot_password_screen.dart';
import 'package:skinanalysis/screens/auth/login_screen.dart';
import 'package:skinanalysis/services/api_service.dart';
import 'package:skinanalysis/widgets/custom_button.dart';

String _buildTestJwt({required int expSecondsSinceEpoch, String sub = 'user-1'}) {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'}))).replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': sub, 'exp': expSecondsSinceEpoch})))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiService.instance.testSecureMemoryStore = <String, String>{};
    ApiService.instance.testHttpClient = null;
  });

  tearDown(() {
    ApiService.instance.testHttpClient = null;
    ApiService.instance.testSecureMemoryStore = null;
  });

  test('isJwtExpired handles future, past, and malformed tokens accurately', () {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final validJwt = _buildTestJwt(expSecondsSinceEpoch: nowSec + 600);
    final expiredJwt = _buildTestJwt(expSecondsSinceEpoch: nowSec - 60);

    expect(ApiService.isJwtExpired(validJwt), isFalse);
    expect(ApiService.isJwtExpired(expiredJwt), isTrue);
    expect(ApiService.isJwtExpired('not-a-jwt'), isTrue);
  });

  test('Concurrent requests on 401 share single-flight refresh and logout clears session', () async {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final staleAccess = _buildTestJwt(expSecondsSinceEpoch: nowSec + 300);
    final freshAccess = _buildTestJwt(expSecondsSinceEpoch: nowSec + 900);
    final validRefresh = _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400);
    final rotatedRefresh = _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400, sub: 'user-1-rot');

    await ApiService.instance.saveAuthSession(
      accessToken: staleAccess,
      refreshToken: validRefresh,
    );

    int refreshCalls = 0;
    int logoutCalls = 0;
    Map<String, dynamic>? lastLogoutBody;

    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/me') {
        final auth = request.headers['Authorization'];
        if (auth == 'Bearer $freshAccess') {
          return http.Response(
            jsonEncode({'id': 'user-1', 'email': 'u@example.com', 'full_name': 'User', 'profile_completed': true}),
            200,
          );
        }
        return http.Response(jsonEncode({'detail': 'Expired'}), 401);
      }

      if (request.url.path == '/api/v1/auth/refresh') {
        refreshCalls++;
        await Future.delayed(const Duration(milliseconds: 20));
        return http.Response(
          jsonEncode({
            'access_token': freshAccess,
            'refresh_token': rotatedRefresh,
            'token_type': 'bearer',
            'expires_in': 3600,
          }),
          200,
        );
      }

      if (request.url.path == '/api/v1/auth/logout') {
        logoutCalls++;
        lastLogoutBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'message': 'Signed out'}), 200);
      }

      return http.Response('Not Found', 404);
    });

    final results = await Future.wait([
      ApiService.instance.getMe(),
      ApiService.instance.getMe(),
    ]);

    expect(refreshCalls, 1);
    expect(results.length, 2);
    expect(results[0]['email'], 'u@example.com');
    expect(await ApiService.instance.getAccessToken(), freshAccess);
    expect(await ApiService.instance.getRefreshToken(), rotatedRefresh);

    await ApiService.instance.logout(logoutAll: true);
    expect(logoutCalls, 1);
    expect(lastLogoutBody?['logout_all'], isTrue);
    expect(await ApiService.instance.getAccessToken(), isNull);
    expect(await ApiService.instance.getRefreshToken(), isNull);
  });

  testWidgets('LoginScreen validates inputs and navigates to ForgotPasswordScreen with email', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const LoginScreen(),
        routes: {
          '/forgot-password': (context) {
            final args = ModalRoute.of(context)?.settings.arguments;
            return ForgotPasswordScreen(initialEmail: args is String ? args : null);
          },
        },
      ),
    );
    await tester.pumpAndSettle();

    // Tap Sign In with empty fields -> shows validation errors
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Sign In'));
    await tester.pump();
    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);

    // Enter email and tap Forgot Password?
    await tester.enterText(find.byType(TextFormField).first, 'user@example.com');
    await _tapVisible(tester, find.text('Forgot Password?'));
    await tester.pumpAndSettle();

    expect(find.text('Reset Password'), findsOneWidget);
    expect(find.text('user@example.com'), findsOneWidget);
  });

  testWidgets('ForgotPasswordScreen handles unavailable SMTP honestly, email-link flow without exposing tokens, and resets password', (tester) async {
    bool smtpConfigured = false;
    bool rejectExpired = false;
    String? lastSubmittedToken;

    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/forgot-password') {
        if (!smtpConfigured) {
          return http.Response(
            jsonEncode({
              'message': 'Password recovery via email is temporarily unavailable because email delivery is not configured on this server. No email was sent.',
              'email_sent': false,
              'delivery_mode': 'unavailable',
              'expires_in_minutes': 15,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'message': 'If an active account exists for that email address, a password reset link has been sent.',
            'email_sent': true,
            'delivery_mode': 'email',
            'expires_in_minutes': 15,
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/auth/reset-password') {
        final reqJson = jsonDecode(request.body) as Map<String, dynamic>;
        lastSubmittedToken = reqJson['token'] as String?;
        if (rejectExpired) {
          return http.Response(
            jsonEncode({'detail': 'This password reset token has expired.'}),
            400,
          );
        }
        return http.Response(
          jsonEncode({'message': 'Password has been reset successfully. Please sign in with your new password.'}),
          200,
        );
      }
      return http.Response('Not Found', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: const ForgotPasswordScreen(),
        routes: {
          '/login': (context) => const LoginScreen(),
        },
      ),
    );

    // 1. SMTP unconfigured -> honest unavailable message, zero dev token card or copy button
    await tester.enterText(find.byType(TextFormField).first, 'test@example.com');
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Send Reset Link'));
    await tester.pumpAndSettle();

    expect(find.text('Password Recovery Temporarily Unavailable'), findsOneWidget);
    expect(find.textContaining('No email was sent'), findsOneWidget);
    expect(find.textContaining('Development Reset Token'), findsNothing);
    expect(find.byIcon(Icons.copy_rounded), findsNothing);

    // 2. SMTP configured -> email link sent message, reset form accepts pasted reset URL
    smtpConfigured = true;
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Send Reset Link'));
    await tester.pumpAndSettle();

    expect(find.text('Check Your Email (valid for 15 min)'), findsOneWidget);
    expect(find.textContaining('Development Reset Token'), findsNothing);

    // Mismatched passwords fail form validation cleanly
    await tester.enterText(find.widgetWithText(TextFormField, 'Reset Link or Token'), 'http://127.0.0.1:8080/reset-password?token=abc123.secretpart');
    await tester.enterText(find.widgetWithText(TextFormField, 'New Password'), 'NewPass123!');
    await tester.enterText(find.widgetWithText(TextFormField, 'Confirm New Password'), 'Different999!');
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Confirm Password Reset'));
    await tester.pump();
    expect(find.text('Passwords do not match'), findsOneWidget);

    // Expired/backend error displays inline red banner
    rejectExpired = true;
    await tester.enterText(find.widgetWithText(TextFormField, 'Confirm New Password'), 'NewPass123!');
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Confirm Password Reset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('expired'), findsAtLeastNWidgets(1));

    // Valid confirmation extracts token from pasted link cleanly
    rejectExpired = false;
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Confirm Password Reset'));
    await tester.pumpAndSettle();
    expect(lastSubmittedToken, 'abc123.secretpart');
    expect(find.text('Password Updated'), findsOneWidget);
    expect(find.text('Back to Sign In'), findsOneWidget);
  });

  testWidgets('ForgotPasswordScreen supports direct reset-link route prefilling token', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/reset-password?token=link123.tokenval',
        onGenerateRoute: (settings) {
          final uri = Uri.tryParse(settings.name ?? '');
          if (uri != null && uri.path == '/reset-password') {
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => ForgotPasswordScreen(
                initialToken: uri.queryParameters['token'],
              ),
            );
          }
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('link123.tokenval'), findsOneWidget);
    expect(find.widgetWithText(CustomButton, 'Confirm Password Reset'), findsOneWidget);
  });

  testWidgets('ChangePasswordScreen validates passwords, updates rotated tokens, and handles errors', (tester) async {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final initialAccess = _buildTestJwt(expSecondsSinceEpoch: nowSec + 600);
    final rotatedAccess = _buildTestJwt(expSecondsSinceEpoch: nowSec + 1200);
    final rotatedRefresh = _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400);

    await ApiService.instance.saveAuthSession(
      accessToken: initialAccess,
      refreshToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400),
    );

    bool wrongCurrent = true;
    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/change-password') {
        if (wrongCurrent) {
          return http.Response(
            jsonEncode({'detail': 'Current password is incorrect.'}),
            400,
          );
        }
        return http.Response(
          jsonEncode({
            'message': 'Password updated successfully. Previous sessions have been signed out.',
            'access_token': rotatedAccess,
            'refresh_token': rotatedRefresh,
            'token_type': 'bearer',
            'expires_in': 3600,
          }),
          200,
        );
      }
      return http.Response('Not Found', 404);
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: ChangePasswordScreen(),
      ),
    );

    // Trigger API wrong current password error
    await tester.enterText(find.widgetWithText(TextFormField, 'Current Password'), 'WrongOld1!');
    await tester.enterText(find.widgetWithText(TextFormField, 'New Password'), 'BrandNew2!');
    await tester.enterText(find.widgetWithText(TextFormField, 'Confirm New Password'), 'BrandNew2!');
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Update Password'));
    await tester.pumpAndSettle();

    expect(find.text('Current password is incorrect.'), findsOneWidget);
    // Session must remain intact after 400 wrong-current-password
    expect(await ApiService.instance.getAccessToken(), initialAccess);

    // Now succeed and verify tokens rotated in storage
    wrongCurrent = false;
    await tester.enterText(find.widgetWithText(TextFormField, 'Current Password'), 'CorrectOld1!');
    await _tapVisible(tester, find.widgetWithText(CustomButton, 'Update Password'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Password updated successfully'), findsAtLeastNWidgets(1));
    expect(await ApiService.instance.getAccessToken(), rotatedAccess);
    expect(await ApiService.instance.getRefreshToken(), rotatedRefresh);
  });
}

