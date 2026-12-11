import 'dart:convert';
import 'dart:io';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/analysis_model.dart';
import '../models/profile_model.dart';
import '../utils/constants.dart';

class GeminiService {
  static final GeminiService instance = GeminiService._internal();

  GeminiService._internal();

  Future<AnalysisModel> analyzeSkin({
    required File imageFile,
    required int userId,
    required ProfileModel profile,
    List<AnalysisModel>? previousAnalyses,
  }) async {
    final imageBytes = await imageFile.readAsBytes();
    final mimeType = lookupMimeType(imageFile.path) ?? 'image/jpeg';

    final prompt = _buildPrompt(profile, previousAnalyses);

    final content = Content.multi([
      TextPart(prompt),
      DataPart(mimeType, imageBytes),
    ]);

    // Dynamically retrieve user-configured Gemini API Key from SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    final apiKey = prefs.getString('custom_gemini_api_key') ?? AppConstants.geminiApiKey;

    final model = GenerativeModel(
      model: AppConstants.geminiModel,
      apiKey: apiKey.trim(),
    );

    final response = await model.generateContent([content]);
    final responseText = response.text ?? '';

    return _parseResponse(responseText, userId, imageFile.path);
  }

  AnalysisModel _parseResponse(
    String responseText,
    int userId,
    String imagePath,
  ) {
    try {
      final jsonStr = _extractJson(responseText);
      final Map<String, dynamic> data = json.decode(jsonStr);

      final recommendations = data['recommendations'] as List<dynamic>;

      return AnalysisModel(
        userId: userId,
        imagePath: imagePath,
        analysisDate: DateTime.now(),
        overallScore: _clampScore((data['overall_score'] as num).toDouble()),
        acneScore: _clampScore((data['acne_score'] as num).toDouble()),
        rednessScore: _clampScore((data['redness_score'] as num).toDouble()),
        drynessScore: _clampScore((data['dryness_score'] as num).toDouble()),
        darkSpotsScore:
            _clampScore((data['dark_spots_score'] as num).toDouble()),
        recommendations: json.encode(recommendations),
        comparisonNotes: data['comparison_notes'] as String?,
      );
    } catch (e) {
      // Fallback if parsing fails — return a default analysis
      return AnalysisModel(
        userId: userId,
        imagePath: imagePath,
        analysisDate: DateTime.now(),
        overallScore: 65,
        acneScore: 70,
        rednessScore: 75,
        drynessScore: 60,
        darkSpotsScore: 68,
        recommendations: json.encode([
          'Maintain a consistent skincare routine with gentle cleanser.',
          'Apply sunscreen daily with SPF 30 or higher.',
          'Stay hydrated by drinking at least 8 glasses of water.',
          'Use a moisturizer suitable for your skin type.',
          'Consult a dermatologist for personalized advice.',
        ]),
        comparisonNotes: null,
      );
    }
  }

  double _clampScore(double score) {
    if (score < 0) return 0;
    if (score > 100) return 100;
    return score;
  }

  String _buildPrompt(
    ProfileModel profile,
    List<AnalysisModel>? previousAnalyses,
  ) {
    final hasHistory =
        previousAnalyses != null && previousAnalyses.isNotEmpty;

    String historySection = '';
    if (hasHistory) {
      historySection = '\n\nPrevious Analysis History:\n';
      for (int i = 0; i < previousAnalyses.length; i++) {
        final a = previousAnalyses[i];
        historySection += '''
Scan ${i + 1} (${a.analysisDate.toIso8601String().split('T')[0]}):
- Overall: ${a.overallScore.toStringAsFixed(0)}, Acne: ${a.acneScore.toStringAsFixed(0)}, Redness: ${a.rednessScore.toStringAsFixed(0)}, Dryness: ${a.drynessScore.toStringAsFixed(0)}, Dark Spots: ${a.darkSpotsScore.toStringAsFixed(0)}
''';
      }
    }

    return '''
You are a dermatology AI assistant. Analyze the provided facial skin image and return ONLY a valid JSON object with absolutely no other text, markdown formatting, or explanation.

User Profile:
- Age: ${profile.age}
- Gender: ${profile.gender}
- Height: ${profile.height.toStringAsFixed(0)} cm
- Weight: ${profile.weight.toStringAsFixed(0)} kg
- Skin Type: ${profile.skinType}
${profile.allergies != null && profile.allergies!.isNotEmpty ? '- Known Allergies: ${profile.allergies}' : ''}
$historySection

Return EXACTLY this JSON structure:
{
  "overall_score": <number 0-100>,
  "acne_score": <number 0-100>,
  "redness_score": <number 0-100>,
  "dryness_score": <number 0-100>,
  "dark_spots_score": <number 0-100>,
  "recommendations": [
    "<tip 1>",
    "<tip 2>",
    "<tip 3>",
    "<tip 4>",
    "<tip 5>"
  ]${hasHistory ? ',\n  "comparison_notes": "<brief 1-2 sentence comparison with previous scans>"' : ''}
}

SCORING GUIDE:
- 100 = Perfect, no issues detected
- 80-99 = Excellent condition
- 60-79 = Good, minor issues
- 40-59 = Fair, moderate issues  
- 20-39 = Needs attention
- 0-19 = Severe issues

Provide 5 personalized skincare recommendations based on the analysis and user profile.
Keep each recommendation concise (1 sentence max).
RETURN ONLY THE RAW JSON OBJECT, NO MARKDOWN, NO CODE BLOCKS.
''';
  }

  String _extractJson(String text) {
    // Remove markdown code blocks if present
    String cleaned = text.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    } else if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    cleaned = cleaned.trim();

    // Try to find JSON object
    final jsonRegex = RegExp(r'\{[\s\S]*\}');
    final match = jsonRegex.firstMatch(cleaned);
    if (match != null) {
      return match.group(0)!;
    }
    return cleaned;
  }

}
