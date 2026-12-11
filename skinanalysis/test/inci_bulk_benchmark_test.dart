import 'dart:convert';
import 'dart:io';
import '../lib/models/ingredient_model.dart';
import '../lib/services/inci_asset_database.dart';

void main() async {
  print('================================================================');
  print('SKINGLOW AI: BULK INCI ASSET DATABASE BENCHMARK & AUDIT TEST');
  print('================================================================\n');

  final sw = Stopwatch()..start();
  final db = InciAssetDatabase.instance;

  // Configure loader using dart:io File for test runner
  db.configureLoader((path) async {
    final file = File(path);
    return file.readAsString();
  });

  print('[1] Loading and indexing 24,000+ INCI ingredients from JSON...');
  await db.ensureLoaded();
  sw.stop();
  print('  -> Indexed in ${sw.elapsedMilliseconds} ms.');
  print('  -> Primary index count: ${db.primaryCount}');
  print('  -> Alias index count: ${db.aliasCount}');

  assert(db.primaryCount >= 24000, 'Expected at least 24,000 primary ingredients, got ${db.primaryCount}');
  assert(db.aliasCount >= 10000, 'Expected substantial alias mappings, got ${db.aliasCount}');

  // [2] Lookup speed benchmark
  print('\n[2] Benchmarking O(1) lookup speed...');
  final testQueries = [
    'Water',
    'Aqua',
    'Glycerin',
    'Niacinamide',
    'Sodium Hyaluronate',
    'Centella Asiatica Leaf Extract',
    'Cica Extract',
    'Butyrospermum Parkii Butter',
    'Shea Butter',
    'Camellia Sinensis Leaf Extract',
    'Green Tea Extract',
    'Melaleuca Alternifolia Leaf Oil',
    'Tea Tree Oil',
    'Simmondsia Chinensis Seed Oil',
    'Jojoba Oil',
    'Ceramide NP',
    'Squalane',
    'Bakuchiol',
    'Phenoxyethanol',
    'Tocopherol',
    'Salicylic Acid',
    'Glycolic Acid',
    'Sodium Cocoyl Isethionate',
    'Decyl Glucoside',
    'Hydroquinone',
  ];

  final lookupSw = Stopwatch()..start();
  int foundCount = 0;
  for (final q in testQueries) {
    final item = db.lookupSync(q);
    if (item != null) {
      foundCount++;
      // Verify fields
      assert(item.name.isNotEmpty);
      assert(item.function.isNotEmpty);
      assert(item.isVerifiedIdentity == true);
    } else {
      print('  MISSING: $q');
    }
  }
  lookupSw.stop();

  print('  -> Found $foundCount / ${testQueries.length} test ingredients');
  print('  -> Average lookup time: ${(lookupSw.elapsedMicroseconds / testQueries.length).toStringAsFixed(2)} µs per ingredient');
  assert(foundCount == testQueries.length, 'All $foundCount / ${testQueries.length} test queries must be found');

  // [3] Check Annex distinctions
  print('\n[3] Testing EU Annex regulatory classifications...');
  final hq = db.lookupSync('Hydroquinone');
  assert(hq != null, 'Hydroquinone should be found');
  print('  -> Hydroquinone category: ${hq!.category.name}, regulatoryStatus: ${hq.regulatoryStatus}');
  assert(hq.category == IngredientSafetyCategory.concern, 'Hydroquinone must be category concern');
  assert(hq.regulatoryStatus.contains('Annex II') || hq.regulatoryStatus.contains('Prohibited'),
      'Hydroquinone must be flagged as Annex II Prohibited');

  // [4] Check unknown detection
  print('\n[4] Testing Unknown Ingredient handling...');
  final fake1 = db.lookupSync('CompletelyMadeUpChemicalXYZ999');
  assert(fake1 == null, 'Fake chemical must return null');
  print('  -> CompletelyMadeUpChemicalXYZ999 correctly returned null (Unknown)');

  print('\n================================================================');
  print('ALL BENCHMARKS AND INTEGRITY CHECKS PASSED SUCCESSFULLY!');
  print('================================================================');
}
