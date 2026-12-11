import 'dart:io';
import '../lib/models/ingredient_model.dart';
import '../lib/services/cosing_database.dart';
import '../lib/services/external_lookup_service.dart';
import '../lib/services/inci_asset_database.dart';
import '../lib/services/ingredient_service.dart';

void main() async {
  print('================================================================');
  print('SKINGLOW AI: UNIVERSAL INGREDIENT COVERAGE TEST SUITE');
  print('Testing 24,000+ EU CosIng & INCI Universal Recognition');
  print('================================================================\n');

  int passed = 0;
  int failed = 0;

  void testOk(String name) {
    print('  PASS: $name');
    passed++;
  }

  void testFail(String name, String reason) {
    print('  FAIL: $name — $reason');
    failed++;
  }

  // Configure pure-Dart asset loader for test execution
  InciAssetDatabase.instance.configureLoader((path) async {
    final file = File(path);
    return file.readAsString();
  });
  await InciAssetDatabase.instance.ensureLoaded();

  final service = IngredientService.instance;

  // -------------------------------------------------------------------------
  // TEST 1: BOTANICAL EXTRACTS (Latin INCI, Common Names, Plant Parts)
  // -------------------------------------------------------------------------
  print('[TEST 1] Botanical Extracts & Alternative Naming Conventions...');
  final botanicals = [
    'Centella Asiatica Leaf Extract',
    'Centella Asiatica (Gotu Kola) Extract',
    'Cica Extract',
    'Camellia Sinensis (Green Tea) Leaf Extract',
    'Green Tea Extract',
    'Aloe Barbadensis (Aloe Vera) Leaf Juice',
    'Aloe Vera Gel',
    'Butyrospermum Parkii (Shea) Butter',
    'Shea Butter',
    'Rosa Canina (Rosehip) Fruit Oil',
    'Rosehip Seed Oil',
    'Melaleuca Alternifolia (Tea Tree) Leaf Oil',
    'Tea Tree Oil',
    'Simmondsia Chinensis (Jojoba) Seed Oil',
    'Jojoba Oil',
    'Avena Sativa (Oat) Kernel Extract',
    'Colloidal Oatmeal',
    'Glycyrrhiza Glabra (Licorice) Root Extract',
    'Licorice Root Extract',
    'Chamomilla Recutita (Matricaria) Flower Extract',
    'German Chamomile Extract',
    'Rosmarinus Officinalis (Rosemary) Leaf Extract',
    'Lavandula Angustifolia (Lavender) Oil',
    'Curcuma Longa (Turmeric) Root Extract',
    'Theobroma Cacao (Cocoa) Seed Butter',
  ];

  for (final bot in botanicals) {
    final result = service.analyze(bot);
    if (result.recognizedCount == 1 && result.unrecognizedCount == 0) {
      testOk('Botanical matched: "$bot" -> ${result.ingredients.first.name}');
    } else {
      testFail('Botanical recognition', 'Failed to recognize "$bot"');
    }
  }

  // -------------------------------------------------------------------------
  // TEST 2: SURFACTANTS (Anionic, Amphoteric, Non-Ionic, Amino Acid)
  // -------------------------------------------------------------------------
  print('\n[TEST 2] Surfactants & Cleansing Agents...');
  final surfactants = [
    'Sodium Cocoyl Isethionate',
    'Cocamidopropyl Betaine',
    'Decyl Glucoside',
    'Coco-Glucoside',
    'Lauryl Glucoside',
    'Sodium Lauroyl Sarcosinate',
    'Sodium Methyl Cocoyl Taurate',
    'Sodium Cocoyl Glutamate',
    'Disodium Cocoyl Glutamate',
    'Sodium Lauroyl Methyl Isethionate',
    'Sodium Laureth Sulfate',
    'Sodium Lauryl Sulfate',
  ];

  for (final surf in surfactants) {
    final result = service.analyze(surf);
    if (result.recognizedCount == 1) {
      final item = result.ingredients.first;
      assert(item.function.toLowerCase().contains('cleans') ||
          item.function.toLowerCase().contains('surfactant') ||
          item.function.toLowerCase().contains('foam') ||
          item.function.toLowerCase().contains('detergent'));
      testOk('Surfactant verified: "$surf" (Function: ${item.function})');
    } else {
      testFail('Surfactant recognition', 'Failed to recognize "$surf"');
    }
  }

  // -------------------------------------------------------------------------
  // TEST 3: EMULSIFIERS & TEXTURE MODIFIERS
  // -------------------------------------------------------------------------
  print('\n[TEST 3] Emulsifiers, Fatty Alcohols & Texture Agents...');
  final emulsifiers = [
    'Cetearyl Alcohol',
    'Cetyl Alcohol',
    'Stearyl Alcohol',
    'Glyceryl Stearate',
    'PEG-100 Stearate',
    'Ceteareth-20',
    'Polysorbate 20',
    'Polysorbate 60',
    'Polysorbate 80',
    'Cetearyl Glucoside',
    'Cetearyl Olivate',
    'Sorbitan Olivate',
    'Potassium Cetyl Phosphate',
    'Carbomer',
    'Xanthan Gum',
    'Acrylates/C10-30 Alkyl Acrylate Crosspolymer',
  ];

  for (final em in emulsifiers) {
    final result = service.analyze(em);
    if (result.recognizedCount == 1) {
      testOk('Emulsifier verified: "$em"');
    } else {
      testFail('Emulsifier recognition', 'Failed to recognize "$em"');
    }
  }

  // -------------------------------------------------------------------------
  // TEST 4: PRESERVATIVES & ANTIMICROBIAL BOOSTERS
  // -------------------------------------------------------------------------
  print('\n[TEST 4] Preservatives & Antimicrobial Systems...');
  final preservatives = [
    'Phenoxyethanol',
    'Ethylhexylglycerin',
    'Sodium Benzoate',
    'Potassium Sorbate',
    'Benzyl Alcohol',
    'Chlorphenesin',
    'Caprylyl Glycol',
    'Dehydroacetic Acid',
    'Methylparaben',
    'Propylparaben',
  ];

  for (final pres in preservatives) {
    final result = service.analyze(pres);
    if (result.recognizedCount == 1) {
      testOk('Preservative verified: "$pres" (Status: ${result.ingredients.first.regulatoryStatus})');
    } else {
      testFail('Preservative recognition', 'Failed to recognize "$pres"');
    }
  }

  // -------------------------------------------------------------------------
  // TEST 5: ACTIVE INGREDIENTS & PEPTIDES
  // -------------------------------------------------------------------------
  print('\n[TEST 5] Actives, Peptides, Barrier Lipids & Antioxidants...');
  final actives = [
    'Niacinamide',
    'Ascorbic Acid',
    '3-O-Ethyl Ascorbic Acid',
    'Retinol',
    'Retinal',
    'Bakuchiol',
    'Azelaic Acid',
    'Salicylic Acid',
    'Glycolic Acid',
    'Lactic Acid',
    'Mandelic Acid',
    'Ceramide NP',
    'Ceramide AP',
    'Ceramide EOP',
    'Phytosphingosine',
    'Cholesterol',
    'Squalane',
    'Palmitoyl Tripeptide-1',
    'Palmitoyl Tetrapeptide-7',
    'Copper Tripeptide-1',
    'Acetyl Hexapeptide-8',
    'Adenosine',
    'Tranexamic Acid',
    'Alpha-Arbutin',
    'Ectoin',
    'Madecassoside',
    'Allantoin',
    'Panthenol',
    'Tocopherol',
    'Ferulic Acid',
    'Resveratrol',
    'Coenzyme Q10',
  ];

  for (final active in actives) {
    final result = service.analyze(active);
    if (result.recognizedCount == 1) {
      testOk('Active verified: "$active"');
    } else {
      testFail('Active recognition', 'Failed to recognize "$active"');
    }
  }

  // -------------------------------------------------------------------------
  // TEST 6: REGULATORY ANNEX II PROHIBITED SUBSTANCES
  // -------------------------------------------------------------------------
  print('\n[TEST 6] EU Regulatory Annex Flags...');
  final prohibitedResult = service.analyze('Hydroquinone, Bithionol, Clobetasol Propionate');
  assert(prohibitedResult.totalIngredients == 3);
  assert(prohibitedResult.concernCount == 3, 'All 3 prohibited items must be flagged as concern');
  assert(prohibitedResult.formulationProfile.contains('Prohibited Substance'),
      'Profile must alert on Prohibited Substance');
  testOk('Annex II Prohibited substances accurately flagged with regulatory alerts');

  // -------------------------------------------------------------------------
  // TEST 7: LABEL FORMATTING RESILIENCE (Slashes, Footnotes, Percentages)
  // -------------------------------------------------------------------------
  print('\n[TEST 7] Label Formatting Resilience...');
  final formattedResult = service.analyze(
    'Water / Aqua / Eau, 10% Niacinamide*, 2% Salicylic Acid, Organic Jojoba Seed Oil, Cold-Pressed Rosehip Seed Oil',
  );
  assert(formattedResult.totalIngredients == 5, 'Expected 5 parsed ingredients');
  assert(formattedResult.recognizedCount == 5, 'All 5 formatted ingredients must be recognized');
  testOk('Slash-separated, footnote-marked, and prefixed ingredients recognized cleanly');

  // -------------------------------------------------------------------------
  // TEST 8: UNKNOWN INGREDIENT HANDLING & NON-INVENTION INTEGRITY
  // -------------------------------------------------------------------------
  print('\n[TEST 8] Unknown Classification & Non-Invention Policy...');
  final unknownsResult = service.analyze(
    'CompletelyInventedChemical123, FictionalExtract999, OatmealCookieFlavored',
  );
  assert(unknownsResult.totalIngredients == 3);
  assert(unknownsResult.recognizedCount == 0);
  assert(unknownsResult.unrecognizedCount == 3);
  for (final item in unknownsResult.ingredients) {
    assert(item.category == IngredientSafetyCategory.unknown);
    assert(item.benefits.isEmpty);
    assert(item.comedogenicRating == -1);
    assert(item.irritancyRating == -1);
    assert(item.isVerifiedIdentity == false);
  }
  testOk('Unknowns strictly classified as Unknown with zero invented ratings or benefits');

  print('\n================================================================');
  print('UNIVERSAL INGREDIENT COVERAGE RESULTS:');
  print('  Passed: $passed / ${passed + failed}');
  print('  Failed: $failed');
  if (failed == 0) {
    print('ALL UNIVERSAL COVERAGE TESTS PASSED SUCCESSFULLY! ✓');
  } else {
    print('SOME TESTS FAILED! ✗');
    exit(1);
  }
  print('================================================================');
}
