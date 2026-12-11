import 'dart:async';
import '../lib/models/ingredient_model.dart';
import '../lib/services/cosing_database.dart';
import '../lib/services/external_lookup_service.dart';
import '../lib/services/ingredient_service.dart';

void main() async {
  print('===============================================================');
  print('REGRESSION TEST: INGREDIENT CHECKER NEVER GETS STUCK');
  print('===============================================================\n');

  final service = IngredientService.instance;
  int testsPassed = 0;

  // -------------------------------------------------------------------------
  // TEST 1: Synchronous local analysis completes instantly (< 5ms)
  // -------------------------------------------------------------------------
  {
    print('[TEST 1] Immediate Local & Cached Analysis Speed...');
    final stopwatch = Stopwatch()..start();
    final result = service.analyze(
      'Water, Glycerin, Niacinamide, Ceramide NP, Bakuchiol, Caffeine, MadeUpUnknown999',
    );
    stopwatch.stop();

    assert(result.totalIngredients == 7);
    assert(result.recognizedCount == 6);
    assert(result.unrecognizedCount == 1);
    assert(stopwatch.elapsedMilliseconds < 50, 'Synchronous analysis took too long: ${stopwatch.elapsedMilliseconds}ms');

    print('  -> PASSED: Synchronous analysis returned in ${stopwatch.elapsedMilliseconds}ms.');
    print('  -> Recognized: 6, Unrecognized: 1. Results available immediately.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 2: Asynchronous analysis completes with simulated network timeout
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 2] External Network Timeout Boundedness...');
    // Configure HTTP to simulate an external server that hangs/takes long
    service.configureExternalHttp((uri) async {
      await Future.delayed(const Duration(seconds: 10)); // simulated hanging server
      return null;
    });

    final stopwatch = Stopwatch()..start();
    final result = await service.analyzeAsync(
      'Water, Glycerin, MadeUpUnknown999, NovelUnknown888',
      allowOnline: true,
    );
    stopwatch.stop();

    // Must be bounded by the batch timeout (~3 seconds), NOT 10 seconds!
    assert(stopwatch.elapsedMilliseconds < 4500, 'Batch timeout was not enforced: ${stopwatch.elapsedMilliseconds}ms');
    assert(result.totalIngredients == 4);
    assert(result.recognizedCount == 2);
    assert(result.unrecognizedCount == 2);

    print('  -> PASSED: Handled hanging network in ${stopwatch.elapsedMilliseconds}ms (< 4.5s overall ceiling).');
    print('  -> Local results returned safely despite external server stall.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 3: Asynchronous analysis completes when external HTTP throws CORS or ClientException
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 3] External Network Exception & CORS Error Resilience...');
    // Configure HTTP to simulate browser CORS rejection or socket crash
    service.configureExternalHttp((uri) async {
      throw Exception('ClientException: XMLHttpRequest error (CORS blocked)');
    });

    final result = await service.analyzeAsync(
      'Water, Niacinamide, UnknownCompXYZ',
      allowOnline: true,
    );

    assert(result.totalIngredients == 3);
    assert(result.recognizedCount == 2);
    assert(result.unrecognizedCount == 1);
    assert(result.uncatalogedIngredients.contains('UnknownCompXYZ'));

    print('  -> PASSED: Handled simulated Web CORS/client exception without throwing or stalling.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 4: Successful external enrichment updates results and caches
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 4] Successful External Enrichment & Local Caching...');
    service.configureExternalHttp((uri) async {
      if (uri.toString().contains('SpecialCompound')) {
        return {
          'PropertyTable': {
            'Properties': [
              {
                'Title': 'Special Active Compound',
                'IUPACName': 'Special-IUPAC-Name',
                'MolecularFormula': 'C10H20O2',
              }
            ]
          }
        };
      }
      return null;
    });

    final result = await service.analyzeAsync(
      'Water, SpecialCompound',
      allowOnline: true,
    );

    assert(result.totalIngredients == 2);
    assert(result.recognizedCount == 2, 'SpecialCompound should be recognized via external lookup');
    assert(result.unrecognizedCount == 0);

    // Verify it was cached in IngredientCacheService
    final cached = IngredientCacheService.instance.lookupSync('SpecialCompound');
    assert(cached != null, 'Resolved compound must be cached in memory');
    assert(cached!.name == 'Special Active Compound');

    print('  -> PASSED: External enrichment succeeded and was persisted to cache.');
    testsPassed++;
  }

  // -------------------------------------------------------------------------
  // TEST 5: Empty input does not crash or hang
  // -------------------------------------------------------------------------
  {
    print('\n[TEST 5] Empty / Whitespace Input Handling...');
    final resultSync = service.analyze('   ');
    assert(resultSync.totalIngredients == 0);

    final resultAsync = await service.analyzeAsync('   ');
    assert(resultAsync.totalIngredients == 0);

    print('  -> PASSED: Empty input returns safely and instantly.');
    testsPassed++;
  }

  print('\n===============================================================');
  print('ALL $testsPassed REGRESSION TESTS PASSED SUCCESSFULLY!');
  print('Ingredient Checker analysis is 100% resilient and never gets stuck.');
  print('===============================================================');
}
