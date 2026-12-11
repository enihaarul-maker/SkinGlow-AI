import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skinanalysis/screens/auth/change_password_screen.dart';
import 'package:skinanalysis/screens/auth/login_screen.dart';
import 'package:skinanalysis/screens/profile_screen.dart';
import 'package:skinanalysis/services/api_service.dart';

String _buildTestJwt({required int expSecondsSinceEpoch}) {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'}))).replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': 'user-1', 'exp': expSecondsSinceEpoch})))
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

  testWidgets('ProfileScreen displays clean consumer sections and hides technical details', (tester) async {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await ApiService.instance.saveAuthSession(
      accessToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 600),
      refreshToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400),
      email: 'ariana@example.com',
      fullName: 'Ariana Glow',
      profileCompleted: true,
    );

    bool logoutCalled = false;
    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/me') {
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'email': 'ariana@example.com',
            'full_name': 'Ariana Glow',
            'profile_completed': true,
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/profile/me') {
        return http.Response(
          jsonEncode({
            'age': 26,
            'gender': 'Female',
            'height_cm': 165.0,
            'weight_kg': 58.0,
            'skin_type': 'Combination',
            'allergies': 'Fragrance',
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/auth/logout') {
        logoutCalled = true;
        return http.Response(jsonEncode({'message': 'Signed out successfully.'}), 200);
      }
      return http.Response('Not Found', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: const ProfileScreen(),
        routes: {
          '/change-password': (context) => const ChangePasswordScreen(),
          '/login': (context) => const LoginScreen(),
        },
      ),
    );
    await tester.pumpAndSettle();

    // Consumer profile details & sections are visible
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Ariana Glow'), findsOneWidget);
    expect(find.text('ariana@example.com'), findsOneWidget);
    expect(find.text('Skin Glow Member'), findsOneWidget);
    expect(find.text('Personal Details'), findsOneWidget);
    expect(find.text('Skin Profile & Sensitivities'), findsOneWidget);
    expect(find.text('Combination'), findsOneWidget);
    expect(find.text('Fragrance'), findsOneWidget);
    expect(find.text('Account & Security'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('Sign Out All Devices'), findsOneWidget);
    expect(find.text('Help & Support'), findsOneWidget);
    expect(find.text('About SkinGlow AI'), findsOneWidget);

    // Technical & internal diagnostic fields must NOT appear
    expect(find.text('AI Diagnostic Engine'), findsNothing);
    expect(find.text('Gemini API Key'), findsNothing);
    expect(find.text('Configure Gemini Key'), findsNothing);
    expect(find.text('Application'), findsNothing);
    expect(find.text('Version'), findsNothing);
    expect(find.text('1.0.0'), findsNothing);
    expect(find.text('Vision Model'), findsNothing);
    expect(find.textContaining('gemini'), findsNothing);

    // Help & Support opens real consumer scan tips bottom sheet
    await _tapVisible(tester, find.text('Skin Scan Guide & Tips'));
    await tester.pumpAndSettle();
    expect(find.text('Tips for Accurate Skin Scans'), findsOneWidget);
    await _tapVisible(tester, find.text('Got It'));
    await tester.pumpAndSettle();

    // Sign Out dialog confirms logout and navigates to /login
    await _tapVisible(tester, find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to sign out? This will end your current session.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Sign Out'));
    await tester.pumpAndSettle();

    expect(logoutCalled, isTrue);
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(await ApiService.instance.getAccessToken(), isNull);
  });

  testWidgets('ProfileScreen navigates cleanly to ChangePasswordScreen', (tester) async {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await ApiService.instance.saveAuthSession(
      accessToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 600),
      refreshToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400),
    );

    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/me') {
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'email': 'u@example.com',
            'full_name': 'SkinGlow User',
            'profile_completed': false,
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/profile/me') {
        return http.Response('Not Found', 404);
      }
      return http.Response('Not Found', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: const ProfileScreen(),
        routes: {
          '/change-password': (context) => const ChangePasswordScreen(),
          '/login': (context) => const LoginScreen(),
        },
      ),
    );
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.text('Change Password'));
    await tester.pumpAndSettle();
    expect(find.text('Update Account Password'), findsOneWidget);
  });
}

