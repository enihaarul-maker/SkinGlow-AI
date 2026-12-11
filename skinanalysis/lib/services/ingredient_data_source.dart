import '../models/ingredient_model.dart';

/// Contract for cosmetic ingredient data providers.
/// Enables seamless integration of local, cached, and external cosmetic registries
/// (such as the European Commission CosIng database, PubChem, and CIR)
/// without coupling business logic or UI layers.
abstract class IngredientDataSource {
  /// Friendly name of this data source (e.g., 'EU CosIng Database', 'Local Base')
  String get sourceName;

  /// Looks up an ingredient by normalized INCI name or alias.
  /// Returns [IngredientItem] if cataloged, or null if uncataloged.
  Future<IngredientItem?> lookup(String normalizedName);

  /// Synchronous lookup for in-memory / local databases.
  IngredientItem? lookupSync(String normalizedName);

  /// Returns all ingredients currently cataloged in this data source (if supported).
  List<IngredientItem> getAllIngredients();
}
