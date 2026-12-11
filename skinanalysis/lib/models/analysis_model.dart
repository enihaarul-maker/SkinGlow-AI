import 'dart:ui';

class AnalysisModel {
  final int? id;
  final int userId;
  final String imagePath;
  final DateTime analysisDate;
  final double overallScore;
  final double acneScore;
  final double rednessScore;
  final double drynessScore;
  final double darkSpotsScore;
  final String recommendations;
  final String? comparisonNotes;
  final double confidenceScore;
  final String qualityStatus;
  final Map<String, dynamic>? explanation;

  AnalysisModel({
    this.id,
    required this.userId,
    required this.imagePath,
    required this.analysisDate,
    required this.overallScore,
    required this.acneScore,
    required this.rednessScore,
    required this.drynessScore,
    required this.darkSpotsScore,
    required this.recommendations,
    this.comparisonNotes,
    this.confidenceScore = 0.95,
    this.qualityStatus = 'PASSED',
    this.explanation,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'user_id': userId,
      'image_path': imagePath,
      'analysis_date': analysisDate.toIso8601String(),
      'overall_score': overallScore,
      'acne_score': acneScore,
      'redness_score': rednessScore,
      'dryness_score': drynessScore,
      'dark_spots_score': darkSpotsScore,
      'recommendations': recommendations,
      'comparison_notes': comparisonNotes,
      'confidence_score': confidenceScore,
      'quality_status': qualityStatus,
    };
  }

  factory AnalysisModel.fromMap(Map<String, dynamic> map) {
    return AnalysisModel(
      id: map['id'] is int ? map['id'] as int : null,
      userId: map['user_id'] is int ? map['user_id'] as int : 0,
      imagePath: (map['image_path'] ?? '') as String,
      analysisDate: map['analysis_date'] != null
          ? DateTime.parse(map['analysis_date'] as String)
          : DateTime.now(),
      overallScore: ((map['overall_score'] ?? 70.0) as num).toDouble(),
      acneScore: ((map['acne_score'] ?? 70.0) as num).toDouble(),
      rednessScore: ((map['redness_score'] ?? 70.0) as num).toDouble(),
      drynessScore: ((map['dryness_score'] ?? 70.0) as num).toDouble(),
      darkSpotsScore: ((map['dark_spots_score'] ?? 70.0) as num).toDouble(),
      recommendations: (map['recommendations'] ?? '[]') as String,
      comparisonNotes: map['comparison_notes'] as String?,
      confidenceScore: ((map['confidence_score'] ?? 0.95) as num).toDouble(),
      qualityStatus: (map['quality_status'] ?? 'PASSED') as String,
      explanation: map['explanation'] is Map<String, dynamic>
          ? map['explanation'] as Map<String, dynamic>
          : (map['explanation'] is Map
              ? Map<String, dynamic>.from(map['explanation'] as Map)
              : null),
    );
  }

  double get textureScore => drynessScore;
  String get textureLabel => getLabel(drynessScore);
  String get acneLabel => getLabel(acneScore);
  String get rednessLabel => getLabel(rednessScore);
  String get drynessLabel => getLabel(drynessScore); // Kept for backward compatibility
  String get darkSpotsLabel => getLabel(darkSpotsScore);
  String get overallLabel => getLabel(overallScore);

  static String getLabel(double score) {
    if (score >= 80) return 'Excellent';
    if (score >= 60) return 'Good';
    if (score >= 40) return 'Fair';
    if (score >= 20) return 'Needs Attention';
    return 'Concerning';
  }

  static Color getScoreColor(double score) {
    if (score >= 80) return const Color(0xFF3B7A57);
    if (score >= 60) return const Color(0xFF5D8A6E);
    if (score >= 40) return const Color(0xFFC98A3A);
    if (score >= 20) return const Color(0xFFD16D43);
    return const Color(0xFFC24B4B);
  }
}
