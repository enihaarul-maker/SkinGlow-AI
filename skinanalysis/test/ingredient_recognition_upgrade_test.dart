import '../lib/models/ingredient_model.dart';
import '../lib/services/cosing_database.dart';
import '../lib/services/external_lookup_service.dart';
import '../lib/services/ingredient_service.dart';

void main() async {
  print('===============================================================');
  print('TEST SUITE: INGREDIENT RECOGNITION UPGRADE & UI ADJUSTMENT');
  print('===============================================================\n');

  final service = IngredientService.instance;
  int testsPassed = 0;

  // -------------------------------------------------------------------------
  // TEST 1: Saccharide Isomerate and verified variations
  // -------------------------------------------------------------------------
  {
    print('[TEST 1] Testing Saccharide Isomerate and variations...');
    final variations = [
      'Saccharide Isomerate',
      'saccharide isomerate',
      'pentavitin',
      'Saccharide Isomerate (Pentavitin)',
      'Plant Carbohydrate Complex',
    ];

    for (final variant in variations) {
      final result = service.analyze(variant);
      assert(result.totalIngredients == 1, 'Expected 1 ingredient for "$variant"');
      assert(result.recognizedCount == 1, 'Expected recognized for "$variant"');
      assert(result.unrecognizedCount == 0, 'Should not be unknown: "$variant"');

      final item = result.ingredients.first;
      assert(item.category == IngredientSafetyCategory.beneficial, 'Must be beneficial');
      assert(item.function.toLowerCase().contains('moisture') || item.function.toLowerCase().contains('humectant'), 'Function should indicate moisture/humectant');
      assert(item.benefits.isNotEmpty, 'Must have evidence-based benefits');
      assert(item.casNumber == '100843-66-1', 'CAS should be 100843-66-1');
    }

    print('  -> PASSED: All 5 Saccharide Isomerate variations recognized.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 2: Avena Sativa (Oat) Extract and Oatmeal Extract variations
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 2] Testing Avena Sativa (Oat) Extract & Oatmeal Extract variations...');
    final variations = [
      'Oatmeal Extract',
      'oatmeal extract',
      'Oat Extract',
      'Avena Sativa (Oat) Extract',
      'Avena Sativa Extract',
      'Avena Sativa (Oat) Kernel Extract',
      'Colloidal Oat Extract',
    ];

    for (final variant in variations) {
      final result = service.analyze(variant);
      assert(result.totalIngredients == 1, 'Expected 1 ingredient for "$variant"');
      assert(result.recognizedCount == 1, 'Expected recognized for "$variant"');
      assert(result.unrecognizedCount == 0, 'Should not be unknown: "$variant"');

      final item = result.ingredients.first;
      assert(item.category == IngredientSafetyCategory.beneficial, 'Must be beneficial');
      assert(item.function.toLowerCase().contains('sooth') || item.function.toLowerCase().contains('anti-irritant'), 'Function should indicate soothing');
      assert(item.benefits.isNotEmpty, 'Must have evidence-based benefits');
      assert(item.casNumber == '84012-26-0', 'CAS should be 84012-26-0');
    }

    print('  -> PASSED: All 7 Oat and Oatmeal Extract variations recognized.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 3: Ceramide Complex generic blend recognition
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 3] Testing Ceramide Complex as a generic multi-ingredient blend...');
    final variations = [
      'Ceramide Complex',
      'ceramide complex',
      'Ceramide Blend',
      'Skin Lipid Complex',
    ];

    for (final variant in variations) {
      final result = service.analyze(variant);
      assert(result.totalIngredients == 1, 'Expected 1 ingredient for "$variant"');
      assert(result.recognizedCount == 1, 'Expected recognized for "$variant"');
      assert(result.unrecognizedCount == 0, 'Should not be unknown: "$variant"');

      final item = result.ingredients.first;
      assert(item.category == IngredientSafetyCategory.beneficial, 'Must be beneficial');
      assert(item.function.toLowerCase().contains('barrier'), 'Function should indicate barrier restoration');
      assert(item.cautions.any((c) => c.toLowerCase().contains('generic') || c.toLowerCase().contains('blend')),
          'Must clarify that exact ratios depend on manufacturer formulation');
    }

    print('  -> PASSED: Ceramide Complex recognized without unsupported composition claims.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 4: Preservation of Unknown Classification & False-Positive Prevention
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 4] Testing Unknown Classification & False-Positive Prevention...');
    // Genuinely unrecognised ingredients
    final result = service.analyze('MadeUpIngredient999, FakeBotanicalExtract123');
    assert(result.totalIngredients == 2);
    assert(result.recognizedCount == 0);
    assert(result.unrecognizedCount == 2);

    for (final item in result.ingredients) {
      assert(item.category == IngredientSafetyCategory.unknown);
      assert(item.benefits.isEmpty);
      assert(item.comedogenicRating == -1);
      assert(item.irritancyRating == -1);
    }

    // Near-matches that must NOT falsely match
    final falsePositives = service.analyze('OatmealCookieFlavored, ComplexVitamins123');
    assert(falsePositives.unrecognizedCount == 2, 'Near-matches must not trigger false positive matching');

    print('  -> PASSED: Unknowns correctly classified and false positives prevented.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 5: Real Multi-Active Formulation Test (Derma Co representative test)
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 5] Real Multi-Active Formulation Test...');
    const formulation =
        'Water, Glycerin, Saccharide Isomerate, Ceramide Complex, Oatmeal Extract, Niacinamide, Hyaluronic Acid, Phenoxyethanol';
    final result = service.analyze(formulation);

    assert(result.totalIngredients == 8, 'Expected 8 ingredients');
    assert(result.recognizedCount == 8, 'All 8 ingredients must be recognized');
    assert(result.unrecognizedCount == 0, '0 ingredients should be unknown');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');
    assert(result.beneficialCount >= 5, 'Should have at least 5 beneficial ingredients');

    print('  -> PASSED: 8/8 recognized (100% coverage) including Saccharide Isomerate, Ceramide Complex, and Oatmeal Extract.');
    testsPassed++;
  }

  print('\n===============================================================');
  print('ALL $testsPassed VERIFICATION TESTS PASSED SUCCESSFULLY!');
  print('===============================================================');
}
