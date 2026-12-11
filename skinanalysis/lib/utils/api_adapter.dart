import 'dart:convert';
import 'dart:typed_data';
import '../models/analysis_model.dart';

/// Adapter utility converting backend FastAPI responses into Flutter AnalysisModel representations.
/// Note: user_id is assigned a client placeholder of 0; all actual user isolation and ownership
/// are verified and enforced server-side using cryptographically signed JWT tokens.
class ApiAdapter {
  ApiAdapter._();

  /// Converts a backend AnalysisResponse JSON map to a map compatible with AnalysisModel.fromMap.
  /// [localImagePath] can be passed to preserve the local preview file path on the device.
  static Map<String, dynamic> responseToModelMap(
    Map<String, dynamic> json, {
    String? localImagePath,
    Uint8List? imageBytes,
  }) {
    String recommendationsJson = '[]';
    final rawRecs = json['recommendations'];
    if (rawRecs is String) {
      recommendationsJson = rawRecs;
    } else if (rawRecs is List) {
      final formattedList = <String>[];
      for (final item in rawRecs) {
        if (item is String) {
          formattedList.add(item);
        } else if (item is Map) {
          final title = item['title'] ?? '';
          final desc = item['description'] ?? item['details'] ?? '';
          final category = item['category'] ?? '';
          if (title.toString().isNotEmpty) {
            formattedList.add(
              category.toString().isNotEmpty
                  ? '[$category] $title: $desc'
                  : '$title: $desc',
            );
          }
        }
      }
      recommendationsJson = jsonEncode(formattedList);
    }

    return {
      'id': null,
      'user_id': 0, // Client placeholder; backend controls actual user identity via JWT
      'image_path': localImagePath ?? (json['image_path'] ?? ''),
      'image_bytes': imageBytes,
      'analysis_date': json['analysis_date'] ?? DateTime.now().toIso8601String(),
      'overall_score': ((json['overall_score'] ?? 70.0) as num).toDouble(),
      'acne_score': ((json['acne_score'] ?? 70.0) as num).toDouble(),
      'redness_score': ((json['redness_score'] ?? 70.0) as num).toDouble(),
      'dryness_score': ((json['dryness_score'] ?? 70.0) as num).toDouble(), // Represents texture/roughness
      'dark_spots_score': ((json['dark_spots_score'] ?? 70.0) as num).toDouble(),
      'recommendations': recommendationsJson,
      'comparison_notes': json['comparison_notes'],
      'quality_status': json['quality_status'],
      'confidence_score': json['confidence_score'],
      'explanation': json['explanation'],
    };
  }

  /// Converts a backend AnalysisResponse JSON map directly to an AnalysisModel instance.
  static AnalysisModel responseToAnalysisModel(
    Map<String, dynamic> json, {
    String? localImagePath,
    Uint8List? imageBytes,
  }) {
    return AnalysisModel.fromMap(
      responseToModelMap(
        json,
        localImagePath: localImagePath,
        imageBytes: imageBytes,
      ),
    );
  }

  /// Converts a single backend AnalysisHistoryItem JSON map into an AnalysisModel instance.
  static AnalysisModel historyItemToAnalysisModel(Map<String, dynamic> item) {
    return AnalysisModel.fromMap({
      'id': null,
      'user_id': 0,
      'image_path': item['image_path'] ?? '',
      'analysis_date': item['analysis_date'] ?? DateTime.now().toIso8601String(),
      'overall_score': ((item['overall_score'] ?? 70.0) as num).toDouble(),
      'acne_score': ((item['acne_score'] ?? 70.0) as num).toDouble(),
      'redness_score': ((item['redness_score'] ?? 70.0) as num).toDouble(),
      'dryness_score': ((item['dryness_score'] ?? 70.0) as num).toDouble(),
      'dark_spots_score': ((item['dark_spots_score'] ?? 70.0) as num).toDouble(),
      'recommendations': '[]',
      'comparison_notes': null,
    });
  }
}

