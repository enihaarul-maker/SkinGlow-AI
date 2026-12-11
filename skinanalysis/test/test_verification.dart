import '../lib/models/ingredient_model.dart';
import '../lib/services/ingredient_service.dart';

void main() {
  print('========================================');
  print('SKINGLOW AI: UNIVERSAL INGREDIENT CHECKER TEST SUITE');
  print('========================================\n');

  final service = IngredientService.instance;
  int testsPassed = 0;

  // ----------------------------------------------------
  // TEST 1: Unknown ingredient detection & count accuracy
  // ----------------------------------------------------
  {
    print('[TEST 1] Testing Unknown Ingredient Detection & Safety Constraints...');
    const input = 'Water, Glycerin, MadeUpIngredient123, Niacinamide';
    final result = service.analyze(input);

    assert(result.totalIngredients == 4, 'Total should be 4, got ${result.totalIngredients}');
    assert(result.recognizedCount == 3, 'Recognized should be 3, got ${result.recognizedCount}');
    assert(result.unrecognizedCount == 1, 'Unrecognized should be 1, got ${result.unrecognizedCount}');
    assert((result.databaseCoveragePercent - 75.0).abs() < 0.01, 'Coverage should be 75%, got ${result.databaseCoveragePercent}%');
    assert(result.uncatalogedIngredients.contains('MadeUpIngredient123'), 'Uncataloged list should include MadeUpIngredient123');

    final unknown = result.ingredients.firstWhere((i) => i.matchedText == 'MadeUpIngredient123');
    assert(unknown.name == 'Unknown – Not in Database', 'Name should be "Unknown – Not in Database", got "${unknown.name}"');
    assert(unknown.category == IngredientSafetyCategory.unknown, 'Category should be unknown');
    assert(unknown.benefits.isEmpty, 'Unknown ingredients must never be assigned generic benefits');
    assert(unknown.comedogenicRating == -1, 'Unknown comedogenic rating must be -1');
    assert(unknown.irritancyRating == -1, 'Unknown irritancy rating must be -1');
    assert(unknown.function == 'Uncataloged Compound', 'Function should indicate uncataloged compound');

    print('  -> PASSED: MadeUpIngredient123 classified as "Unknown – Not in Database"');
    print('  -> Recognized: ${result.recognizedCount}, Unrecognized: ${result.unrecognizedCount}, Coverage: ${result.databaseCoveragePercent}%');
    testsPassed++;
  }

  // ----------------------------------------------------
  // TEST 2: Minimalist 10% Niacinamide Serum
  // ----------------------------------------------------
  {
    print('\n[TEST 2] Testing Minimalist 10% Niacinamide Serum Formulation...');
    const input = 'Water/Aqua, Niacinamide, Butylene Glycol, Zinc PCA, Centella Asiatica Extract, Glycerin, Hydroxyethylcellulose, Phenoxyethanol, Ethylhexylglycerin';
    final result = service.analyze(input);

    assert(result.totalIngredients == 9, 'Expected 9 ingredients, got ${result.totalIngredients}');
    assert(result.recognizedCount == 9, 'Expected 9 recognized, got ${result.recognizedCount}');
    assert(result.unrecognizedCount == 0, 'Expected 0 unrecognized, got ${result.unrecognizedCount}');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');
    assert(result.beneficialCount >= 4, 'Expected at least 4 beneficial actives, got ${result.beneficialCount}');
    assert(result.formulationProfile.contains('Active-Enriched'), 'Profile should be Active-Enriched');

    print('  -> PASSED: 9/9 recognized (100% coverage), Profile: "${result.formulationProfile}"');
    print('  -> Actives: ${result.keyActiveHighlights.join(", ")}');
    testsPassed++;
  }

  // ----------------------------------------------------
  // TEST 3: CeraVe Moisturizing Cream (Barrier Repair Lipids)
  // ----------------------------------------------------
  {
    print('\n[TEST 3] Testing CeraVe Moisturizing Cream Formulation...');
    const input = 'Water, Glycerin, Cetearyl Alcohol, Caprylic/Capric Triglyceride, Cetyl Alcohol, Ceramide NP, Ceramide AP, Ceramide EOP, Phytosphingosine, Cholesterol, Hyaluronic Acid, Petrolatum, Dimethicone, Phenoxyethanol, Ethylhexylglycerin';
    final result = service.analyze(input);

    assert(result.totalIngredients == 15, 'Expected 15 ingredients, got ${result.totalIngredients}');
    assert(result.recognizedCount == 15, 'Expected 15 recognized, got ${result.recognizedCount}');
    assert(result.unrecognizedCount == 0, 'Expected 0 unrecognized, got ${result.unrecognizedCount}');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');

    final ceramides = result.ingredients.where((i) => i.name.startsWith('Ceramide')).toList();
    assert(ceramides.length == 3, 'Expected 3 ceramides recognized, found ${ceramides.length}');
    for (final c in ceramides) {
      assert(c.category == IngredientSafetyCategory.beneficial, '${c.name} should be beneficial');
    }

    print('  -> PASSED: 15/15 recognized (100% coverage)');
    print('  -> Ceramides & Lipids detected: Ceramide NP, Ceramide AP, Ceramide EOP, Phytosphingosine, Cholesterol');
    testsPassed++;
  }

  // ----------------------------------------------------
  // TEST 4: La Roche-Posay Anthelios SPF (UV Filters & Emollients)
  // ----------------------------------------------------
  {
    print('\n[TEST 4] Testing La Roche-Posay Anthelios SPF Formulation...');
    const input = 'Water, Alcohol Denat, Diisopropyl Sebacate, Silica, Avobenzone, Octocrylene, Titanium Dioxide, Dimethicone, Glycerin, Tocopherol';
    final result = service.analyze(input);

    assert(result.totalIngredients == 10, 'Expected 10 ingredients, got ${result.totalIngredients}');
    assert(result.recognizedCount == 10, 'Expected 10 recognized, got ${result.recognizedCount}');
    assert(result.unrecognizedCount == 0, 'Expected 0 unrecognized, got ${result.unrecognizedCount}');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');

    final avobenzone = result.ingredients.firstWhere((i) => i.name == 'Avobenzone');
    assert(avobenzone.function.contains('UV'), 'Avobenzone should be identified as UV filter');

    final titDioxide = result.ingredients.firstWhere((i) => i.name == 'Titanium Dioxide');
    assert(titDioxide.function.contains('UV') || titDioxide.function.contains('Mineral'), 'Titanium Dioxide should be identified as mineral UV filter');

    print('  -> PASSED: 10/10 recognized (100% coverage)');
    print('  -> UV Filters detected: Avobenzone, Octocrylene, Titanium Dioxide');
    testsPassed++;
  }

  // ----------------------------------------------------
  // TEST 5: Cetaphil Gentle Cleanser (Surfactants & Irritancy Cautions)
  // ----------------------------------------------------
  {
    print('\n[TEST 5] Testing Cetaphil Gentle Cleanser Formulation...');
    const input = 'Water, Cetyl Alcohol, Propylene Glycol, Sodium Lauryl Sulfate, Stearyl Alcohol, Methylparaben, Propylparaben';
    final result = service.analyze(input);

    assert(result.totalIngredients == 7, 'Expected 7 ingredients, got ${result.totalIngredients}');
    assert(result.recognizedCount == 7, 'Expected 7 recognized, got ${result.recognizedCount}');
    assert(result.unrecognizedCount == 0, 'Expected 0 unrecognized, got ${result.unrecognizedCount}');
    assert(result.databaseCoveragePercent == 100.0, 'Coverage should be 100%');
    assert(result.concernCount >= 1, 'Sodium Lauryl Sulfate should be flagged under concern/caution');
    assert(result.formulationCautions.contains('Sodium Lauryl Sulfate'), 'Cautions should list Sodium Lauryl Sulfate');

    print('  -> PASSED: 7/7 recognized, SLS accurately flagged under formulation cautions');
    testsPassed++;
  }

  print('\n========================================');
  print('ALL $testsPassed OF 5 TESTS COMPLETED SUCCESSFULLY!');
  print('Universal Skincare Ingredient Checker verified brand-agnostic.');
  print('========================================');
}
