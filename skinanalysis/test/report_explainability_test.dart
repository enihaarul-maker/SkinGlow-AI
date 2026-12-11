import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinanalysis/screens/analysis_report_screen.dart';
import 'package:skinanalysis/utils/api_adapter.dart';

void main() {
  testWidgets('AnalysisReportScreen expands explainability with full backend telemetry', (tester) async {
    final backendResponse = {
      'id': 'scan-1',
      'user_id': 'user-1',
      'image_path': 'uploads/sample.jpg',
      'analysis_date': '2026-12-01T18:00:00Z',
      'overall_score': 86.0,
      'acne_score': 88.2,
      'redness_score': 86.1,
      'dryness_score': 87.3,
      'dark_spots_score': 82.0,
      'recommendations': '["Gentle Cleanser: Cleanse daily"]',
      'comparison_notes': 'Baseline scan established.',
      'quality_status': 'PASSED',
      'confidence_score': 0.94,
      'explanation': {
        'is_heuristic': true,
        'is_legacy_fallback': false,
        'overall': {
          'overall_score': 86.0,
          'formula': '0.30 × Acne + 0.25 × Redness + 0.25 × Dark Spots + 0.20 × Texture',
          'contributions': [
            {'metric_key': 'acne', 'display_name': 'Acne', 'weight': 0.30, 'score': 88.2, 'weighted_contribution': 26.46},
            {'metric_key': 'redness', 'display_name': 'Redness', 'weight': 0.25, 'score': 86.1, 'weighted_contribution': 21.53},
            {'metric_key': 'dark_spots', 'display_name': 'Dark Spots', 'weight': 0.25, 'score': 82.0, 'weighted_contribution': 20.50},
            {'metric_key': 'dryness', 'display_name': 'Texture', 'weight': 0.20, 'score': 87.3, 'weighted_contribution': 17.46},
          ],
          'raw_weighted_sum': 85.95,
          'methodology_note': 'Weighted composite of 4 optical indicators.',
        },
        'metrics': [
          {
            'metric_key': 'acne',
            'display_name': 'Acne',
            'score': 88.2,
            'weight': 0.30,
            'weighted_contribution': 26.46,
            'raw_severity': 0.097,
            'formula': 'density = (count / interior_px) * 10000',
            'measured_features': {'candidate_count': 2, 'interior_skin_pixels': 23000},
            'thresholds_and_parameters': {'dog_threshold': 5.0},
            'influencing_factors': ['Detected 2 candidate red-contrast cluster(s).'],
            'summary': 'Detected 2 localized elevated-a* DoG cluster(s).',
            'supports_spatial_overlay': true,
            'overlay_limitation': 'Optical highlights only.',
            'candidate_regions': [],
          },
          {
            'metric_key': 'redness',
            'display_name': 'Redness',
            'score': 86.1,
            'weight': 0.25,
            'weighted_contribution': 21.53,
            'raw_severity': 0.128,
            'formula': 'spread_excess + erythema_ratio',
            'measured_features': {'median_lab_a': 136.0, 'p90_lab_a': 141.0},
            'thresholds_and_parameters': {'cheek_warmth_tolerance': 3.5},
            'influencing_factors': ['Median CIELAB a* = 136.0'],
            'summary': 'Mild localized a* spread.',
            'supports_spatial_overlay': false,
            'overlay_limitation': 'No contiguous patch >= 16 px² exceeded threshold.',
            'candidate_regions': [],
          },
          {
            'metric_key': 'dark_spots',
            'display_name': 'Dark Spots',
            'score': 82.0,
            'weight': 0.25,
            'weighted_contribution': 20.50,
            'raw_severity': 0.186,
            'formula': 'area_ratio + density',
            'measured_features': {'candidate_count': 3, 'spot_area_ratio': 0.01},
            'thresholds_and_parameters': {'local_bg_sigma': 12.0},
            'influencing_factors': ['Accepted 3 candidate cluster(s).'],
            'summary': 'Detected 3 localized luminance-drop candidate(s).',
            'supports_spatial_overlay': true,
            'overlay_limitation': 'Optical highlights only.',
            'candidate_regions': [],
          },
          {
            'metric_key': 'dryness',
            'display_name': 'Texture',
            'score': 87.3,
            'weight': 0.20,
            'weighted_contribution': 17.46,
            'raw_severity': 0.11,
            'formula': 'roughness_index = 0.55*mean + 0.45*P75',
            'measured_features': {'roughness_index': 2.76},
            'thresholds_and_parameters': {'baseline_offset': 2.3},
            'influencing_factors': ['Mid-frequency L* residual index = 2.76'],
            'summary': 'Mild micro-relief variation.',
            'supports_spatial_overlay': false,
            'overlay_limitation': 'Global statistical roughness metric.',
            'candidate_regions': [],
          },
        ],
        'image_quality': {
          'image_width': 600,
          'image_height': 600,
          'canonical_face_size': 256,
          'blur_variance': 180.0,
          'average_luminance': 138.0,
          'face_detected': true,
          'face_count': 1,
          'detector_used': 'OpenCV YuNet CNN',
          'skin_pixel_count': 26214,
          'interior_skin_pixel_count': 23000,
          'skin_coverage_ratio': 0.40,
          'sharpness_factor': 1.0,
          'illumination_factor': 0.9,
          'confidence_score': 0.94,
          'confidence_formula': 'weighted quality composite',
          'quality_status': 'PASSED',
        },
        'limitations': ['Experimental OpenCV heuristics only; not clinically validated.'],
      },
    };

    final modelMap = ApiAdapter.responseToModelMap(backendResponse);
    expect(modelMap['explanation'], isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: RouteSettings(arguments: modelMap),
          builder: (_) => const AnalysisReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('higher values mean clearer, calmer skin'), findsOneWidget);
    expect(find.textContaining('Higher = clearer skin'), findsWidgets);
    expect(find.text('How is this score calculated?'), findsOneWidget);
    await tester.ensureVisible(find.text('How is this score calculated?'));
    await tester.tap(find.text('How is this score calculated?'));
    await tester.pumpAndSettle();

    expect(find.text('Overall Score Formula'), findsOneWidget);
    expect(find.text('Image Quality & Face Detection'), findsOneWidget);
    expect(find.text('Scope, Uncertainty & Limitations'), findsOneWidget);
    expect(find.textContaining('OpenCV YuNet CNN'), findsOneWidget);
    expect(find.textContaining('higher score = clearer'), findsWidgets);
  });

  testWidgets('AnalysisReportScreen handles missing explanation (older/offline records) gracefully', (tester) async {
    final legacyMap = {
      'id': null,
      'user_id': 0,
      'image_path': '',
      'image_bytes': Uint8List(0),
      'analysis_date': '2026-10-01T10:00:00Z',
      'overall_score': 78.0,
      'acne_score': 80.0,
      'redness_score': 75.0,
      'dryness_score': 76.0,
      'dark_spots_score': 80.0,
      'recommendations': '[]',
      'comparison_notes': null,
      // explanation intentionally omitted
    };

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: RouteSettings(arguments: legacyMap),
          builder: (_) => const AnalysisReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('How is this score calculated?'));
    await tester.tap(find.text('How is this score calculated?'));
    await tester.pumpAndSettle();

    expect(find.text('Overall Score Formula'), findsOneWidget);
    expect(find.text('Scope, Uncertainty & Limitations'), findsOneWidget);
  });
}
