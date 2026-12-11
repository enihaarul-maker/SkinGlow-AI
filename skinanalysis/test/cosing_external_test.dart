import '../lib/models/ingredient_model.dart';
import '../lib/services/cosing_database.dart';
import '../lib/services/external_lookup_service.dart';
import '../lib/services/ingredient_service.dart';

void main() async {
  print('===============================================================');
  print('SKINGLOW AI: EU COSING & EXTERNAL DATA SOURCE TEST SUITE');
  print('===============================================================\n');

  final service = IngredientService.instance;
  int testsPassed = 0;

  // -------------------------------------------------------------------------
  // TEST 1: Preserving local curated database ingredients
  // -------------------------------------------------------------------------
  {
    print('[TEST 1] Preserving Local Curated Skincare Database...');
    final result = service.analyze('Water, Niacinamide, Glycerin, Ceramide NP');

    assert(result.totalIngredients == 4, 'Expected 4 ingredients');
    assert(result.recognizedCount == 4, 'Expected all 4 recognized');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');
    assert(result.localVerifiedCount >= 3, 'Expected local verified count to be high');

    final ceramide = result.ingredients.firstWhere((i) => i.name == 'Ceramide NP');
    assert(ceramide.category == IngredientSafetyCategory.beneficial);
    assert(ceramide.dataSource == 'SkinGlow Curated Base');

    print('  -> PASSED: Local curated database intact (Ceramide NP, Niacinamide verified).');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 2: European Commission CosIng database resolution
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 2] European Commission CosIng Database Integration...');
    // Testing CosIng cataloged ingredients with INCI, CAS, and functions
    final result = service.analyze(
      'Bakuchiol, Caffeine, Bis-Ethylhexyloxyphenol Methoxyphenyl Triazine, Sodium Benzoate',
    );

    assert(result.totalIngredients == 4, 'Expected 4 ingredients');
    assert(result.recognizedCount == 4, 'Expected 4 recognized');
    assert(result.cosingVerifiedCount >= 3, 'Expected CosIng verified count');

    // Check Bakuchiol
    final bakuchiol = result.ingredients.firstWhere((i) => i.name == 'Bakuchiol');
    assert(bakuchiol.casNumber == '10309-37-2', 'Expected CAS 10309-37-2, got ${bakuchiol.casNumber}');
    assert(bakuchiol.dataSource == 'EU CosIng Database', 'Expected source EU CosIng Database');
    assert(bakuchiol.function.contains('ANTIOXIDANT'), 'Expected antioxidant function');
    assert(bakuchiol.isVerifiedIdentity == true, 'Identity must be verified');

    // Check Caffeine
    final caffeine = result.ingredients.firstWhere((i) => i.name == 'Caffeine');
    assert(caffeine.casNumber == '58-08-2', 'Expected CAS 58-08-2, got ${caffeine.casNumber}');
    assert(caffeine.function.contains('SKIN CONDITIONING'));

    // Check UV Filter (EU Annex VI)
    final tinosorb = result.ingredients.firstWhere(
      (i) => i.name == 'Bis-Ethylhexyloxyphenol Methoxyphenyl Triazine',
    );
    assert(tinosorb.regulatoryStatus.contains('Annex VI'), 'Expected Annex VI regulatory status');

    // Check Preservative (EU Annex V)
    final benzoate = result.ingredients.firstWhere((i) => i.name == 'Sodium Benzoate');
    assert(benzoate.regulatoryStatus.contains('Annex V'), 'Expected Annex V regulatory status');

    print('  -> PASSED: CosIng items resolved with official CAS numbers, functions, and Annex statuses.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 3: Regulatory Annex Distinctions (Prohibited vs Restricted)
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 3] Regulatory Distinctions (EU Annex II Prohibited vs Annex III Restricted)...');
    final result = service.analyze('Water, Hydroquinone, Kojic Acid, Glycerin');

    assert(result.totalIngredients == 4, 'Expected 4 ingredients');
    assert(result.formulationProfile.contains('Prohibited'), 'Profile must flag prohibited substance');

    final hydroquinone = result.ingredients.firstWhere((i) => i.name == 'Hydroquinone');
    assert(hydroquinone.regulatoryStatus.contains('Annex II (Prohibited)'));
    assert(hydroquinone.category == IngredientSafetyCategory.concern);

    final kojic = result.ingredients.firstWhere((i) => i.name == 'Kojic Acid');
    assert(kojic.regulatoryStatus.contains('Annex III'));

    print('  -> PASSED: Annex II prohibited and Annex III restricted substances accurately differentiated.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 4: Unknown Ingredient Handling (Strict Non-Invention)
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 4] Unknown Ingredient Handling & Non-Invention Policy...');
    final result = service.analyze('Water, Glycerin, MadeUpSubstanceXYZ999, Niacinamide');

    assert(result.totalIngredients == 4);
    assert(result.recognizedCount == 3);
    assert(result.unrecognizedCount == 1);
    assert(result.databaseCoveragePercent == 75.0);
    assert(result.uncatalogedIngredients.contains('MadeUpSubstanceXYZ999'));

    final unknown = result.ingredients.firstWhere((i) => i.matchedText == 'MadeUpSubstanceXYZ999');
    assert(unknown.name == 'Unknown – Not in Database');
    assert(unknown.category == IngredientSafetyCategory.unknown);
    assert(unknown.benefits.isEmpty, 'No generic benefits can be invented');
    assert(unknown.comedogenicRating == -1);
    assert(unknown.irritancyRating == -1);
    assert(unknown.isVerifiedIdentity == false);
    assert(unknown.regulatoryStatus == 'Unverified');

    print('  -> PASSED: MadeUpSubstanceXYZ999 strictly classified as Unknown – Not in Database.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 5: Persistent Local Caching & Offline Fallback
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 5] Local Caching & Offline Fallback Verification...');
    final cache = IngredientCacheService.instance;

    const testKey = 'test_novel_peptide';
    const cachedItem = IngredientItem(
      name: 'Novel Oligopeptide-99',
      category: IngredientSafetyCategory.beneficial,
      function: 'SKIN CONDITIONING',
      description: 'Retrieved from verified external registry and cached locally.',
      dataSource: 'NCBI PubChem Registry',
      regulatoryStatus: 'Chemical Registry Listed',
      isVerifiedIdentity: true,
    );

    // Save to cache
    await cache.cacheIngredient(testKey, cachedItem);

    // Test synchronous cached retrieval
    final retrieved = cache.lookupSync(testKey);
    assert(retrieved != null, 'Cached item should be available in memory');
    assert(retrieved!.name == 'Novel Oligopeptide-99');
    assert(retrieved!.dataSource.contains('Cache'));

    // Test composite lookup with cached item
    final composite = CompositeIngredientDataSource(
      localBase: LocalCosmeticDatabase(),
      cosingDb: CosIngDatabase(),
      cacheService: cache,
    );
    final compositeResult = composite.lookupSync(testKey);
    assert(compositeResult != null, 'Composite source must resolve from cache synchronously');

    // Test asynchronous analysis with offline fallback
    final asyncResult = await service.analyzeAsync(
      'Water, Glycerin, test_novel_peptide',
      allowOnline: false, // Simulate offline mode
    );
    assert(asyncResult.recognizedCount == 3, 'All 3 must be recognized offline via cache and local DB');
    assert(asyncResult.unrecognizedCount == 0);

    print('  -> PASSED: Local caching verified and offline fallback resolves seamlessly.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 6: Real Formulation Test (Multi-Brand Sunscreen with EU Modern Filters)
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 6] Real Formulation Test: European Photostable Sunscreen...');
    const spfFormula =
        'Water, Diisopropyl Sebacate, Bis-Ethylhexyloxyphenol Methoxyphenyl Triazine, Ethylhexyl Triazone, Drometrizole Trisiloxane, Glycerin, Tocopherol, Sodium Benzoate';
    final result = service.analyze(spfFormula);

    assert(result.totalIngredients == 8, 'Expected 8 ingredients');
    assert(result.recognizedCount == 8, 'All 8 modern sunscreen ingredients must be recognized');
    assert(result.databaseCoveragePercent == 100.0);
    assert(result.cosingVerifiedCount >= 4, 'Modern UV filters and preservative must be recognized via CosIng');

    print('  -> PASSED: 8/8 recognized (100% coverage across curated base and CosIng UV filters).');
    testsPassed++;
  }

  print('\n===============================================================');
  print('ALL $testsPassed OF 6 VERIFICATION TESTS PASSED SUCCESSFULLY!');
  print('SkinGlow AI Universal Ingredient Checker + EU CosIng verified.');
  print('===============================================================');
}
