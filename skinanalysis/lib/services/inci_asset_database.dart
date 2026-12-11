import 'dart:convert';
import '../models/ingredient_model.dart';
import 'ingredient_data_source.dart';

/// Type alias for the asset loader function.
/// In Flutter, this is wired to `rootBundle.loadString(assetPath)`.
/// In tests (plain Dart), this can be wired to `File(assetPath).readAsString()`.
typedef AssetLoader = Future<String> Function(String assetPath);

/// Asset-bundled INCI Ingredient Database.
///
/// Loads 500+ cosmetic INCI ingredients from `assets/data/inci_database.json`.
/// 
/// Architecture (Flutter Web & Native compatible):
/// - Pure Dart — does NOT import `package:flutter/services.dart`
/// - Uses an injectable [AssetLoader] function wired to `rootBundle.loadString` from Flutter
/// - Falls back gracefully if no loader is configured or the asset fails to load
/// - Builds O(1) HashMaps for primary names and aliases
/// - Thread-safe: single Future initialization prevents concurrent loads
///
/// Usage in Flutter (from initState or main()):
/// ```dart
/// InciAssetDatabase.instance.configureLoader(
///   (path) => rootBundle.loadString(path)
/// );
/// await InciAssetDatabase.instance.ensureLoaded();
/// ```
class InciAssetDatabase implements IngredientDataSource {
  static final InciAssetDatabase instance = InciAssetDatabase._internal();
  InciAssetDatabase._internal();

  static const String _assetPath = 'assets/data/inci_database.json';

  final Map<String, IngredientItem> _primaryIndex = {};
  final Map<String, IngredientItem> _aliasIndex = {};

  bool _isLoaded = false;
  Future<void>? _loadFuture;
  AssetLoader? _loader;

  @override
  String get sourceName => 'SkinGlow INCI Asset Database (500+ ingredients)';

  /// Configures the asset loader function.
  /// Must be called before [ensureLoaded] for asset loading to work.
  /// In Flutter: inject `(path) => rootBundle.loadString(path)`
  void configureLoader(AssetLoader loader) {
    _loader = loader;
    // Reset so a new load attempt can be made if loader is reconfigured
    if (!_isLoaded) {
      _loadFuture = null;
    }
  }

  /// Ensures the database is loaded (lazy, one-shot initialization).
  Future<void> ensureLoaded() {
    _loadFuture ??= _loadAsset();
    return _loadFuture!;
  }

  Future<void> _loadAsset() async {
    if (_isLoaded) return;
    final loader = _loader;
    if (loader == null) {
      // No loader configured — asset DB unavailable, other sources continue to function
      return;
    }
    try {
      final jsonString = await loader(_assetPath);
      final Map<String, dynamic> data = json.decode(jsonString);
      final List<dynamic> entries = data['ingredients'] as List<dynamic>? ?? [];

      for (final entry in entries) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          final item = _parseEntry(entry);
          final normalizedName = _normalize(item.name);

          // Only insert if not already present (first occurrence wins)
          if (!_primaryIndex.containsKey(normalizedName)) {
            _primaryIndex[normalizedName] = item;
          }

          // Index all aliases
          for (final alias in item.aliases) {
            final normalizedAlias = _normalize(alias);
            if (normalizedAlias.isNotEmpty && !_aliasIndex.containsKey(normalizedAlias)) {
              _aliasIndex[normalizedAlias] = item;
            }
          }
        } catch (_) {
          // Skip malformed entries
        }
      }
      _isLoaded = true;
    } catch (_) {
      // Asset load failure is non-fatal — other databases continue to function
      _isLoaded = false;
    }
  }

  IngredientItem _parseEntry(Map<String, dynamic> entry) {
    IngredientSafetyCategory cat = IngredientSafetyCategory.neutral;
    final catStr = entry['category'] as String? ?? 'neutral';
    switch (catStr) {
      case 'beneficial':
        cat = IngredientSafetyCategory.beneficial;
        break;
      case 'concern':
        cat = IngredientSafetyCategory.concern;
        break;
      case 'unknown':
        cat = IngredientSafetyCategory.unknown;
        break;
      default:
        cat = IngredientSafetyCategory.neutral;
    }

    final aliases = (entry['aliases'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        <String>[];
    final benefits = (entry['benefits'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
    final cautions = (entry['cautions'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];

    final casNumber = entry['cas'] as String?;

    // Determine regulatory status from JSON if provided, otherwise infer
    final String regulatoryStatus = (entry['regulatoryStatus'] as String?)?.isNotEmpty == true
        ? entry['regulatoryStatus'] as String
        : (cat == IngredientSafetyCategory.concern
            ? 'Restricted / Requires Caution'
            : (casNumber != null && casNumber.isNotEmpty
                ? 'INCI Listed Cosmetic Substance'
                : 'Cosmetic Ingredient'));

    final String dataSource = (entry['dataSource'] as String?)?.isNotEmpty == true
        ? entry['dataSource'] as String
        : 'EU CosIng Database';

    return IngredientItem(
      name: entry['name'] as String? ?? 'Unknown',
      aliases: aliases,
      category: cat,
      function: entry['function'] as String? ?? 'Cosmetic Ingredient',
      comedogenicRating: (entry['comedogenicRating'] as num?)?.toInt() ?? -1,
      irritancyRating: (entry['irritancyRating'] as num?)?.toInt() ?? -1,
      description: entry['description'] as String? ?? '',
      benefits: benefits,
      cautions: cautions,
      dataSource: dataSource,
      regulatoryStatus: regulatoryStatus,
      casNumber: casNumber?.isNotEmpty == true ? casNumber : null,
      isVerifiedIdentity: true,
    );
  }

  String _normalize(String name) {
    return name.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Synchronous lookup with multi-convention and botanical resolution.
  /// Only works after [ensureLoaded] completes.
  @override
  IngredientItem? lookupSync(String name) {
    if (!_isLoaded) return null;
    final key = _normalize(name);
    if (key.isEmpty) return null;

    // 1. Direct O(1) primary or alias match
    final direct = _primaryIndex[key] ?? _aliasIndex[key];
    if (direct != null) return direct;

    // 2. Bilingual or slash-separated names (e.g. "Water / Aqua / Eau", "Water/Aqua")
    if (key.contains('/')) {
      final parts = key.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty);
      for (final part in parts) {
        final match = _primaryIndex[part] ?? _aliasIndex[part];
        if (match != null) return match;
      }
    }

    // 3. Parenthetical common names (e.g. "Centella Asiatica (Gotu Kola) Extract", "Butyrospermum Parkii (Shea) Butter")
    if (key.contains('(') && key.contains(')')) {
      // 3a. Try without parenthetical content: "Centella Asiatica (Gotu Kola) Extract" -> "Centella Asiatica Extract"
      final noParens = key.replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ').trim();
      if (noParens.isNotEmpty && noParens != key) {
        final match = _primaryIndex[noParens] ?? _aliasIndex[noParens];
        if (match != null) return match;
      }

      // 3b. Try just the parenthetical content: "(Shea Butter)" -> "shea butter"
      final insideMatch = RegExp(r'\(([^)]+)\)').firstMatch(key);
      if (insideMatch != null) {
        final inside = insideMatch.group(1)?.trim() ?? '';
        if (inside.isNotEmpty) {
          final match = _primaryIndex[inside] ?? _aliasIndex[inside];
          if (match != null) return match;
        }
      }
    }

    // 4. Marketing or certified organic prefixes (e.g. "Organic Jojoba Oil", "Pure Squalane")
    const marketingPrefixes = [
      'organic ',
      'certified organic ',
      'pure ',
      '100% pure ',
      '100% plant-derived ',
      'plant-derived ',
      'cold-pressed ',
      'unrefined ',
      'virgin ',
      'wildcrafted ',
    ];
    for (final prefix in marketingPrefixes) {
      if (key.startsWith(prefix)) {
        final stripped = key.substring(prefix.length).trim();
        if (stripped.isNotEmpty) {
          final match = _primaryIndex[stripped] ?? _aliasIndex[stripped];
          if (match != null) return match;
        }
      }
    }

    return null;
  }

  /// Async lookup — initializes database on first call (if loader is configured).
  @override
  Future<IngredientItem?> lookup(String name) async {
    await ensureLoaded();
    return lookupSync(name);
  }

  @override
  List<IngredientItem> getAllIngredients() {
    return _primaryIndex.values.toList();
  }

  /// Returns the number of primary ingredient entries loaded.
  int get primaryCount => _primaryIndex.length;

  /// Returns the number of alias mappings loaded.
  int get aliasCount => _aliasIndex.length;

  /// Returns whether the asset database has been successfully loaded.
  bool get isLoaded => _isLoaded;
}
