import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinanalysis/services/api_service.dart';
import 'package:skinanalysis/utils/constants.dart';

void main() {
  group('AppConstants.resolveApiBaseUrl platform configuration', () {
    test('uses laptop LAN IP for Android phone testing', () {
      expect(
        AppConstants.resolveApiBaseUrl(isWeb: false, isAndroid: true),
        'http://10.245.134.167:8000',
      );
    });

    test('preserves 127.0.0.1 for Web builds', () {
      expect(
        AppConstants.resolveApiBaseUrl(isWeb: true, isAndroid: false),
        'http://127.0.0.1:8000',
      );
      expect(
        AppConstants.resolveApiBaseUrl(isWeb: true, isAndroid: true),
        'http://127.0.0.1:8000',
      );
    });

    test('preserves 127.0.0.1 for Windows desktop builds', () {
      expect(
        AppConstants.resolveApiBaseUrl(isWeb: false, isAndroid: false),
        'http://127.0.0.1:8000',
      );
      expect(ApiService.instance.baseUrl, AppConstants.apiBaseUrl);
    });

    test('respects explicit overrideUrl when provided', () {
      expect(
        AppConstants.resolveApiBaseUrl(
          isWeb: false,
          isAndroid: true,
          overrideUrl: '  http://10.0.2.2:8000  ',
        ),
        'http://10.0.2.2:8000',
      );
    });
  });

  group('Android debug-only local cleartext configuration', () {
    test('permits local LAN HTTP only in debug manifest and XML config', () {
      final mainManifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final debugManifest =
          File('android/app/src/debug/AndroidManifest.xml').readAsStringSync();
      final debugNetworkConfig =
          File('android/app/src/debug/res/xml/network_security_config.xml')
              .readAsStringSync();

      expect(mainManifest.contains('usesCleartextTraffic'), isFalse);
      expect(mainManifest.contains('networkSecurityConfig'), isFalse);

      expect(
        debugManifest.contains(
          'android:networkSecurityConfig="@xml/network_security_config"',
        ),
        isTrue,
      );
      expect(
        debugNetworkConfig.contains('<base-config cleartextTrafficPermitted="false"'),
        isTrue,
      );
      expect(
        debugNetworkConfig.contains('<domain includeSubdomains="false">10.245.134.167</domain>'),
        isTrue,
      );
    });
  });
}
