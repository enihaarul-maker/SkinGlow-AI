import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinanalysis/screens/upload_screen.dart';
import 'package:skinanalysis/services/api_service.dart';
import 'package:skinanalysis/utils/api_adapter.dart';
import 'package:skinanalysis/widgets/custom_button.dart';
import 'package:skinanalysis/widgets/editorial_shell.dart';

Uint8List _buildTestPng(int w, int h) {
  int crc32(List<int> data) {
    var crc = 0xFFFFFFFF;
    for (final b in data) {
      crc ^= b;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : (crc >>> 1);
      }
    }
    return crc ^ 0xFFFFFFFF;
  }

  List<int> u32be(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];

  List<int> chunk(String type, List<int> data) {
    final typeBytes = ascii.encode(type);
    final crcInput = [...typeBytes, ...data];
    return [
      ...u32be(data.length),
      ...typeBytes,
      ...data,
      ...u32be(crc32(crcInput)),
    ];
  }

  final ihdr = [...u32be(w), ...u32be(h), 8, 0, 0, 0, 0];
  final row = List<int>.filled(w + 1, 180)..[0] = 0;
  final raw = <int>[];
  for (var y = 0; y < h; y++) {
    raw.addAll(row);
  }
  final idat = zlib.encode(raw);

  return Uint8List.fromList([
    137, 80, 78, 71, 13, 10, 26, 10,
    ...chunk('IHDR', ihdr),
    ...chunk('IDAT', idat),
    ...chunk('IEND', const []),
  ]);
}

void main() {
  testWidgets('UploadScreen renders camera and gallery options cleanly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UploadScreen(),
      ),
    );

    expect(find.text('AI Skin Scan'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Choose Gallery'), findsOneWidget);
    expect(find.text('Photo Capture Standards'), findsOneWidget);
  });

  test('ApiException preserves backend error codes for validation rejections', () {
    const codes = [
      'NO_FACE_DETECTED',
      'FACE_INCOMPLETE',
      'ANIMAL_IMAGE_REJECTED',
      'FACE_TOO_SMALL',
      'IMAGE_BLURRY',
      'IMAGE_TOO_DARK',
      'IMAGE_OVEREXPOSED',
      'CORRUPTED_IMAGE',
    ];
    for (final code in codes) {
      final ex = ApiException('Validation failed: $code', statusCode: 400, errorCode: code);
      expect(ex.errorCode, code);
      expect(ex.statusCode, 400);
      expect(ex.toString(), contains(code));
    }
  });

  test('ApiAdapter preserves multi-face comparison notes and quality fields', () {
    final json = {
      'id': 'scan-123',
      'user_id': 'user-456',
      'image_path': 'uploads/test.jpg',
      'analysis_date': '2026-12-01T10:00:00Z',
      'overall_score': 82.5,
      'acne_score': 85.0,
      'redness_score': 80.0,
      'dryness_score': 84.0,
      'dark_spots_score': 81.0,
      'recommendations': '["Gentle cleanser"]',
      'comparison_notes': 'Multiple faces detected (2). Skin analysis will focus on the primary face in the center of the frame. Baseline scan established.',
      'quality_status': 'PASSED',
      'confidence_score': 0.91,
    };

    final modelMap = ApiAdapter.responseToModelMap(
      json,
      imageBytes: Uint8List.fromList([1, 2, 3, 4]),
    );

    expect(modelMap['comparison_notes'], contains('Multiple faces detected (2)'));
    expect(modelMap['quality_status'], 'PASSED');
    expect(modelMap['confidence_score'], 0.91);
    expect(modelMap['overall_score'], 82.5);
  });

  testWidgets('UploadScreen displays portrait, close-up, wide, and tall photos with BoxFit.contain and zero cropping', (tester) async {
    Future<void> verifyPreview({
      required Size viewport,
      required int imgW,
      required int imgH,
      required String name,
    }) async {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bytes = _buildTestPng(imgW, imgH);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: UploadScreen(
              key: ValueKey(name),
              initialImageBytes: bytes,
              initialImageName: name,
              validateImageOverride: (_, _) async => {'status': 'success'},
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await tester.pumpAndSettle();

      final imageFinder = find.byType(Image).first;
      final imgWidget = tester.widget<Image>(imageFinder);
      expect(imgWidget.fit, BoxFit.contain);
      expect(imgWidget.height, isNull);

      final renderSize = tester.getSize(imageFinder);
      expect(renderSize.width / renderSize.height, closeTo(imgW / imgH, 0.02));
    }

    // 1. Standard vertical full-face portrait (2:3) on mobile width
    await verifyPreview(viewport: const Size(430, 900), imgW: 60, imgH: 90, name: 'portrait.png');

    // 2. Oversized square close-up (1:1) on desktop Web width
    await verifyPreview(viewport: const Size(1100, 900), imgW: 50, imgH: 50, name: 'closeup.png');

    // 3. Distant off-center wide landscape (16:9) on both mobile & desktop
    await verifyPreview(viewport: const Size(430, 900), imgW: 160, imgH: 90, name: 'wide_mobile.png');
    await verifyPreview(viewport: const Size(1100, 900), imgW: 160, imgH: 90, name: 'wide_desktop.png');

    // 4. Ultra-tall vertical photo (9:20)
    await verifyPreview(viewport: const Size(900, 1000), imgW: 45, imgH: 100, name: 'tall.png');
  });

  testWidgets('UploadScreen scanning state keeps BoxFit.contain without oval overlay', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bytes = _buildTestPng(60, 90);
    final scanCompleter = Completer<Map<String, dynamic>>();

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: UploadScreen(
            initialImageBytes: bytes,
            initialImageName: 'webcam_portrait.jpg',
            validateImageOverride: (_, _) async => {'status': 'success'},
            scanSubmitOverride: (_, _) => scanCompleter.future,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Analyze Skin'));
    await tester.tap(find.text('Analyze Skin'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final scanningImg = tester.widget<Image>(find.byType(Image).first);
    expect(scanningImg.fit, BoxFit.contain);
    expect(scanningImg.height, isNull);

    final scanningSize = tester.getSize(find.byType(Image).first);
    expect(scanningSize.width / scanningSize.height, closeTo(60 / 90, 0.02));

    // Confirm no fixed alignment oval is drawn over the photo
    expect(
      find.byWidgetPredicate(
        (w) => w is Container && w.constraints?.maxWidth == 180 && w.constraints?.maxHeight == 230,
      ),
      findsNothing,
    );

    scanCompleter.completeError(Exception('cancelled cleanly after assertion'));
    await tester.pumpAndSettle();
  });

  testWidgets('Validation failure hides Ready badge, shows red status badge, and disables Analyze Skin across uploads and camera', (tester) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bytes = _buildTestPng(60, 80);
    var currentCode = 'FACE_TOO_SMALL';
    var pickedSourceCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: UploadScreen(
          pickImageOverride: (source) async {
            pickedSourceCount++;
            return (
              bytes: bytes,
              name: source == 'camera' ? 'webcam_$pickedSourceCount.jpg' : 'gallery_$pickedSourceCount.jpg',
            );
          },
          validateImageOverride: (_, _) async {
            if (currentCode == 'VALID') {
              return {'status': 'success'};
            }
            throw ApiException('Validation rejected: $currentCode', statusCode: 400, errorCode: currentCode);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Camera capture fails with FACE_TOO_SMALL -> red badge, no green Ready badge, button disabled
    await tester.tap(find.text('Take Photo'));
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsNothing);
    expect(find.text('Not Ready — Face Too Small'), findsOneWidget);
    final analyzeFinder = find.widgetWithText(CustomButton, 'Analyze Skin');
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNull);

    // 2. Retake & upload gallery image failing NO_FACE_DETECTED -> red badge, button still disabled
    await tester.ensureVisible(find.text('Retake Photo'));
    await tester.tap(find.text('Retake Photo'));
    await tester.pumpAndSettle();

    currentCode = 'NO_FACE_DETECTED';
    await tester.tap(find.text('Choose Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsNothing);
    expect(find.text('Not Ready — No Face Detected'), findsOneWidget);
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNull);

    // 3. Retake & upload IMAGE_BLURRY -> red badge, button disabled
    await tester.ensureVisible(find.text('Retake Photo'));
    await tester.tap(find.text('Retake Photo'));
    await tester.pumpAndSettle();

    currentCode = 'IMAGE_BLURRY';
    await tester.tap(find.text('Choose Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsNothing);
    expect(find.text('Not Ready — Image Blurry'), findsOneWidget);
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNull);

    // 3b. Animal image rejection -> clear red animal message, no Ready badge, button disabled
    await tester.ensureVisible(find.text('Retake Photo'));
    await tester.tap(find.text('Retake Photo'));
    await tester.pumpAndSettle();

    currentCode = 'ANIMAL_IMAGE_REJECTED';
    await tester.tap(find.text('Choose Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsNothing);
    expect(find.text('Not Ready — Animal Image Detected'), findsOneWidget);
    expect(find.text('Animal Image Detected — Please Upload a Human Face'), findsOneWidget);
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNull);

    // 4. Retake & capture valid photo -> pending validation keeps button disabled, then valid enables Ready + Analyze Skin
    await tester.ensureVisible(find.text('Retake Photo'));
    await tester.tap(find.text('Retake Photo'));
    await tester.pumpAndSettle();

    final delayedGate = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        home: UploadScreen(
          key: const ValueKey('pending-to-valid'),
          pickImageOverride: (source) async => (bytes: bytes, name: 'webcam_valid.jpg'),
          validateImageOverride: (_, _) => delayedGate.future,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Take Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Checking Photo...'), findsOneWidget);
    expect(find.text('Ready for Analysis'), findsNothing);
    expect(tester.widget<CustomButton>(find.widgetWithText(CustomButton, 'Analyze Skin')).onPressed, isNull);

    delayedGate.complete({'status': 'success'});
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsOneWidget);
    expect(tester.widget<CustomButton>(find.widgetWithText(CustomButton, 'Analyze Skin')).onPressed, isNotNull);
  });

  testWidgets('Backend scan error after valid check immediately revokes Ready badge and disables Analyze Skin', (tester) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bytes = _buildTestPng(60, 80);

    await tester.pumpWidget(
      MaterialApp(
        home: UploadScreen(
          initialImageBytes: bytes,
          initialImageName: 'face.jpg',
          validateImageOverride: (_, _) async => {'status': 'success'},
          scanSubmitOverride: (_, _) async {
            throw ApiException('No human face detected.', statusCode: 400, errorCode: 'NO_FACE_DETECTED');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsOneWidget);
    final analyzeFinder = find.widgetWithText(CustomButton, 'Analyze Skin');
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNotNull);

    await tester.ensureVisible(analyzeFinder);
    await tester.tap(analyzeFinder);
    await tester.pumpAndSettle();

    expect(find.text('Ready for Analysis'), findsNothing);
    expect(find.text('Not Ready — No Face Detected'), findsOneWidget);
    expect(tester.widget<CustomButton>(analyzeFinder).onPressed, isNull);
  });

  testWidgets(
    'Workspace resize 1440x900 <-> 390x844 preserves upload badge, disabled semantics, Retake reset, and Analyze navigation',
    (tester) async {
      final stackKey = GlobalKey();
      final bytes = _buildTestPng(60, 80);
      String? nextValidationError;
      final List<String> pushedRoutes = [];
      final semanticsHandle = tester.ensureSemantics();

      Future<void> setViewport(Size size) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpAndSettle();
      }

      addTearDown(tester.view.resetPhysicalSize);
      await setViewport(const Size(1440, 900));

      final uploadPage = UploadScreen(
        pickImageOverride: (_) async => (bytes: bytes, name: 'portrait.jpg'),
        validateImageOverride: (_, _) async {
          if (nextValidationError != null) {
            throw ApiException('Validation rejected', statusCode: 400, errorCode: nextValidationError);
          }
          return {'status': 'success'};
        },
        scanSubmitOverride: (_, _) async => {
          'id': 'scan-resize-1',
          'user_id': 'u1',
          'image_path': 'uploads/portrait.jpg',
          'analysis_date': '2026-12-27T06:00:00Z',
          'overall_score': 88.0,
          'acne_score': 90.0,
          'redness_score': 87.0,
          'dryness_score': 86.0,
          'dark_spots_score': 89.0,
          'recommendations': '[]',
          'quality_status': 'PASSED',
          'confidence_score': 0.94,
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/analysis-report': (_) {
              pushedRoutes.add('/analysis-report');
              return const Scaffold(body: Text('Condition Scores'));
            },
          },
          home: EditorialWorkspaceShell(
            currentIndex: 1,
            onTabSelected: (_) {},
            child: IndexedStack(
              key: stackKey,
              sizing: StackFit.expand,
              index: 1,
              children: [
                const SizedBox.shrink(),
                uploadPage,
                const SizedBox.shrink(),
                const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Valid upload at 1440x900 -> resize to 390x844 preserves Ready badge & enabled Analyze Skin
      await tester.tap(find.text('Choose Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Ready for Analysis'), findsOneWidget);

      await setViewport(const Size(390, 844));
      expect(find.text('Ready for Analysis'), findsOneWidget);
      final validAnalyzeNode = tester.getSemantics(find.widgetWithText(CustomButton, 'Analyze Skin'));
      expect(validAnalyzeNode.flagsCollection.isEnabled, ui.Tristate.isTrue);

      // 2. Retake Photo at 390x844 resets cleanly back to chooser
      final retakeFinder = find.widgetWithText(CustomButton, 'Retake Photo');
      await tester.ensureVisible(retakeFinder);
      await tester.tap(retakeFinder);
      await tester.pumpAndSettle();
      expect(find.text('Choose Gallery'), findsOneWidget);
      expect(find.text('Ready for Analysis'), findsNothing);

      // 3. Invalid upload at 1440x900 -> resize to 390x844 preserves rejection badge & disabled Semantics
      await setViewport(const Size(1440, 900));
      nextValidationError = 'FACE_TOO_SMALL';
      await tester.tap(find.text('Choose Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Not Ready — Face Too Small'), findsOneWidget);

      await setViewport(const Size(390, 844));
      expect(find.text('Not Ready — Face Too Small'), findsOneWidget);
      final disabledAnalyzeNode = tester.getSemantics(find.widgetWithText(CustomButton, 'Analyze Skin'));
      expect(disabledAnalyzeNode.flagsCollection.isEnabled, ui.Tristate.isFalse);

      // Reset at 1440x900 cleanly
      await setViewport(const Size(1440, 900));
      await tester.tap(find.widgetWithText(CustomButton, 'Retake Photo'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Gallery'), findsOneWidget);

      // 4. Valid upload at 1440x900 -> resize to 390x844 -> Analyze Skin navigates to Analysis Report
      nextValidationError = null;
      await tester.tap(find.text('Choose Gallery'));
      await tester.pumpAndSettle();
      await setViewport(const Size(390, 844));
      final analyzeBtnMobile = find.widgetWithText(CustomButton, 'Analyze Skin');
      await tester.ensureVisible(analyzeBtnMobile);
      await tester.tap(analyzeBtnMobile);
      await tester.pumpAndSettle();

      expect(pushedRoutes, ['/analysis-report']);
      expect(find.text('Condition Scores'), findsOneWidget);
      semanticsHandle.dispose();
    },
  );
}
