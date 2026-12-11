enum IngredientSafetyCategory {
  beneficial,
  neutral,
  concern,
  unknown,
}

/// Structured representation of a cosmetic ingredient conforming to INCI standards
/// and European Commission CosIng database specifications.
class IngredientItem {
  final String name; // Standard INCI Name
  final List<String> aliases; // Alternative names, trade names, and spelling variations
  final IngredientSafetyCategory category;
  final String function; // Primary cosmetic / dermatological role
  final int comedogenicRating; // 0 - 5 scale, or -1 if unrated/irrelevant
  final int irritancyRating; // 0 - 5 scale, or -1 if unrated/irrelevant
  final String description; // Science-backed plain-language explanation
  final List<String> benefits; // Evidence-supported physiological actions
  final List<String> cautions; // Usage cautions, concentration notes, skin type considerations
  final String matchedText; // The exact raw token as pasted by the user

  // External Data Source & Regulatory Fields
  final String dataSource; // 'SkinGlow Curated Base', 'EU CosIng Database', 'NCBI PubChem Registry', 'Local Cache'
  final String regulatoryStatus; // e.g., 'EU Annex III (Restricted)', 'EU Annex V (Preservative)', 'EU CosIng Listed'
  final String? casNumber; // Chemical Abstracts Service registry number (e.g., '58-08-2')
  final bool isVerifiedIdentity; // True if verified against an official cosmetic/chemical registry

  const IngredientItem({
    required this.name,
    this.aliases = const [],
    required this.category,
    required this.function,
    this.comedogenicRating = -1,
    this.irritancyRating = -1,
    required this.description,
    this.benefits = const [],
    this.cautions = const [],
    this.matchedText = '',
    this.dataSource = 'SkinGlow Curated Base',
    this.regulatoryStatus = 'EU CosIng Listed (Cosmetic Substance)',
    this.casNumber,
    this.isVerifiedIdentity = true,
  });

  IngredientItem copyWith({
    String? matchedText,
    String? dataSource,
    String? regulatoryStatus,
    String? casNumber,
    bool? isVerifiedIdentity,
  }) {
    return IngredientItem(
      name: name,
      aliases: aliases,
      category: category,
      function: function,
      comedogenicRating: comedogenicRating,
      irritancyRating: irritancyRating,
      description: description,
      benefits: benefits,
      cautions: cautions,
      matchedText: matchedText ?? this.matchedText,
      dataSource: dataSource ?? this.dataSource,
      regulatoryStatus: regulatoryStatus ?? this.regulatoryStatus,
      casNumber: casNumber ?? this.casNumber,
      isVerifiedIdentity: isVerifiedIdentity ?? this.isVerifiedIdentity,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'aliases': aliases,
      'category': category.name,
      'function': function,
      'comedogenicRating': comedogenicRating,
      'irritancyRating': irritancyRating,
      'description': description,
      'benefits': benefits,
      'cautions': cautions,
      'matchedText': matchedText,
      'dataSource': dataSource,
      'regulatoryStatus': regulatoryStatus,
      'casNumber': casNumber,
      'isVerifiedIdentity': isVerifiedIdentity,
    };
  }

  factory IngredientItem.fromJson(Map<String, dynamic> json) {
    IngredientSafetyCategory cat = IngredientSafetyCategory.unknown;
    final catName = json['category'] as String?;
    if (catName != null) {
      cat = IngredientSafetyCategory.values.firstWhere(
        (e) => e.name == catName,
        orElse: () => IngredientSafetyCategory.unknown,
      );
    }

    return IngredientItem(
      name: json['name'] as String? ?? 'Unknown',
      aliases: (json['aliases'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      category: cat,
      function: json['function'] as String? ?? 'Cosmetic Ingredient',
      comedogenicRating: (json['comedogenicRating'] as num?)?.toInt() ?? -1,
      irritancyRating: (json['irritancyRating'] as num?)?.toInt() ?? -1,
      description: json['description'] as String? ?? '',
      benefits: (json['benefits'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      cautions: (json['cautions'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      matchedText: json['matchedText'] as String? ?? '',
      dataSource: json['dataSource'] as String? ?? 'Local Cache',
      regulatoryStatus: json['regulatoryStatus'] as String? ?? 'Cosmetic Substance',
      casNumber: json['casNumber'] as String?,
      isVerifiedIdentity: json['isVerifiedIdentity'] as bool? ?? true,
    );
  }
}

/// Generic, brand-agnostic result of analyzing any cosmetic formulation.
class IngredientAnalysisResult {
  final int totalIngredients;
  final int recognizedCount;
  final int unrecognizedCount;
  final int beneficialCount;
  final int neutralCount;
  final int concernCount;

  /// Percentage of ingredients found in database (0.0 to 100.0)
  final double databaseCoveragePercent;

  /// Counts by source
  final int localVerifiedCount;
  final int cosingVerifiedCount;
  final int cachedLookupCount;

  /// Formulation assessment profile rather than an arbitrary safe/unsafe verdict
  final String formulationProfile;
  final String summaryDetails;

  final List<IngredientItem> ingredients;
  final List<String> keyActiveHighlights;
  final List<String> formulationCautions;
  final List<String> uncatalogedIngredients;

  const IngredientAnalysisResult({
    required this.totalIngredients,
    required this.recognizedCount,
    required this.unrecognizedCount,
    required this.beneficialCount,
    required this.neutralCount,
    required this.concernCount,
    required this.databaseCoveragePercent,
    this.localVerifiedCount = 0,
    this.cosingVerifiedCount = 0,
    this.cachedLookupCount = 0,
    required this.formulationProfile,
    required this.summaryDetails,
    required this.ingredients,
    this.keyActiveHighlights = const [],
    this.formulationCautions = const [],
    this.uncatalogedIngredients = const [],
  });
}
