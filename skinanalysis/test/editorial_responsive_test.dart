import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skinanalysis/models/analysis_model.dart';
import 'package:skinanalysis/screens/analysis_report_screen.dart';
import 'package:skinanalysis/screens/auth/change_password_screen.dart';
import 'package:skinanalysis/screens/auth/forgot_password_screen.dart';
import 'package:skinanalysis/screens/auth/login_screen.dart';
import 'package:skinanalysis/screens/auth/register_screen.dart';
import 'package:skinanalysis/screens/dashboard_screen.dart';
import 'package:skinanalysis/screens/history_screen.dart';
import 'package:skinanalysis/screens/ingredient_checker_screen.dart';
import 'package:skinanalysis/screens/profile_screen.dart';
import 'package:skinanalysis/screens/scan_comparison_screen.dart';
import 'package:skinanalysis/screens/upload_screen.dart';
import 'package:skinanalysis/services/api_service.dart';
import 'package:skinanalysis/utils/api_adapter.dart';
import 'package:skinanalysis/utils/theme.dart';
import 'package:skinanalysis/widgets/bottom_nav_bar.dart';
import 'package:skinanalysis/widgets/editorial_shell.dart';
import 'package:skinanalysis/widgets/premium_card.dart';

String _buildTestJwt({required int expSecondsSinceEpoch}) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': 'user-1', 'exp': expSecondsSinceEpoch})))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

void main() {
  const desktopSize = Size(1440, 900);
  const tabletSize = Size(820, 900);
  const mobileSize = Size(390, 844);

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'user_name': 'Aarav Sharma',
      'user_email': 'aarav@example.com',
      'skin_type': 'Combination',
    });
    ApiService.instance.testSecureMemoryStore = <String, String>{};
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await ApiService.instance.saveAuthSession(
      accessToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 600),
      refreshToken: _buildTestJwt(expSecondsSinceEpoch: nowSec + 86400),
      email: 'aarav@example.com',
      fullName: 'Aarav Sharma',
      profileCompleted: true,
    );
    ApiService.instance.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/me') {
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'email': 'aarav@example.com',
            'full_name': 'Aarav Sharma',
            'skin_type': 'Combination',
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
            'height_cm': 168.0,
            'weight_kg': 60.0,
            'skin_type': 'Combination',
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/analysis/latest') {
        return http.Response(jsonEncode({'detail': 'Not found'}), 404);
      }
      if (request.url.path == '/api/v1/analysis/history' ||
          request.url.path == '/api/v1/analysis/') {
        return http.Response(jsonEncode([]), 200);
      }
      return http.Response(jsonEncode({}), 200);
    });
  });

  tearDown(() {
    ApiService.instance.testHttpClient = null;
    ApiService.instance.testSecureMemoryStore = null;
  });

  Future<void> pumpAtSize(
    WidgetTester tester,
    Size size,
    Widget child, {
    RouteSettings? routeSettings,
    Duration settleDuration = const Duration(milliseconds: 300),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        onGenerateRoute: routeSettings != null
            ? (_) => MaterialPageRoute<void>(
                  settings: routeSettings,
                  builder: (_) => child,
                )
            : null,
        home: routeSettings == null ? child : null,
      ),
    );
    await tester.pump();
    await tester.pump(settleDuration);
  }

  group('EditorialWorkspaceShell responsive navigation', () {
    testWidgets('renders fixed desktop sidebar at 1440x900', (tester) async {
      await pumpAtSize(
        tester,
        desktopSize,
        EditorialWorkspaceShell(
          currentIndex: 0,
          onTabSelected: (_) {},
          onOpenIngredients: () {},
          onOpenCompare: () {},
          child: const Center(child: Text('Workspace Content')),
        ),
      );

      expect(find.text('SKINCARE STUDIO'), findsOneWidget);
      expect(find.text('Ingredient Checker'), findsOneWidget);
      expect(find.text('Compare Scans'), findsOneWidget);
      expect(find.byType(CustomBottomNavBar), findsNothing);
    });

    testWidgets('renders adaptive navigation rail at tablet 820x900',
        (tester) async {
      await pumpAtSize(
        tester,
        tabletSize,
        EditorialWorkspaceShell(
          currentIndex: 1,
          onTabSelected: (_) {},
          onOpenIngredients: () {},
          onOpenCompare: () {},
          child: const Center(child: Text('Tablet Content')),
        ),
      );

      expect(find.text('SKINCARE STUDIO'), findsNothing);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.byTooltip('Ingredient Checker'), findsOneWidget);
      expect(find.byType(CustomBottomNavBar), findsNothing);
    });

    testWidgets('renders compact bottom navigation at mobile 390x844',
        (tester) async {
      await pumpAtSize(
        tester,
        mobileSize,
        EditorialWorkspaceShell(
          currentIndex: 0,
          onTabSelected: (_) {},
          onOpenIngredients: () {},
          onOpenCompare: () {},
          child: const Center(child: Text('Mobile Content')),
        ),
      );

      expect(find.text('SKINCARE STUDIO'), findsNothing);
      expect(find.byType(CustomBottomNavBar), findsOneWidget);
    });
  });

  group('Editorial Auth screens responsive layout', () {
    testWidgets('Login, Register, Forgot, Change Password adapt cleanly desktop & mobile',
        (tester) async {
      await pumpAtSize(tester, desktopSize, const LoginScreen());
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('SKIN GLOW STUDIO'), findsOneWidget);
      expect(find.text('Calm, Optical Skin Intelligence.'), findsOneWidget);

      await pumpAtSize(tester, mobileSize, const LoginScreen());
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('SKIN GLOW STUDIO'), findsNothing);

      await pumpAtSize(tester, desktopSize, const RegisterScreen());
      expect(find.text('Create Account'), findsWidgets);

      await pumpAtSize(tester, mobileSize, const RegisterScreen());
      expect(find.text('Create Account'), findsWidgets);

      await pumpAtSize(tester, desktopSize, const ForgotPasswordScreen());
      expect(find.text('Reset Password'), findsWidgets);

      await pumpAtSize(tester, desktopSize, const ChangePasswordScreen());
      expect(find.text('Change Password'), findsWidgets);
    });
  });

  group('Editorial Report & Ingredient Checker wide + mobile layouts', () {
    final sampleAnalysis = ApiAdapter.responseToModelMap({
      'id': 'scan-editorial-1',
      'user_id': 'user-1',
      'image_path': 'uploads/sample.jpg',
      'analysis_date': '2026-12-01T18:00:00Z',
      'overall_score': 86.0,
      'acne_score': 88.0,
      'redness_score': 85.0,
      'dryness_score': 87.0,
      'dark_spots_score': 84.0,
      'recommendations': '["Gentle Cleanser: Cleanse daily"]',
      'comparison_notes': 'Steady balance compared with prior scan.',
      'quality_status': 'PASSED',
      'confidence_score': 0.92,
    });

    testWidgets('AnalysisReportScreen renders cleanly on desktop & mobile',
        (tester) async {
      await pumpAtSize(
        tester,
        desktopSize,
        const AnalysisReportScreen(),
        routeSettings: RouteSettings(
          name: '/analysis-report',
          arguments: sampleAnalysis,
        ),
      );
      expect(find.text('Analysis Report'), findsOneWidget);
      expect(find.text('Condition Scores'), findsOneWidget);
      expect(find.text('Back to Dashboard'), findsOneWidget);

      await pumpAtSize(
        tester,
        mobileSize,
        const AnalysisReportScreen(),
        routeSettings: RouteSettings(
          name: '/analysis-report',
          arguments: sampleAnalysis,
        ),
      );
      expect(find.text('Analysis Report'), findsOneWidget);
      expect(find.text('Condition Scores'), findsOneWidget);
    });

    testWidgets('IngredientCheckerScreen renders guide panel cleanly on desktop & mobile',
        (tester) async {
      await pumpAtSize(tester, desktopSize, const IngredientCheckerScreen());
      expect(find.text('Universal Ingredient Checker'), findsOneWidget);
      expect(find.text('How Formulation Evaluation Works'), findsOneWidget);

      await pumpAtSize(tester, mobileSize, const IngredientCheckerScreen());
      expect(find.text('Universal Ingredient Checker'), findsOneWidget);
      expect(find.text('How Formulation Evaluation Works'), findsNothing);
    });

    testWidgets(
        'IngredientCheckerScreen displays results in 2 columns on desktop & tablet and 1 column on mobile in exact order',
        (tester) async {
      const ingredients33 = <String>[
        'Water',
        'Glycerin',
        'Niacinamide',
        'Zinc PCA',
        'Butylene Glycol',
        'Panthenol',
        'Allantoin',
        'Hyaluronic Acid',
        'Ceramide NP',
        'Ceramide AP',
        'Ceramide EOP',
        'Cholesterol',
        'Dimethicone',
        'Squalane',
        'Tocopherol',
        'Betaine',
        'Sodium PCA',
        'Propanediol',
        'Salicylic Acid',
        'Glycolic Acid',
        'Lactic Acid',
        'Azelaic Acid',
        'Ascorbic Acid',
        'Retinol',
        'Centella Asiatica Extract',
        'Tranexamic Acid',
        'Alpha-Arbutin',
        'Stearic Acid',
        'Cetearyl Alcohol',
        'Cetyl Alcohol',
        'Caprylic/Capric Triglyceride',
        'Petrolatum',
        'Alcohol Denat',
      ];
      final sampleList = ingredients33.join(', ');

      Rect cardRectForText(String text) {
        return tester.getRect(
          find.ancestor(
            of: find.text(text),
            matching: find.byType(PremiumCard),
          ).first,
        );
      }

      Future<void> runCheckAt(Size size) async {
        await pumpAtSize(tester, size, const IngredientCheckerScreen());
        await tester.enterText(find.byType(TextField), sampleList);
        await tester.tap(find.text('Analyze Product Formulation'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      // Desktop (top: input + presets left, overview + notice right, full-width disclaimer below Row;
      // bottom: full-width filter tabs + 2-column ingredient breakdown for all 33 items)
      await runCheckAt(desktopSize);
      expect(find.text('All (33)'), findsOneWidget);
      for (final name in ingredients33) {
        expect(find.text(name), findsOneWidget);
      }

      final dInputCard = cardRectForText('Paste Product Ingredients');
      final dLastPreset = tester.getRect(find.text('Cetaphil Gentle Cleanser'));
      final dOverviewCard = cardRectForText('33 Recognized');
      final dCosIng = tester.getRect(
        find.textContaining('Regulatory Notice: European Commission CosIng listing verifies'),
      );
      final dDisclaimer = tester.getRect(find.textContaining('Educational cosmetic formulation analysis only.'));
      final dFilter = tester.getRect(find.text('All (33)'));

      // Overview sits side-by-side to the right of Input
      expect(dInputCard.right, lessThan(dOverviewCard.left));
      // Disclaimer neatly finishes the full-width top section without vertical overlap or large left gap
      expect(dDisclaimer.top, greaterThan(dLastPreset.bottom));
      expect(dDisclaimer.top, greaterThan(dCosIng.bottom));
      expect((dCosIng.bottom - dLastPreset.bottom).abs(), lessThan(120.0));
      // Filter tabs and 2-column breakdown span full available width below the top section
      expect(dFilter.top, greaterThan(dDisclaimer.bottom));

      final dFirstCard = cardRectForText(ingredients33.first);
      final dSecondCard = cardRectForText(ingredients33[1]);
      final dLastCard = cardRectForText(ingredients33.last);
      expect((dFirstCard.left - dInputCard.left).abs(), lessThan(2.0));
      expect((dSecondCard.right - dOverviewCard.right).abs(), lessThan(2.0));

      for (int i = 0; i < ingredients33.length; i += 2) {
        final leftRect = cardRectForText(ingredients33[i]);
        expect((leftRect.left - dFirstCard.left).abs(), lessThan(2.0));
        if (i + 1 < ingredients33.length) {
          final rightRect = cardRectForText(ingredients33[i + 1]);
          expect(leftRect.right, lessThan(rightRect.left));
          expect((leftRect.top - rightRect.top).abs(), lessThan(2.0));
        }
        if (i >= 2) {
          final prevLeftRect = cardRectForText(ingredients33[i - 2]);
          expect(leftRect.top, greaterThan(prevLeftRect.bottom));
        }
      }
      // Odd 33rd card sits cleanly in left column below item #31
      expect((dLastCard.left - dFirstCard.left).abs(), lessThan(2.0));

      // Filtering preserves full-width 2-column grid cleanly
      await tester.tap(find.textContaining('Concerns ('));
      await tester.pumpAndSettle();
      expect(find.text('Alcohol Denat'), findsOneWidget);
      expect(find.text('Water'), findsNothing);
      final filteredConcernCard = cardRectForText('Alcohol Denat');
      expect((filteredConcernCard.left - dInputCard.left).abs(), lessThan(2.0));

      // Tablet (820x900: full-width 2-column breakdown preserving order & odd 33rd item)
      await runCheckAt(tabletSize);
      expect(find.text('All (33)'), findsOneWidget);
      for (final name in ingredients33) {
        expect(find.text(name), findsOneWidget);
      }
      final tFirstCard = cardRectForText(ingredients33.first);
      final tSecondCard = cardRectForText(ingredients33[1]);
      final tThirdCard = cardRectForText(ingredients33[2]);
      final tLastCard = cardRectForText(ingredients33.last);
      expect(tFirstCard.right, lessThan(tSecondCard.left));
      expect((tFirstCard.top - tSecondCard.top).abs(), lessThan(2.0));
      expect(tThirdCard.top, greaterThan(tFirstCard.bottom));
      expect((tLastCard.left - tFirstCard.left).abs(), lessThan(2.0));

      // Mobile (390x844: single-column full list in exact order without overflow)
      await runCheckAt(mobileSize);
      expect(find.text('All (33)'), findsOneWidget);
      Rect? prevMobileCard;
      for (final name in ingredients33) {
        expect(find.text(name), findsOneWidget);
        final cardRect = cardRectForText(name);
        if (prevMobileCard != null) {
          expect(cardRect.top, greaterThan(prevMobileCard.bottom));
          expect((cardRect.left - prevMobileCard.left).abs(), lessThan(2.0));
        }
        prevMobileCard = cardRect;
      }
    });
  });

  group('Primary workspace screens render cleanly across viewports', () {
    testWidgets('ProfileScreen and UploadScreen fit desktop, tablet & mobile',
        (tester) async {
      for (final size in [desktopSize, tabletSize, mobileSize]) {
        await pumpAtSize(tester, size, const ProfileScreen());
        expect(find.text('Account & Security'), findsOneWidget);

        await pumpAtSize(tester, size, const UploadScreen());
        expect(find.text('AI Skin Scan'), findsOneWidget);
        expect(find.text('Take Photo'), findsOneWidget);
        expect(find.text('Photo Capture Standards'), findsOneWidget);
      }
    });

    testWidgets('Dashboard, History & ScanComparison render without overflow',
        (tester) async {
      for (final size in [desktopSize, mobileSize]) {
        await pumpAtSize(
          tester,
          size,
          DashboardScreen(isActive: true, onNavigateTab: (_) {}),
        );
        await pumpAtSize(
          tester,
          size,
          const HistoryScreen(isActive: true),
        );
        await pumpAtSize(
          tester,
          size,
          const ScanComparisonScreen(),
        );
      }
    });

    testWidgets(
        'Populated ScanComparisonScreen balances left and right columns on wide viewports',
        (tester) async {
      final scans = [
        AnalysisModel(
          id: 2,
          userId: 1,
          imagePath: '',
          analysisDate: DateTime(2026, 12, 10, 14, 0),
          overallScore: 86.0,
          acneScore: 90.0,
          rednessScore: 88.0,
          drynessScore: 80.0,
          darkSpotsScore: 85.0,
          recommendations: '[]',
        ),
        AnalysisModel(
          id: 1,
          userId: 1,
          imagePath: '',
          analysisDate: DateTime(2026, 12, 1, 14, 0),
          overallScore: 76.0,
          acneScore: 82.0,
          rednessScore: 78.0,
          drynessScore: 70.0,
          darkSpotsScore: 74.0,
          recommendations: '[]',
        ),
      ];

      for (final size in [desktopSize, const Size(980, 900), mobileSize]) {
        await pumpAtSize(
          tester,
          size,
          const ScanComparisonScreen(),
          routeSettings: RouteSettings(
            name: '/scan-comparison',
            arguments: {'scans': scans, 'uuids': <String>[]},
          ),
        );
        expect(find.text('Overall Skin Health Improved'), findsOneWidget);
        expect(find.text('Condition Breakdown Comparison'), findsOneWidget);
        expect(find.text('Return to History'), findsOneWidget);

        if (size == desktopSize) {
          final overallRect =
              tester.getRect(find.text('Overall Skin Health Improved'));
          final metricsRect =
              tester.getRect(find.text('Condition Breakdown Comparison'));
          final disclaimerRect = tester.getRect(
              find.textContaining('Visual & Cosmetic Indicators Only:'));
          final returnBtnRect = tester.getRect(find.text('Return to History'));

          // Overall card in left column beside metrics column, leaving small gap before Return button
          expect(overallRect.right, lessThan(metricsRect.left));
          expect(returnBtnRect.top - disclaimerRect.bottom, lessThan(180.0));
        }
      }
    });
  });
}
