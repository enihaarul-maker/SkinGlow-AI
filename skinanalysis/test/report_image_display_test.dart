import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinanalysis/models/analysis_model.dart';
import 'package:skinanalysis/screens/analysis_report_screen.dart';
import 'package:skinanalysis/utils/api_adapter.dart';
import 'package:skinanalysis/widgets/score_explainability_section.dart';

/// Builds a valid minimal RGB PNG in memory at the exact pixel dimensions [w] x [h]
/// so Flutter's Image codec can decode real natural image sizes inside widget tests.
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

  final ihdr = [
    ...u32be(w),
    ...u32be(h),
    8, // bit depth
    0, // grayscale
    0, // compression
    0, // filter
    0, // interlace
  ];

  // Filter byte 0 followed by w grayscale pixels per row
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

Map<String, dynamic> _buildReportMap({
  required int imgWidth,
  required int imgHeight,
  required Uint8List imageBytes,
  bool includeExplanation = true,
  Map<String, dynamic>? faceBoxNorm,
  List<Map<String, dynamic>>? spotBoxes,
}) {
  final backendResponse = <String, dynamic>{
    'id': 'scan-${imgWidth}x$imgHeight',
    'user_id': 'user-1',
    'image_path': 'uploads/face.png',
    'analysis_date': '2026-12-07T18:00:00Z',
    'overall_score': 88.0,
    'acne_score': 90.0,
    'redness_score': 89.0,
    'dryness_score': 87.0,
    'dark_spots_score': 85.0,
    'recommendations': '["Gentle Cleanser: Cleanse daily"]',
    'comparison_notes': 'Baseline scan established.',
    'quality_status': 'PASSED',
    'confidence_score': 0.93,
    if (includeExplanation)
      'explanation': {
        'is_heuristic': true,
        'is_legacy_fallback': false,
        'overall': {
          'overall_score': 88.0,
          'formula': '0.30 × Acne + 0.25 × Redness + 0.25 × Dark Spots + 0.20 × Texture',
          'contributions': [
            {'metric_key': 'acne', 'display_name': 'Acne', 'weight': 0.30, 'score': 90.0, 'weighted_contribution': 27.0},
            {'metric_key': 'redness', 'display_name': 'Redness', 'weight': 0.25, 'score': 89.0, 'weighted_contribution': 22.25},
            {'metric_key': 'dark_spots', 'display_name': 'Dark Spots', 'weight': 0.25, 'score': 85.0, 'weighted_contribution': 21.25},
            {'metric_key': 'dryness', 'display_name': 'Texture', 'weight': 0.20, 'score': 87.0, 'weighted_contribution': 17.4},
          ],
          'raw_weighted_sum': 87.9,
          'methodology_note': 'Weighted composite.',
        },
        'metrics': [
          {
            'metric_key': 'acne',
            'display_name': 'Acne',
            'score': 90.0,
            'weight': 0.30,
            'weighted_contribution': 27.0,
            'raw_severity': 0.07,
            'formula': 'DoG',
            'measured_features': {'candidate_count': 0},
            'thresholds_and_parameters': {},
            'influencing_factors': ['No elevated clusters.'],
            'summary': 'Clear.',
            'supports_spatial_overlay': true,
            'overlay_limitation': 'Optical highlights only.',
            'candidate_regions': [],
          },
          {
            'metric_key': 'redness',
            'display_name': 'Redness',
            'score': 89.0,
            'weight': 0.25,
            'weighted_contribution': 22.25,
            'raw_severity': 0.08,
            'formula': 'a* spread',
            'measured_features': {'median_lab_a': 134.0},
            'thresholds_and_parameters': {},
            'influencing_factors': ['Even a* distribution.'],
            'summary': 'Even.',
            'supports_spatial_overlay': false,
            'overlay_limitation': 'None.',
            'candidate_regions': [],
          },
          {
            'metric_key': 'dark_spots',
            'display_name': 'Dark Spots',
            'score': 85.0,
            'weight': 0.25,
            'weighted_contribution': 21.25,
            'raw_severity': 0.14,
            'formula': 'L* local drop',
            'measured_features': {'candidate_count': spotBoxes?.length ?? 0},
            'thresholds_and_parameters': {},
            'influencing_factors': ['Localized contrast.'],
            'summary': 'Localized.',
            'supports_spatial_overlay': true,
            'overlay_limitation': 'Optical highlights only.',
            'candidate_regions': spotBoxes ?? [],
          },
          {
            'metric_key': 'dryness',
            'display_name': 'Texture',
            'score': 87.0,
            'weight': 0.20,
            'weighted_contribution': 17.4,
            'raw_severity': 0.11,
            'formula': 'L* residual',
            'measured_features': {'roughness_index': 2.5},
            'thresholds_and_parameters': {},
            'influencing_factors': ['Smooth baseline.'],
            'summary': 'Smooth.',
            'supports_spatial_overlay': false,
            'overlay_limitation': 'Global statistical metric.',
            'candidate_regions': [],
          },
        ],
        'image_quality': {
          'image_width': imgWidth,
          'image_height': imgHeight,
          'canonical_face_size': 256,
          'blur_variance': 150.0,
          'average_luminance': 142.0,
          'face_detected': true,
          'face_count': 1,
          'detector_used': 'OpenCV YuNet CNN',
          'face_box_normalized': ?faceBoxNorm,
          'skin_pixel_count': 24000,
          'interior_skin_pixel_count': 20000,
          'skin_coverage_ratio': 0.42,
          'sharpness_factor': 1.0,
          'illumination_factor': 0.9,
          'confidence_score': 0.93,
          'confidence_formula': 'weighted',
          'quality_status': 'PASSED',
        },
        'limitations': ['Experimental optical heuristics only.'],
      },
  };

  return ApiAdapter.responseToModelMap(
    backendResponse,
    imageBytes: imageBytes,
  );
}

void main() {
  testWidgets('Full-face portrait preserves full aspect ratio with BoxFit.contain', (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bytes = _buildTestPng(60, 90); // 2:3 vertical full-face portrait
    final modelMap = _buildReportMap(
      imgWidth: 600,
      imgHeight: 900,
      imageBytes: bytes,
    );

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: RouteSettings(arguments: modelMap),
          builder: (_) => const AnalysisReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final imageFinder = find.byType(Image).first;
    final imgWidget = tester.widget<Image>(imageFinder);
    expect(imgWidget.fit, BoxFit.contain);
    expect(imgWidget.height, isNull);

    final renderSize = tester.getSize(imageFinder);
    expect(renderSize.width / renderSize.height, closeTo(600 / 900, 0.02));
    // Must not shrink down to the old cropped 200px banner across full width
    expect(renderSize.height, greaterThan(250));
  });

  testWidgets('Oversized square close-up preserves 1:1 ratio with BoxFit.contain', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bytes = _buildTestPng(50, 50); // 1:1 close-up
    final modelMap = _buildReportMap(
      imgWidth: 500,
      imgHeight: 500,
      imageBytes: bytes,
      includeExplanation: false, // Verify decoded bytes alone also preserve 1:1 without explanation
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          onGenerateRoute: (_) => MaterialPageRoute(
            settings: RouteSettings(arguments: modelMap),
            builder: (_) => const AnalysisReportScreen(),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    final imageFinder = find.byType(Image).first;
    final imgWidget = tester.widget<Image>(imageFinder);
    expect(imgWidget.fit, BoxFit.contain);

    final renderSize = tester.getSize(imageFinder);
    expect(renderSize.width / renderSize.height, closeTo(1.0, 0.02));
  });

  testWidgets('Distant off-center wide & ultra-tall photos align main image and Visual Region Inspection overlays', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // 1. Wide distant off-center 16:9 photo (1600x900)
    final wideBytes = _buildTestPng(160, 90);
    final wideMap = _buildReportMap(
      imgWidth: 1600,
      imgHeight: 900,
      imageBytes: wideBytes,
      faceBoxNorm: {
        'x': 0.65,
        'y': 0.20,
        'width': 0.15,
        'height': 0.30,
        'metric': 'face_roi',
        'note': 'Detected off-center face ROI',
      },
      spotBoxes: [
        {
          'x': 0.70,
          'y': 0.32,
          'width': 0.03,
          'height': 0.05,
          'metric': 'dark_spots',
          'note': 'Spot candidate',
        },
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: RouteSettings(arguments: wideMap),
          builder: (_) => const AnalysisReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainImage = tester.widget<Image>(find.byType(Image).first);
    expect(mainImage.fit, BoxFit.contain);
    final mainSize = tester.getSize(find.byType(Image).first);
    expect(mainSize.width / mainSize.height, closeTo(1600 / 900, 0.02));

    // Expand explainability section and check Visual Region Inspection consistency + overlay alignment
    await tester.ensureVisible(find.text('How is this score calculated?'));
    await tester.tap(find.text('How is this score calculated?'));
    await tester.pumpAndSettle();

    final overlayFinder = find.descendant(
      of: find.byType(ScoreExplainabilitySection),
      matching: find.byType(Image),
    );
    expect(overlayFinder, findsOneWidget);
    final overlayImage = tester.widget<Image>(overlayFinder);
    expect(overlayImage.fit, BoxFit.contain);

    final overlayImgRect = tester.getRect(overlayFinder);
    expect(overlayImgRect.width / overlayImgRect.height, closeTo(1600 / 900, 0.02));

    final tooltipFinder = find.descendant(
      of: find.byType(ScoreExplainabilitySection),
      matching: find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Detected off-center face ROI'),
    );
    expect(tooltipFinder, findsOneWidget);
    final roiRect = tester.getRect(tooltipFinder);
    expect((roiRect.left - overlayImgRect.left) / overlayImgRect.width, closeTo(0.65, 0.02));
    expect((roiRect.top - overlayImgRect.top) / overlayImgRect.height, closeTo(0.20, 0.02));
    expect(roiRect.width / overlayImgRect.width, closeTo(0.15, 0.02));
    expect(roiRect.height / overlayImgRect.height, closeTo(0.30, 0.02));
  });

  testWidgets('Ultra-tall portrait preserves exact aspect ratio without 0.5 clamp distortion', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Ultra-tall 9:20 photo (450x1000, aspect 0.45 < old 0.5 clamp) preserves exact 0.45 ratio without overlay drift
    final tallBytes = _buildTestPng(45, 100);
    final tallMap = _buildReportMap(
      imgWidth: 450,
      imgHeight: 1000,
      imageBytes: tallBytes,
      faceBoxNorm: {
        'x': 0.25,
        'y': 0.30,
        'width': 0.50,
        'height': 0.22,
        'metric': 'face_roi',
        'note': 'Tall portrait face ROI',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: RouteSettings(arguments: tallMap),
          builder: (_) => const AnalysisReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tallMainSize = tester.getSize(find.byType(Image).first);
    expect(tallMainSize.width / tallMainSize.height, closeTo(0.45, 0.02));

    await tester.ensureVisible(find.text('How is this score calculated?'));
    await tester.tap(find.text('How is this score calculated?'));
    await tester.pumpAndSettle();

    final tallOverlayRect = tester.getRect(
      find.descendant(
        of: find.byType(ScoreExplainabilitySection),
        matching: find.byType(Image),
      ),
    );
    expect(tallOverlayRect.width / tallOverlayRect.height, closeTo(0.45, 0.02));

    final tallRoiRect = tester.getRect(
      find.descendant(
        of: find.byType(ScoreExplainabilitySection),
        matching: find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Tall portrait face ROI'),
      ),
    );
    expect((tallRoiRect.left - tallOverlayRect.left) / tallOverlayRect.width, closeTo(0.25, 0.02));
    expect((tallRoiRect.top - tallOverlayRect.top) / tallOverlayRect.height, closeTo(0.30, 0.02));
  });

  testWidgets('Mobile-width container keeps wide image uncropped and overlay aligned', (tester) async {
    final bytes = _buildTestPng(160, 90);
    final map = _buildReportMap(
      imgWidth: 1600,
      imgHeight: 900,
      imageBytes: bytes,
      faceBoxNorm: {
        'x': 0.15,
        'y': 0.25,
        'width': 0.20,
        'height': 0.40,
        'metric': 'face_roi',
        'note': 'Mobile wide face ROI',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: 520,
                child: ScoreExplainabilitySection(
                  analysis: AnalysisModel.fromMap(map),
                  imageBytes: bytes,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('How is this score calculated?'));
    await tester.pumpAndSettle();

    final overlayRect = tester.getRect(
      find.descendant(
        of: find.byType(ScoreExplainabilitySection),
        matching: find.byType(Image),
      ),
    );
    // Available inner width (~460) is narrower than 280 * 16/9 (~498), so width shrinks cleanly
    expect(overlayRect.width, lessThan(490));
    expect(overlayRect.width / overlayRect.height, closeTo(1600 / 900, 0.02));

    final roiRect = tester.getRect(
      find.descendant(
        of: find.byType(ScoreExplainabilitySection),
        matching: find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Mobile wide face ROI'),
      ),
    );
    expect((roiRect.left - overlayRect.left) / overlayRect.width, closeTo(0.15, 0.02));
    expect((roiRect.top - overlayRect.top) / overlayRect.height, closeTo(0.25, 0.02));
  });
}

