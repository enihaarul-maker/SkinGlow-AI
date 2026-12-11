import 'dart:async';
import 'dart:convert';
import '../models/ingredient_model.dart';
import 'cosing_database.dart';
import 'inci_asset_database.dart';
import 'ingredient_data_source.dart';

typedef HttpJsonGet = Future<Map<String, dynamic>?> Function(Uri uri);
typedef StorageReader = Future<String?> Function(String key);
typedef StorageWriter = Future<void> Function(String key, String value);

/// Local persistent caching service for resolved cosmetic and chemical ingredients.
///
/// Pure Dart architecture that works across Flutter Web (Chrome), iOS, Android,
/// and Desktop platforms without relying on platform-specific dart:io.
class IngredientCacheService implements IngredientDataSource {
  static final IngredientCacheService instance = IngredientCacheService._internal();
  IngredientCacheService._internal();

  static const String _prefKey = 'skinglow_cached_ingredients_v1';
  final Map<String, IngredientItem> _inMemoryCache = {};
  StorageReader? _storageReader;
  StorageWriter? _storageWriter;
  bool _isInitialized = false;

  /// Configures persistent backing storage (e.g. SharedPreferences on Web / Native).
  void configureStorage({StorageReader? reader, StorageWriter? writer}) {
    _storageReader = reader;
    _storageWriter = writer;
    _isInitialized = false;
  }

  @override
  String get sourceName => 'Local Cache';

  /// Initializes the in-memory cache from persistent storage.
  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      if (_storageReader != null) {
        final jsonString = await _storageReader!(_prefKey);
        if (jsonString != null && jsonString.isNotEmpty) {
          final Map<String, dynamic> decoded = json.decode(jsonString);
          decoded.forEach((key, val) {
            if (val is Map<String, dynamic>) {
              _inMemoryCache[key.toLowerCase()] = IngredientItem.fromJson(val);
            }
          });
        }
      }
    } catch (_) {
      // In-memory cache continues operating safely if storage read fails
    } finally {
      _isInitialized = true;
    }
  }

  @override
  IngredientItem? lookupSync(String normalizedName) {
    return _inMemoryCache[normalizedName.toLowerCase().trim()];
  }

  @override
  Future<IngredientItem?> lookup(String normalizedName) async {
    if (!_isInitialized) {
      await initialize();
    }
    return lookupSync(normalizedName);
  }

  /// Caches an ingredient item both in memory and persistently in local storage.
  Future<void> cacheIngredient(String normalizedKey, IngredientItem item) async {
    final key = normalizedKey.toLowerCase().trim();
    final cachedItem = item.copyWith(
      dataSource: item.dataSource.contains('Cache') ? item.dataSource : 'Local Cache (${item.dataSource})',
    );
    _inMemoryCache[key] = cachedItem;

    if (_storageWriter != null) {
      try {
        final Map<String, dynamic> serialized = {};
        _inMemoryCache.forEach((k, v) => serialized[k] = v.toJson());
        await _storageWriter!(_prefKey, json.encode(serialized));
      } catch (_) {
        // Memory cache persists even if background storage write fails
      }
    }
  }

  @override
  List<IngredientItem> getAllIngredients() => _inMemoryCache.values.toList();
}

/// Online External Ingredient & Chemical Registry Resolver.
///
/// Uses the National Library of Medicine / NIH PubChem PUG REST API:
/// https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/{name}/property/Title,IUPACName,MolecularFormula/JSON
///
/// Multi-Platform & Web Resilient:
/// - Pure Dart contract; consumes HTTP adapter for 100% Flutter Web and Native compatibility.
/// - Strict 2-second timeout per network call.
/// - Gracefully catches CORS exceptions on Web and network offline errors.
/// - Preserves non-invention policy: presence in chemical registry is clearly noted as non-regulatory.
class ExternalCosmeticRegistry implements IngredientDataSource {
  HttpJsonGet? _httpGet;

  ExternalCosmeticRegistry({HttpJsonGet? httpGet}) : _httpGet = httpGet;

  void configureHttp(HttpJsonGet httpGet) {
    _httpGet = httpGet;
  }

  @override
  String get sourceName => 'NCBI PubChem Registry';

  @override
  IngredientItem? lookupSync(String normalizedName) => null;

  @override
  Future<IngredientItem?> lookup(String normalizedName) async {
    final cleanName = normalizedName.trim();
    if (cleanName.isEmpty) return null;

    final encoded = Uri.encodeComponent(cleanName);
    final url = Uri.parse(
      'https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/$encoded/property/Title,IUPACName,MolecularFormula/JSON',
    );

    try {
      if (_httpGet != null) {
        final data = await _httpGet!(url).timeout(const Duration(seconds: 2));
        if (data != null) {
          final propTable = data['PropertyTable'];
          if (propTable != null && propTable['Properties'] is List && (propTable['Properties'] as List).isNotEmpty) {
            final firstProp = (propTable['Properties'] as List).first as Map<String, dynamic>;
            final title = (firstProp['Title'] as String?) ?? cleanName;
            final iupac = (firstProp['IUPACName'] as String?) ?? '';
            final formula = (firstProp['MolecularFormula'] as String?) ?? '';

            return IngredientItem(
              name: title,
              aliases: [cleanName, if (iupac.isNotEmpty) iupac],
              category: IngredientSafetyCategory.neutral,
              function: 'Identified Chemical Compound',
              comedogenicRating: -1,
              irritancyRating: -1,
              description: 'Identified in the NCBI PubChem public chemical registry. Molecular Formula: ${formula.isNotEmpty ? formula : 'N/A'}. '
                  'Notice: Chemical registry presence verifies compound identity but does not determine EU cosmetic regulatory approval or concentration safety limits.',
              benefits: const [],
              cautions: const [
                'Identified via public chemical registry; cosmetic INCI function and EU Annex limits not specified.',
                'Formulation concentration and individual skin tolerance should be verified.',
              ],
              dataSource: 'NCBI PubChem Registry',
              regulatoryStatus: 'Chemical Registry Listed (Unannexed)',
              isVerifiedIdentity: true,
            );
          }
        }
      }
      return null;
    } catch (_) {
      // Handles TimeoutException, CORS on Web, and offline network failure
      return null;
    }
  }

  @override
  List<IngredientItem> getAllIngredients() => const [];
}

/// Composite Ingredient Data Provider.
///
/// Hierarchical resolution pipeline:
/// 1. Local Cache (instant memory & disk cache)
/// 2. Primary Curated Skincare Base (evidence-backed cosmetic benefits & ratings)
/// 3. INCI Asset Database (500+ common cosmetic INCI ingredients, bundled as JSON asset)
/// 4. European Commission CosIng Database (official EU INCI, Annexes II/III/V/VI curated subset)
/// 5. Online Public Chemical Registry (PubChem PUG REST API fallback)
class CompositeIngredientDataSource implements IngredientDataSource {
  final IngredientDataSource _localBase;
  final InciAssetDatabase _inciAssetDb;
  final CosIngDatabase _cosingDb;
  final IngredientCacheService _cacheService;
  final ExternalCosmeticRegistry _externalRegistry;

  CompositeIngredientDataSource({
    required IngredientDataSource localBase,
    InciAssetDatabase? inciAssetDb,
    CosIngDatabase? cosingDb,
    IngredientCacheService? cacheService,
    ExternalCosmeticRegistry? externalRegistry,
  })  : _localBase = localBase,
        _inciAssetDb = inciAssetDb ?? InciAssetDatabase.instance,
        _cosingDb = cosingDb ?? CosIngDatabase(),
        _cacheService = cacheService ?? IngredientCacheService.instance,
        _externalRegistry = externalRegistry ?? ExternalCosmeticRegistry();

  @override
  String get sourceName => 'SkinGlow Multi-Source Registry';

  void configureExternalHttp(HttpJsonGet httpGet) {
    _externalRegistry.configureHttp(httpGet);
  }

  /// Pre-warms the INCI asset database so the first lookup is fast.
  /// Call this during app initialization (e.g., in main() or initState).
  Future<void> preloadAssetDatabase() => _inciAssetDb.ensureLoaded();

  @override
  IngredientItem? lookupSync(String normalizedName) {
    // 1. Check local cache
    final cached = _cacheService.lookupSync(normalizedName);
    if (cached != null) return cached;

    // 2. Check primary curated local database (~110 entries)
    final local = _localBase.lookupSync(normalizedName);
    if (local != null) return local;

    // 3. Check official European Commission CosIng curated subset (~50 entries)
    final cosing = _cosingDb.lookupSync(normalizedName);
    if (cosing != null) return cosing;

    // 4. Check bundled bulk INCI / CosIng asset database (24,000+ verified ingredients)
    final asset = _inciAssetDb.lookupSync(normalizedName);
    if (asset != null) return asset;

    return null;
  }

  @override
  Future<IngredientItem?> lookup(String normalizedName) async {
    // 1. Ensure asset DB is loaded (no-op if already loaded)
    await _inciAssetDb.ensureLoaded();

    // 2. Check all synchronous local sources
    final immediate = lookupSync(normalizedName);
    if (immediate != null) return immediate;

    // 3. Attempt online external registry lookup with strict timeout
    try {
      final online = await _externalRegistry.lookup(normalizedName).timeout(
        const Duration(seconds: 2),
        onTimeout: () => null,
      );
      if (online != null) {
        await _cacheService.cacheIngredient(normalizedName, online);
        return online;
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  @override
  List<IngredientItem> getAllIngredients() {
    final list = <IngredientItem>[];
    list.addAll(_localBase.getAllIngredients());
    list.addAll(_inciAssetDb.getAllIngredients());
    list.addAll(_cosingDb.getAllIngredients());
    list.addAll(_cacheService.getAllIngredients());
    return list;
  }
}
