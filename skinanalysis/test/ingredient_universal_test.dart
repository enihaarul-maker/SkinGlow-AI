import 'package:flutter_test/flutter_test.dart';
import 'package:skinanalysis/models/ingredient_model.dart';
import 'package:skinanalysis/services/ingredient_service.dart';

void main() {
  final service = IngredientService.instance;

  test('Test Case 1: Unknown ingredient handling and accurate counts', () {
    const input = 'Water, Glycerin, MadeUpIngredient123, Niacinamide';
    final result = service.analyze(input);

    expect(result.totalIngredients, 4);
    expect(result.recognizedCount, 3);
    expect(result.unrecognizedCount, 1);
    expect(result.databaseCoveragePercent, 75.0);
    expect(result.uncatalogedIngredients, contains('MadeUpIngredient123'));

    final unknownItem = result.ingredients.firstWhere(
      (item) => item.matchedText == 'MadeUpIngredient123',
    );
    expect(unknownItem.name, 'Unknown – Not in Database');
    expect(unknownItem.category, IngredientSafetyCategory.unknown);
    expect(unknownItem.benefits.isEmpty, isTrue);
    expect(unknownItem.comedogenicRating, -1);
    expect(unknownItem.irritancyRating, -1);
    expect(unknownItem.function, 'Uncataloged Compound');
  });

  test('Test Case 2: Minimalist 10% Niacinamide Serum', () {
    const input =
        'Water/Aqua, Niacinamide, Butylene Glycol, Zinc PCA, Centella Asiatica Extract, Glycerin, Hydroxyethylcellulose, Phenoxyethanol, Ethylhexylglycerin';
    final result = service.analyze(input);

    expect(result.totalIngredients, 9);
    expect(result.recognizedCount, 9);
    expect(result.unrecognizedCount, 0);
    expect(result.databaseCoveragePercent, 100.0);
    expect(result.beneficialCount, greaterThanOrEqualTo(4));
    expect(result.formulationProfile, contains('Active-Enriched'));
  });

  test('Test Case 3: CeraVe Moisturizing Cream (Barrier Lipids & Ceramides)', () {
    const input =
        'Water, Glycerin, Cetearyl Alcohol, Caprylic/Capric Triglyceride, Cetyl Alcohol, Ceramide NP, Ceramide AP, Ceramide EOP, Phytosphingosine, Cholesterol, Hyaluronic Acid, Petrolatum, Dimethicone, Phenoxyethanol, Ethylhexylglycerin';
    final result = service.analyze(input);

    expect(result.totalIngredients, 15);
    expect(result.recognizedCount, 15);
    expect(result.unrecognizedCount, 0);
    expect(result.databaseCoveragePercent, 100.0);

    // Verify key barrier repair ingredients are cataloged as beneficial
    final ceramideNP = result.ingredients.firstWhere((i) => i.name.contains('Ceramide NP'));
    expect(ceramideNP.category, IngredientSafetyCategory.beneficial);
    expect(ceramideNP.benefits, isNotEmpty);
  });

  test('Test Case 4: La Roche-Posay Anthelios SPF (Sunscreens & UV Filters)', () {
    const input =
        'Water, Alcohol Denat, Diisopropyl Sebacate, Silica, Avobenzone, Octocrylene, Titanium Dioxide, Dimethicone, Glycerin, Tocopherol';
    final result = service.analyze(input);

    expect(result.totalIngredients, 10);
    expect(result.recognizedCount, 10);
    expect(result.unrecognizedCount, 0);
    expect(result.databaseCoveragePercent, 100.0);

    // Verify UV filters
    final avobenzone = result.ingredients.firstWhere((i) => i.name == 'Avobenzone');
    expect(avobenzone.function, contains('UV'));
  });

  test('Test Case 5: Cetaphil Gentle Cleanser with Surfactants & Preservatives', () {
    const input =
        'Water, Cetyl Alcohol, Propylene Glycol, Sodium Lauryl Sulfate, Stearyl Alcohol, Methylparaben, Propylparaben';
    final result = service.analyze(input);

    expect(result.totalIngredients, 7);
    expect(result.recognizedCount, 7);
    expect(result.unrecognizedCount, 0);
    expect(result.databaseCoveragePercent, 100.0);
    expect(result.concernCount, greaterThanOrEqualTo(1)); // SLS flagged as high irritancy
  });
}
