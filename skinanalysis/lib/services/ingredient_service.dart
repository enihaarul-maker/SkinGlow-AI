import '../models/ingredient_model.dart';
import 'cosing_database.dart';
import 'external_lookup_service.dart';
import 'ingredient_data_source.dart';

/// Local in-memory repository of cosmetic INCI ingredients.
/// Implements [IngredientDataSource] to allow future seamless integration of external cosmetic registries.
class LocalCosmeticDatabase implements IngredientDataSource {
  @override
  String get sourceName => 'SkinGlow Curated Base';

  static const List<IngredientItem> _catalog = [
    // =========================================================================
    // 1. CLEANSING SURFACTANTS & EMULSIFIERS (Face Washes, Cleansers)
    // =========================================================================
    IngredientItem(
      name: 'Sodium Cocoyl Isethionate',
      aliases: ['sci', 'baby foam'],
      category: IngredientSafetyCategory.neutral,
      function: 'Gentle Cleansing Surfactant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Mild, coconut-derived anionic surfactant that creates a rich, creamy lather without stripping the skin acid mantle.',
      benefits: ['Gentle effective cleansing', 'Preserves skin moisture barrier during washing'],
      cautions: ['Rinse thoroughly with lukewarm water'],
    ),
    IngredientItem(
      name: 'Cocamidopropyl Betaine',
      aliases: ['capb'],
      category: IngredientSafetyCategory.neutral,
      function: 'Amphoteric Surfactant & Foam Booster',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Secondary surfactant derived from coconut oil that reduces the harshness of primary detergents and increases lather.',
      benefits: ['Mild cleansing performance', 'Mitigates potential irritancy of other surfactants'],
      cautions: ['Rare contact allergy reported from manufacturing impurities (amidoamine)'],
    ),
    IngredientItem(
      name: 'Decyl Glucoside',
      aliases: ['decyl d-glucoside'],
      category: IngredientSafetyCategory.neutral,
      function: 'Non-Ionic Plant Surfactant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Plant-derived non-ionic surfactant known for exceptional gentleness and high biodegradability.',
      benefits: ['Ultra-gentle cleansing', 'Suitable for eczema, rosacea, and baby formulations'],
      cautions: ['Low foam volume compared to sulfates, but equally effective at dirt removal'],
    ),
    IngredientItem(
      name: 'Coco-Glucoside',
      aliases: ['coco glucoside'],
      category: IngredientSafetyCategory.neutral,
      function: 'Non-Ionic Mild Cleanser',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Gentle cleansing agent produced by the reaction of coconut fruit sugars with fatty alcohols.',
      benefits: ['Maintains skin lipid barrier', 'Non-stripping cleansing action'],
      cautions: ['Suitable for all sensitive and sensitized skin types'],
    ),
    IngredientItem(
      name: 'Sodium Lauroyl Sarcosinate',
      aliases: ['lauroyl sarcosinate'],
      category: IngredientSafetyCategory.neutral,
      function: 'Amino Acid-Derived Cleanser',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Skin-friendly surfactant derived from sarcosine (an amino acid) that produces luxurious foam without harshness.',
      benefits: ['Soft skin feel after rinsing', 'Superior gentleness to standard sulfates'],
      cautions: ['Not to be confused with harsh Sodium Lauryl Sulfate (SLS)'],
    ),
    IngredientItem(
      name: 'Stearic Acid',
      aliases: ['octadecanoic acid'],
      category: IngredientSafetyCategory.neutral,
      function: 'Fatty Acid Emulsifier & Thickener',
      comedogenicRating: 2,
      irritancyRating: 0,
      description: 'Naturally occurring saturated fatty acid providing structure to creams and forming rich lather in foaming face washes.',
      benefits: ['Strengthens cream texture', 'Forms soft protective emollient film'],
      cautions: ['In leave-on formulas, may be mildly comedogenic for very acne-prone pores'],
    ),
    IngredientItem(
      name: 'Myristic Acid',
      aliases: ['tetradecanoic acid'],
      category: IngredientSafetyCategory.neutral,
      function: 'Cleansing Fatty Acid',
      comedogenicRating: 3,
      irritancyRating: 0,
      description: 'Saturated 14-carbon fatty acid widely used in traditional Asian foaming cleansers when neutralized with potassium hydroxide.',
      benefits: ['Provides rich, dense cushion foam', 'Effectively dissolves sebum and impurities'],
      cautions: ['High concentrations in rinse-off washes can have an alkaline feel if not buffered'],
    ),
    IngredientItem(
      name: 'Potassium Hydroxide',
      aliases: ['koh', 'caustic potash'],
      category: IngredientSafetyCategory.neutral,
      function: 'Saponification Agent & pH Adjuster',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Alkaline mineral base used in cosmetic chemistry to neutralize fatty acids into gentle soap or balance formulation pH.',
      benefits: ['Essential for saponifying fatty acids in rich cleansers', 'Neutralized during formulation process'],
      cautions: ['Present as neutral salt in finished cosmetic products; not free caustic alkali'],
    ),

    // =========================================================================
    // 2. BARRIER REPAIR, LIPIDS & EMOLLIENTS (Moisturizers, Creams)
    // =========================================================================
    IngredientItem(
      name: 'Ceramide NP',
      aliases: ['ceramide 3', 'phytosphingosine'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Epidermal Barrier Structural Lipid',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Major physiological sphingolipid mimicking the intercellular cement of human stratum corneum to prevent moisture loss.',
      benefits: ['Repairs damaged skin barrier', 'Dramatically reduces trans-epidermal water loss (TEWL)', 'Soothes chronic dryness'],
      cautions: ['Most effective when formulated alongside cholesterol and free fatty acids'],
    ),
    IngredientItem(
      name: 'Ceramide AP',
      aliases: ['ceramide 6-ii'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Skin-Identical Barrier Lipid',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Essential barrier ceramide that supports natural cellular desquamation and strengthens skin barrier defense.',
      benefits: ['Fortifies barrier resilience', 'Smoothes rough, flaky skin'],
      cautions: ['Biocompatible and non-irritating for compromised barriers'],
    ),
    IngredientItem(
      name: 'Ceramide EOP',
      aliases: ['ceramide 1'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Long-Chain Acylceramide',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Unique ultra-long-chain ceramide containing linoleic acid, crucial for tying together stratum corneum lipid bilayers.',
      benefits: ['Locks lipid layers together', 'Restores extreme barrier compromise'],
      cautions: ['Vital component of clinical barrier creams (e.g. CeraVe formulas)'],
    ),
    IngredientItem(
      name: 'Ceramide Complex',
      aliases: [
        'ceramide blend',
        'skin lipid complex',
        'ceramide mixture',
        'ceramide multi-complex',
        'ceramide lipid complex',
      ],
      category: IngredientSafetyCategory.beneficial,
      function: 'Barrier Restoring Lipid Blend',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Generic commercial multi-ingredient lipid concentrate combining skin-identical ceramides (such as Ceramide NP, AP, and EOP), phytosphingosine, and cholesterol emulsified in a cosmetic base. Reinforces the stratum corneum intercellular lipid matrix.',
      benefits: [
        'Supports stratum corneum barrier lipids',
        'Reduces trans-epidermal water loss (TEWL)',
        'Conditions and restores lipid suppleness to dry barriers',
      ],
      cautions: [
        'Generic commercial blend label; individual ceramide ratios and exact concentrations depend on manufacturer formulation.',
      ],
      dataSource: 'SkinGlow Curated Base',
      regulatoryStatus: 'Cosmetic Blend (Multi-Ingredient Base)',
      isVerifiedIdentity: true,
    ),
    IngredientItem(
      name: 'Cholesterol',
      aliases: ['natural skin sterol'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Physiological Barrier Sterol',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Essential natural component of skin barrier lipids that works in synergy with ceramides to maintain bilayer fluidity.',
      benefits: ['Enhances skin elasticity and barrier recovery', 'Prevents barrier flakiness and tightness'],
      cautions: ['Natural cosmetic grade; entirely safe and non-comedogenic'],
    ),
    IngredientItem(
      name: 'Squalane',
      aliases: ['phytosqualane', 'hydrogenated squalene'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Biocompatible Biomimetic Emollient',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Stable hydrogenated form of squalene naturally present in human sebum; deeply conditions without clogging pores.',
      benefits: ['Weightless non-greasy hydration', 'Softens texture and restores lipid suppleness', 'Safe for fungal acne prone skin'],
      cautions: ['Well tolerated across all skin types from oily to severe dry'],
    ),
    IngredientItem(
      name: 'Caprylic/Capric Triglyceride',
      aliases: ['fractionated coconut oil'],
      category: IngredientSafetyCategory.neutral,
      function: 'Silky Emollient & Skin Conditioning Agent',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Derived from coconut oil and glycerin, this stable ester provides silky emollience without greasy residue.',
      benefits: ['Enhances spreadability of face creams', 'Replenishes intercellular surface lipids'],
      cautions: ['Unlike raw unrefined coconut oil, this fractionated ester is low-comedogenic'],
    ),
    IngredientItem(
      name: 'Petrolatum',
      aliases: ['white petroleum jelly', 'petroleum jelly'],
      category: IngredientSafetyCategory.neutral,
      function: 'Gold-Standard Occlusive Moisturizer',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'The single most effective moisture-locking occlusive in dermatology, reducing TEWL by up to 98%.',
      benefits: ['Unmatched barrier protection', 'Accelerates wound and chapped barrier recovery'],
      cautions: ['Too rich for acne-prone skin in high leave-on amounts; ideal for slugging or dry zones'],
    ),
    IngredientItem(
      name: 'Mineral Oil',
      aliases: ['paraffinum liquidum', 'liquid paraffin'],
      category: IngredientSafetyCategory.neutral,
      function: 'Inert Occlusive Emollient',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'High-purity cosmetic-grade occlusive that sits on the skin surface to seal in water without penetrating pores.',
      benefits: ['Non-allergenic barrier shield', 'Excellent for eczema-prone and sensitive skin'],
      cautions: ['Cosmetic mineral oil is highly refined and non-comedogenic according to CIR studies'],
    ),
    IngredientItem(
      name: 'Butyrospermum Parkii (Shea) Butter',
      aliases: ['shea butter', 'butyrospermum parkii'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Nourishing Plant Lipid & Antioxidant',
      comedogenicRating: 2,
      irritancyRating: 0,
      description: 'Rich plant butter extracted from African karite tree nuts, high in stearic acid, oleic acid, and soothing triterpenes.',
      benefits: ['Deeply nourishes dry skin', 'Relieves windburn and chapped patches', 'Natural anti-inflammatory phytosterols'],
      cautions: ['May feel heavy on oily, congestion-prone T-zones in warm climates'],
    ),
    IngredientItem(
      name: 'Simmondsia Chinensis (Jojoba) Seed Oil',
      aliases: ['jojoba oil', 'simmondsia chinensis'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Liquid Wax Ester Biomimetic',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Botanical wax ester structurally resembling human sebum, helping balance natural oil levels.',
      benefits: ['Balances sebum production in oily skin', 'Lightweight non-greasy emollient'],
      cautions: ['Suitable for combination and acne-prone skin when formulated in moderate amounts'],
    ),
    IngredientItem(
      name: 'Dimethicone',
      aliases: ['polydimethylsiloxane', 'dimethicone crosspolymer'],
      category: IngredientSafetyCategory.neutral,
      function: 'Breathable Protective Silicone',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Medical-grade cosmetic silicone that provides velvety slip and creates a breathable moisture-locking seal.',
      benefits: ['Prevents trans-epidermal water loss', 'Smooths rough texture and blurs fine lines', 'Non-comedogenic barrier shield'],
      cautions: ['Wash off thoroughly with an evening cleanser'],
    ),
    IngredientItem(
      name: 'Cetearyl Alcohol',
      aliases: ['cetostearyl alcohol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Fatty Alcohol Emollient & Stabilizer',
      comedogenicRating: 2,
      irritancyRating: 0,
      description: 'Hydrating fatty alcohol (distinct from drying alcohol) that gives lotions their luxurious viscosity and conditions skin.',
      benefits: ['Nourishing emollient feel', 'Stabilizes oil-in-water emulsions'],
      cautions: ['Non-drying and non-stripping'],
    ),
    IngredientItem(
      name: 'Cetyl Alcohol',
      aliases: ['1-hexadecanol', 'palmityl alcohol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Fatty Alcohol Conditioning Agent',
      comedogenicRating: 2,
      irritancyRating: 0,
      description: 'Plant-derived fatty alcohol that softens rough skin and stabilizes creams.',
      benefits: ['Softens stratum corneum', 'Adds body to cream textures'],
      cautions: ['Safe, non-drying fatty alcohol'],
    ),

    // =========================================================================
    // 3. HUMECTANTS & NATURAL MOISTURIZING FACTORS (NMF)
    // =========================================================================
    IngredientItem(
      name: 'Glycerin',
      aliases: ['glycerol'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Core Humectant & NMF Component',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'The cornerstone humectant in cosmetic science, drawing ambient and cellular water into stratum corneum.',
      benefits: ['24-hour hydration support', 'Enhances skin barrier lipid maturation', 'Combats flakiness and tightness'],
      cautions: ['Exceptionally safe and biocompatible across all skin types'],
    ),
    IngredientItem(
      name: 'Hyaluronic Acid',
      aliases: ['sodium hyaluronate', 'hydrolyzed hyaluronic acid', 'sodium acetylated hyaluronate', 'ha'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Multi-Depth Viscoelastic Humectant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Glycosaminoglycan holding up to 1,000 times its molecular weight in water to plump and hydrate epidermis.',
      benefits: ['Plumps superficial dehydration lines', 'Delivers deep moisture resilience', 'Supports cellular wound repair'],
      cautions: ['In dry climates, layer beneath an emollient or moisturizer to seal in moisture'],
    ),
    IngredientItem(
      name: 'Panthenol',
      aliases: ['provitamin b5', 'dexpanthenol'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Provitamin Humectant & Tissue Repair',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Provitamin B5 converts inside skin into pantothenic acid, relieving burning sensations and speeding barrier repair.',
      benefits: ['Relieves itching and erythema', 'Maintains stratum corneum flexibility', 'Accelerates barrier healing'],
      cautions: ['Hypoallergenic and exceptionally safe for all ages'],
    ),
    IngredientItem(
      name: 'Betaine',
      aliases: ['trimethylglycine'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Osmoprotectant & Amino Acid Humectant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Naturally occurring amino acid osmolytic agent derived from sugar beets that protects cells against environmental osmotic stress.',
      benefits: ['Maintains cellular hydration balance', 'Improves skin feel and silkiness'],
      cautions: ['Non-irritating, gentle humectant'],
    ),
    IngredientItem(
      name: 'Sodium PCA',
      aliases: ['pca soda', 'pyrrolidone carboxylic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Natural Moisturizing Factor (NMF)',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Sodium salt of pyrrolidone carbonic acid, naturally accounting for 12% of human skin Natural Moisturizing Factors.',
      benefits: ['Rebuilds intrinsic hydration reserves', 'Higher water-binding capacity than glycerin'],
      cautions: ['Naturally synthesized by healthy human skin'],
    ),
    IngredientItem(
      name: 'Allantoin',
      aliases: ['glyoxyldiureide'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Anti-Irritant Skin Protectant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'FDA-recognized skin protectant that promotes epithelial stimulation and relieves surface irritation.',
      benefits: ['Calms stinging, redness, and flaking', 'Promotes cellular regeneration'],
      cautions: ['Exceptionally well tolerated by sensitized barriers'],
    ),
    IngredientItem(
      name: 'Saccharide Isomerate',
      aliases: [
        'pentavitin',
        'd-glucopyranosyl d-fructofuranoside',
        'carbohydrate isomerate',
        'plant carbohydrate complex',
        'saccharide isomerate (pentavitin)',
      ],
      category: IngredientSafetyCategory.beneficial,
      function: 'Deep Moisture-Binding Carbohydrate',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Plant-derived carbohydrate complex with an identical carbohydrate composition to human stratum corneum natural moisturizing factors (NMF). Binds to lysine epsilon-amino groups in skin keratin to provide deep hydration that resists wash-off.',
      benefits: [
        'Binds to skin keratin for 72-hour deep hydration',
        'Strengthens stratum corneum moisture retention and barrier integrity',
        'Soothes dry, flaky skin and reduces trans-epidermal water loss (TEWL)',
      ],
      cautions: [
        'Exceptionally well tolerated and non-irritating across all sensitive skin types.',
      ],
      dataSource: 'SkinGlow Curated Base',
      regulatoryStatus: 'EU CosIng Listed (Cosmetic Substance)',
      casNumber: '100843-66-1',
      isVerifiedIdentity: true,
    ),
    IngredientItem(
      name: 'Butylene Glycol',
      aliases: ['1,3-butanediol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Humectant & Active Delivery Solvent',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Low-viscosity organic humectant that enhances product spreadability and aids penetration of active ingredients.',
      benefits: ['Lightweight hydration', 'Increases active compound bioavailability'],
      cautions: ['Standard cosmetic base solvent with extremely low allergen profile'],
    ),
    IngredientItem(
      name: 'Propanediol',
      aliases: ['1,3-propanediol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Plant-Derived Solvent & Humectant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Natural corn-fermented humectant and solvent often used as a gentle, sustainable alternative to propylene glycol.',
      benefits: ['Silky non-tacky finish', 'Enhances preservative booster activity'],
      cautions: ['Gentler and less sensitizing than petroleum propylene glycol'],
    ),

    // =========================================================================
    // 4. DERMATOLOGICAL ACTIVES (Serums, Toners, Treatments)
    // =========================================================================
    IngredientItem(
      name: 'Niacinamide',
      aliases: ['vitamin b3', 'nicotinamide', 'nicotinic acid amide'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Multifunctional Barrier & Pore Active',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Evidence-backed antioxidant vitamin that stimulates ceramide synthesis, reduces sebum flow, and inhibits melanosome transfer.',
      benefits: ['Calms redness & inflammation', 'Reduces appearance of enlarged pores', 'Fades post-inflammatory hyperpigmentation'],
      cautions: ['Formulations >10% may trigger transient flushing in hyper-reactive skin; 2-5% is clinically optimal'],
    ),
    IngredientItem(
      name: 'Salicylic Acid',
      aliases: ['bha', 'beta hydroxy acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Lipophilic Pore Exfoliant',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Oil-soluble organic beta hydroxy acid that penetrates inside lipid-rich follicles to dissolve trapped sebum.',
      benefits: ['Unclogs blackheads and whiteheads', 'Anti-inflammatory action on acne lesions', 'Refines bumpy skin texture'],
      cautions: ['Overuse may cause dryness or peeling; introduce 2-3 nights per week'],
    ),
    IngredientItem(
      name: 'Glycolic Acid',
      aliases: ['aha', 'hydroxyacetic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Keratolytic AHA Exfoliant',
      comedogenicRating: 0,
      irritancyRating: 2,
      description: 'Smallest molecule alpha hydroxy acid that dissolves protein desmosomes binding dead surface cells.',
      benefits: ['Fades dark spots and sun damage', 'Accelerates cellular turnover', 'Evens rough skin texture'],
      cautions: ['Increases sun sensitivity; always use daily broad-spectrum SPF 50+ sunscreen'],
    ),
    IngredientItem(
      name: 'Lactic Acid',
      aliases: ['2-hydroxypropanoic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Gentle AHA Exfoliant & Humectant',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Larger-molecule AHA that exfoliates surface skin while simultaneously boosting natural moisture retention.',
      benefits: ['Gentler than glycolic acid', 'Hydrates while improving skin clarity', 'Ideal for dry and sensitive skin types'],
      cautions: ['May cause mild tingling during first few applications'],
    ),
    IngredientItem(
      name: 'Azelaic Acid',
      aliases: ['potassium azeloyl diglycinate'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Anti-Redness, Acne & Tone Clarifier',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Naturally derived dicarboxylic acid that targets Cutibacterium acnes, suppresses redness, and inhibits tyrosinase.',
      benefits: ['Dermatologist benchmark for rosacea & erythema', 'Clears inflammatory blemishes', 'Fades post-acne dark marks'],
      cautions: ['Mild transient tingling or itchiness may occur during first week of use'],
    ),
    IngredientItem(
      name: 'Zinc PCA',
      aliases: ['zinc pyrrolidone carboxylic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Sebum-Regulating Antimicrobial',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Zinc salt of pyrrolidone carboxylic acid that curtails excess dihydrotestosterone sebum production while hydrating.',
      benefits: ['Controls midday shine & sebum flow', 'Inhibits acne-causing bacterial proliferation', 'Accelerates blemish healing'],
      cautions: ['Frequently paired with Niacinamide in oily and acne formulations'],
    ),
    IngredientItem(
      name: 'Ascorbic Acid',
      aliases: ['vitamin c', 'l-ascorbic acid', 'sodium ascorbyl phosphate', 'tetrahexyldecyl ascorbate', 'ethyl ascorbic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Potent Antioxidant & Collagen Stimulator',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Pure Vitamin C neutralizes free radical oxidative damage, stimulates collagen synthesis, and brightens tone.',
      benefits: ['Brightens stubborn dark spots', 'Enhances daytime UV photoprotection', 'Firms skin architecture'],
      cautions: ['Pure L-Ascorbic Acid requires acidic pH (<3.5) which can tingle sensitive skin; store away from sunlight'],
    ),
    IngredientItem(
      name: 'Retinol',
      aliases: ['vitamin a', 'retinyl palmitate', 'retinal', 'retinaldehyde', 'hydroxypinacolone retinoate'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Gold-Standard Cellular Renewal',
      comedogenicRating: 0,
      irritancyRating: 2,
      description: 'Vitamin A derivative scientifically proven to accelerate cellular turnover, stimulate collagen, and clear pores.',
      benefits: ['Smooths fine lines and wrinkles', 'Improves skin firmness and elasticity', 'Fades stubborn photoaging spots'],
      cautions: ['Requires gradual phased introduction (sandwich technique); contraindicated in pregnancy'],
    ),
    IngredientItem(
      name: 'Centella Asiatica Extract',
      aliases: ['cica', 'gotu kola', 'madecassoside', 'asiaticoside', 'asiatic acid', 'madecassic acid'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Anti-Inflammatory & Wound Healer',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Medicinal herb rich in triterpenes that suppresses inflammatory cytokines and accelerates epidermal healing.',
      benefits: ['Rapidly calms visible redness and stinging', 'Promotes collagen synthesis', 'Protects against environmental stress'],
      cautions: ['Exceptionally well tolerated across all sensitive and rosacea-prone skin'],
    ),
    IngredientItem(
      name: 'Tranexamic Acid',
      aliases: ['txa'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Anti-Pigmentation & Melasma Agent',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Synthetic derivative of amino acid lysine that blocks interactions between melanocytes and keratinocytes.',
      benefits: ['Fades stubborn melasma and sun spots', 'Reduces post-inflammatory erythema (red marks)', 'Non-exfoliating brightening'],
      cautions: ['Very gentle; works synergistically with Niacinamide and Vitamin C'],
    ),
    IngredientItem(
      name: 'Alpha-Arbutin',
      aliases: ['alpha arbutin', 'arbutin'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Targeted Tyrosinase Inhibitor',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Biosynthetic active that slowly releases hydroquinone at cellular level to safely inhibit melanin synthesis.',
      benefits: ['Lightens hyperpigmentation and freckles', 'Evens blotchy skin tone'],
      cautions: ['More stable and effective than beta-arbutin; safe for long-term daily use'],
    ),
    IngredientItem(
      name: 'Camellia Sinensis (Green Tea) Leaf Extract',
      aliases: ['green tea extract', 'egcg'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Polyphenol Antioxidant',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Botanical extract rich in epigallocatechin gallate (EGCG) providing potent antioxidant and anti-sebum properties.',
      benefits: ['Reduces visible facial oiliness', 'Soothes UV-induced inflammation', 'Protects against pollution damage'],
      cautions: ['Natural antioxidant extract; compatible with all skin types'],
    ),
    IngredientItem(
      name: 'Avena Sativa (Oat) Kernel Extract',
      aliases: [
        'oatmeal extract',
        'oat extract',
        'avena sativa extract',
        'avena sativa (oat) extract',
        'avena sativa kernel extract',
        'colloidal oat extract',
        'avena sativa (oat) kernel extract',
        'oat kernel extract',
        'avena sativa (oat) meal extract',
        'avena sativa meal extract',
      ],
      category: IngredientSafetyCategory.beneficial,
      function: 'Anti-Irritant & Barrier Soother',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Nutrient-dense extract from oat groats rich in avenanthramides, beta-glucan, lipids, and colloidal polysaccharides. Clinically established to calm erythema, inhibit pro-inflammatory cytokines, and relieve itching in dry or sensitive barriers.',
      benefits: [
        'Avenanthramides visibly reduce redness, itching, and neurogenic irritation',
        'Beta-glucan promotes epidermal barrier hydration and cellular recovery',
        'Calms reactive, eczema-prone, and sensitive skin barriers',
      ],
      cautions: [
        'Exceptionally gentle and well tolerated across all sensitized and barrier-compromised skin.',
      ],
      dataSource: 'SkinGlow Curated Base',
      regulatoryStatus: 'EU CosIng Listed (Cosmetic Substance)',
      casNumber: '84012-26-0',
      isVerifiedIdentity: true,
    ),
    IngredientItem(
      name: 'Tocopherol',
      aliases: ['vitamin e', 'tocopheryl acetate'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Lipophilic Free-Radical Scavenger',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Primary fat-soluble antioxidant protecting cellular membrane lipids from oxidative degradation.',
      benefits: ['Prevents UV-induced lipid peroxidation', 'Synergizes with Vitamin C for 4x antioxidant defense'],
      cautions: ['Very rarely, synthetic high-concentration acetate forms may sensitize reactive acne skin'],
    ),

    // =========================================================================
    // 5. SUNSCREEN UV FILTERS (Mineral & Chemical Sunscreens)
    // =========================================================================
    IngredientItem(
      name: 'Zinc Oxide',
      aliases: ['ci 77947', 'mineral filter'],
      category: IngredientSafetyCategory.neutral,
      function: 'Broad-Spectrum Mineral UV Filter',
      comedogenicRating: 1,
      irritancyRating: 0,
      description: 'Inert physical mineral filter offering broad-spectrum photoprotection across UVB, UVA2, and UVA1 spectrums.',
      benefits: ['Soothes irritated and post-procedure skin', 'Photostable full-spectrum UV defense'],
      cautions: ['Micronized non-nano forms minimize white cast on deeper Fitzpatrick skin tones'],
    ),
    IngredientItem(
      name: 'Titanium Dioxide',
      aliases: ['ci 77891'],
      category: IngredientSafetyCategory.neutral,
      function: 'Physical Mineral UV & Pigment Filter',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Physical sunscreen mineral that scatters and reflects incoming UVB and short UVA rays.',
      benefits: ['Gentle mineral photoprotection', 'Safe for sensitive and rosacea-prone skin'],
      cautions: ['May leave a subtle cast if un-tinted on deeper skin tones'],
    ),
    IngredientItem(
      name: 'Avobenzone',
      aliases: ['butyl methoxydibenzoylmethane', 'parsols 1789'],
      category: IngredientSafetyCategory.neutral,
      function: 'UVA1 & UVA2 Chemical Filter',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Globally approved oil-soluble organic chemical sunscreen filter providing protection across long UVA rays.',
      benefits: ['Defends against deep UVA photoaging', 'Leaves zero white cast on any skin tone'],
      cautions: ['Requires photostabilizers (such as Octocrylene); may sting eyes if applied too close to lash line'],
    ),
    IngredientItem(
      name: 'Octinoxate',
      aliases: ['ethylhexyl methoxycinnamate', 'octyl methoxycinnamate'],
      category: IngredientSafetyCategory.neutral,
      function: 'UVB Absorber',
      comedogenicRating: 1,
      irritancyRating: 1,
      description: 'Clear, oil-soluble organic chemical filter with high peak absorption in the sunburn-inducing UVB spectrum.',
      benefits: ['Prevents acute sunburn and UV erythema', 'Lightweight cosmetic elegance'],
      cautions: ['Degrades in sunlight unless stabilized by complementary filters'],
    ),
    IngredientItem(
      name: 'Octocrylene',
      aliases: ['2-ethylhexyl 2-cyano-3,3-diphenylacrylate'],
      category: IngredientSafetyCategory.neutral,
      function: 'UVB / UVA2 Filter & Photostabilizer',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Oil-soluble organic UV absorber that stabilizes notoriously fragile filters like Avobenzone.',
      benefits: ['Enhances overall sunscreen photostability', 'Water-resistant formulation booster'],
      cautions: ['Occasional contact photoallergy reported in individuals sensitive to ketoprofen'],
    ),
    IngredientItem(
      name: 'Bis-Ethylhexyloxyphenol Methoxyphenyl Triazine',
      aliases: ['tinosorb s', 'bemotrizinol'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Next-Generation Broad-Spectrum Filter',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Broad-spectrum modern chemical filter offering photostability across both UVB and full UVA spectrums.',
      benefits: ['Exceptional photostability (does not degrade in sun)', 'Minimal white cast and superior skin tolerance'],
      cautions: ['Approved across Europe, Asia, and Australia as premium photoprotective filter'],
    ),
    IngredientItem(
      name: 'Methylene Bis-Benzotriazolyl Tetramethylbutylphenol',
      aliases: ['tinosorb m', 'bisoctrizole'],
      category: IngredientSafetyCategory.beneficial,
      function: 'Hybrid Organic-Microfine UV Filter',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Hybrid filter that both absorbs UV radiation and scatters light like a mineral pigment.',
      benefits: ['Photostable across entire UV spectrum into blue light', 'Excellent skin tolerance'],
      cautions: ['May leave slight light-scattering sheen on dark complexions if heavily applied'],
    ),

    // =========================================================================
    // 6. FUNCTIONAL BASE, STABILIZERS, PRESERVATIVES (Universal)
    // =========================================================================
    IngredientItem(
      name: 'Water',
      aliases: ['aqua', 'eau', 'purified water', 'deionized water'],
      category: IngredientSafetyCategory.neutral,
      function: 'Universal Cosmetic Solvent & Vehicle',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Deionized cosmetic water acting as the vehicle dissolving water-soluble active compounds.',
      benefits: ['Essential hydration medium', 'Enables light spreadable textures'],
      cautions: ['Requires preservatives in aqueous formulas to inhibit microbial growth'],
    ),
    IngredientItem(
      name: 'Xanthan Gum',
      aliases: ['corn sugar gum'],
      category: IngredientSafetyCategory.neutral,
      function: 'Natural Rheology Modifier',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Natural polysaccharide derived from fermentation of glucose that thickens serums and stabilizes emulsions.',
      benefits: ['Creates smooth non-sticky gel texture', 'Maintains uniform active particle suspension'],
      cautions: ['Inert, non-irritating natural polymer'],
    ),
    IngredientItem(
      name: 'Carbomer',
      aliases: ['polyacrylic acid', 'carbopol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Gel Thickening Polymer',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'High-molecular-weight synthetic polymer used to transform liquids into crystal-clear cosmetic gels.',
      benefits: ['Gives refreshing weightless gel texture', 'Non-comedogenic and non-greasy'],
      cautions: ['Requires neutral pH to achieve optimal viscosity'],
    ),
    IngredientItem(
      name: 'Phenoxyethanol',
      aliases: ['2-phenoxyethanol'],
      category: IngredientSafetyCategory.neutral,
      function: 'Broad-Spectrum Antimicrobial Preservative',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Globally regulated cosmetic preservative protecting water-based skincare from bacteria, yeast, and molds.',
      benefits: ['Prevents harmful microbial contamination', 'Safe replacement for parabens and formaldehyde releasers'],
      cautions: ['Safe when used under regulatory threshold (<= 1%)'],
    ),
    IngredientItem(
      name: 'Ethylhexylglycerin',
      aliases: ['octoxyglycerin'],
      category: IngredientSafetyCategory.neutral,
      function: 'Preservative Booster & Emollient',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Glycerin-derived conditioning agent that weakens bacterial cell membranes, boosting preservative efficacy.',
      benefits: ['Enhances antimicrobial defense', 'Conditions skin surface'],
      cautions: ['Standard cosmetic ingredient widely paired with Phenoxyethanol'],
    ),
    IngredientItem(
      name: 'Disodium EDTA',
      aliases: ['edta disodium', 'tetrasodium edta'],
      category: IngredientSafetyCategory.neutral,
      function: 'Chelating Agent',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Cosmetic chelator that binds to trace metal ions in water, preventing product discoloration, rancidity, and breakdown.',
      benefits: ['Protects active ingredients from oxidation', 'Maintains formula clarity and freshness'],
      cautions: ['Inert at standard cosmetic levels (0.05 - 0.2%)'],
    ),
    IngredientItem(
      name: 'Citric Acid',
      aliases: ['2-hydroxypropane-1,2,3-tricarboxylic acid'],
      category: IngredientSafetyCategory.neutral,
      function: 'pH Buffer & Chelator',
      comedogenicRating: 0,
      irritancyRating: 1,
      description: 'Organic acid derived from citrus fermentation used in tiny amounts to adjust product pH to match natural skin barrier (pH 5.0 - 5.5).',
      benefits: ['Maintains skin-friendly acidic formulation pH'],
      cautions: ['Used strictly as pH balancer at <0.5%; not an active chemical peel at buffer levels'],
    ),
    IngredientItem(
      name: 'Sodium Hydroxide',
      aliases: ['naoh', 'lye', 'caustic soda'],
      category: IngredientSafetyCategory.neutral,
      function: 'pH Neutralizer',
      comedogenicRating: 0,
      irritancyRating: 0,
      description: 'Alkaline mineral base used in precise micro-droplets to neutralize acidic gelling agents like Carbomer.',
      benefits: ['Creates stable neutral skin-compatible pH in finished lotions'],
      cautions: ['Fully neutralized in finished formula; no free sodium hydroxide remains'],
    ),

    // =========================================================================
    // 7. POTENTIAL CONCERNS / SENSITIZERS / HARSH SURFACTANTS
    // =========================================================================
    IngredientItem(
      name: 'Alcohol Denat',
      aliases: ['denatured alcohol', 'ethanol', 'sd alcohol 40', 'ethyl alcohol', 'isopropyl alcohol'],
      category: IngredientSafetyCategory.concern,
      function: 'Astringent & Fast-Drying Solvent',
      comedogenicRating: 0,
      irritancyRating: 4,
      description: 'Volatile simple alcohol used for quick absorption or degreasing, but strips protective intercellular lipids with regular use.',
      benefits: ['Produces ultra-light, matte finish', 'Enhances short-term penetration of certain actives'],
      cautions: ['Disrupts moisture barrier', 'Triggers rebound oiliness in acne skin', 'Can induce stinging and erythema in dry/sensitive skin'],
    ),
    IngredientItem(
      name: 'Fragrance / Parfum',
      aliases: ['parfum', 'fragrance', 'aroma', 'synthetic perfume'],
      category: IngredientSafetyCategory.concern,
      function: 'Sensory Masking / Scenting Compound',
      comedogenicRating: 0,
      irritancyRating: 4,
      description: 'Complex proprietary chemical mixtures added for scent; identified by dermatologists as a leading cause of cosmetic allergic contact dermatitis.',
      benefits: ['Provides pleasant sensory user experience'],
      cautions: ['High sensitization frequency in eczema and rosacea', 'Zero physiological benefit to skin health'],
    ),
    IngredientItem(
      name: 'Sodium Lauryl Sulfate',
      aliases: ['sls', 'sodium dodecyl sulfate'],
      category: IngredientSafetyCategory.concern,
      function: 'Aggressive Foaming Surfactant',
      comedogenicRating: 0,
      irritancyRating: 5,
      description: 'Harsh anionic detergent that leaches natural moisturizing factors and denatures stratum corneum barrier proteins.',
      benefits: ['Creates voluminous, stiff foam'],
      cautions: ['Standard positive benchmark for irritancy in patch tests', 'Can trigger tightness and barrier peeling'],
    ),
    IngredientItem(
      name: 'Essential Oils (Citrus / Mint / Lavender)',
      aliases: ['lavender oil', 'limonene', 'linalool', 'citronellol', 'geraniol', 'peppermint oil', 'eucalyptus oil', 'citrus limon peel oil'],
      category: IngredientSafetyCategory.concern,
      function: 'Volatile Plant Aromatic Allergen',
      comedogenicRating: 1,
      irritancyRating: 4,
      description: 'Concentrated volatile botanical terpenes that readily oxidize on exposure to air and light, creating sensitizing hydroperoxides.',
      benefits: ['Natural herbal aromatherapeutic fragrance'],
      cautions: ['Citrus oils can induce phototoxic blistering in UV sunlight (furanocoumarins)', 'High allergen risk on reactive barriers'],
    ),
    IngredientItem(
      name: 'Cocos Nucifera (Coconut) Oil',
      aliases: ['coconut oil', 'virgin coconut oil'],
      category: IngredientSafetyCategory.concern,
      function: 'Heavy Occlusive Plant Lipid',
      comedogenicRating: 4,
      irritancyRating: 1,
      description: 'High-lauric acid solid plant fat that forms an impermeable occlusive layer, frequently clogging facial pores.',
      benefits: ['Deeply conditioning for dry body skin, hands, and hair'],
      cautions: ['High comedogenic index (4/5); known trigger for microcomedone congestion and breakouts on facial skin'],
    ),
    IngredientItem(
      name: 'Witch Hazel Extract',
      aliases: ['hamamelis virginiana', 'witch hazel'],
      category: IngredientSafetyCategory.concern,
      function: 'Astringent & Tannin Source',
      comedogenicRating: 0,
      irritancyRating: 3,
      description: 'Distilled plant extract high in polyphenolic tannins and often commercially distilled with 14% denatured alcohol.',
      benefits: ['Temporary pore-constricting sensation', 'Immediate degreasing'],
      cautions: ['Tannins precipitate surface proteins and can sensitize skin barrier with repeated daily use'],
    ),
    IngredientItem(
      name: 'Methylisothiazolinone',
      aliases: ['mi', 'mci', 'methylchloroisothiazolinone', 'kathon cg'],
      category: IngredientSafetyCategory.concern,
      function: 'High-Allergen Biocide Preservative',
      comedogenicRating: 0,
      irritancyRating: 5,
      description: 'Potent synthetic preservative restricted in leave-on cosmetic formulas in the EU and North America due to allergic contact dermatitis rates.',
      benefits: ['High industrial antimicrobial power at trace levels'],
      cautions: ['Strong allergen; avoid in leave-on facial skincare'],
    ),
  ];

  @override
  Future<IngredientItem?> lookup(String normalizedName) async {
    return lookupSync(normalizedName);
  }

  @override
  IngredientItem? lookupSync(String normalizedName) {
    final lower = normalizedName.toLowerCase().trim();
    if (lower.isEmpty) return null;

    // 1. Exact canonical name match
    for (final item in _catalog) {
      if (item.name.toLowerCase() == lower) {
        return item;
      }
    }

    // 2. Exact alias match
    for (final item in _catalog) {
      for (final alias in item.aliases) {
        if (alias.toLowerCase() == lower) {
          return item;
        }
      }
    }

    // 3. Multi-word phrase boundary match
    for (final item in _catalog) {
      final dbLower = item.name.toLowerCase();
      if (lower.startsWith(dbLower) || lower.endsWith(dbLower)) {
        return item;
      }
      for (final alias in item.aliases) {
        final aliasLower = alias.toLowerCase();
        if (lower.startsWith(aliasLower) || lower.endsWith(aliasLower)) {
          return item;
        }
      }
    }

    return null;
  }

  @override
  List<IngredientItem> getAllIngredients() {
    return List.unmodifiable(_catalog);
  }
}

/// Universal, brand-agnostic cosmetic ingredient analysis service.
/// Connects Curated Local, EU CosIng Database, and External Registries with offline caching.
class IngredientService {
  final IngredientDataSource _dataSource;

  IngredientService({IngredientDataSource? dataSource})
      : _dataSource = dataSource ??
            CompositeIngredientDataSource(
              localBase: LocalCosmeticDatabase(),
              cosingDb: CosIngDatabase(),
              cacheService: IngredientCacheService.instance,
              externalRegistry: ExternalCosmeticRegistry(),
            );

  static final IngredientService instance = IngredientService();

  /// Configures external HTTP transport for online chemical registry queries.
  void configureExternalHttp(HttpJsonGet httpGet) {
    final ds = _dataSource;
    if (ds is CompositeIngredientDataSource) {
      ds.configureExternalHttp(httpGet);
    }
  }

  /// Pre-loads the bundled INCI asset database (500+ ingredients) in the background.
  /// Call during app initialization (e.g., in main() or screen initState) for fast
  /// first-use analysis. The asset DB loads asynchronously and falls back to curated
  /// base + CosIng for any ingredients not yet loaded.
  Future<void> preloadAssetDatabase() async {
    final ds = _dataSource;
    if (ds is CompositeIngredientDataSource) {
      await ds.preloadAssetDatabase();
    }
  }

  /// Synchronous analysis using offline and cached datasets (Local Base + EU CosIng + Local Cache).
  IngredientAnalysisResult analyze(String rawInput) {
    if (rawInput.trim().isEmpty) {
      return _emptyResult();
    }

    final tokens = _tokenizeIngredients(rawInput);
    final results = <IngredientItem>[];

    int beneficial = 0;
    int neutral = 0;
    int concerns = 0;
    int unknownCount = 0;
    int localCount = 0;
    int cosingCount = 0;
    int cacheCount = 0;

    final highlights = <String>[];
    final formulationCautions = <String>[];
    final uncataloged = <String>[];
    final regulatoryAlerts = <String>[];

    for (final token in tokens) {
      final normalized = _normalizeToken(token);
      if (normalized.isEmpty) continue;

      final matched = _dataSource.lookupSync(normalized);

      if (matched != null) {
        final item = matched.copyWith(matchedText: token);
        results.add(item);
        _tallyIngredient(
          item,
          token,
          onBeneficial: () => beneficial++,
          onNeutral: () => neutral++,
          onConcern: () => concerns++,
          onLocal: () => localCount++,
          onCosIng: () => cosingCount++,
          onCache: () => cacheCount++,
          highlights: highlights,
          formulationCautions: formulationCautions,
          regulatoryAlerts: regulatoryAlerts,
        );
      } else {
        unknownCount++;
        uncataloged.add(token);
        results.add(_createUnknownItem(token));
      }
    }

    return _buildResult(
      results: results,
      beneficial: beneficial,
      neutral: neutral,
      concerns: concerns,
      unknownCount: unknownCount,
      localCount: localCount,
      cosingCount: cosingCount,
      cacheCount: cacheCount,
      highlights: highlights,
      formulationCautions: formulationCautions,
      uncataloged: uncataloged,
      regulatoryAlerts: regulatoryAlerts,
    );
  }

  /// Asynchronous analysis with concurrent external lookup fallback and local caching.
  /// First resolves all known ingredients locally; only unknown tokens are looked up online
  /// in parallel with strict bounded timeouts to prevent UI blocking.
  Future<IngredientAnalysisResult> analyzeAsync(String rawInput, {bool allowOnline = true}) async {
    if (rawInput.trim().isEmpty) {
      return _emptyResult();
    }

    final tokens = _tokenizeIngredients(rawInput);
    final Map<String, IngredientItem?> resolvedMap = {};
    final List<String> uncatalogedTokens = [];

    // Step 1: Instant local resolution (Cache + Local Base + CosIng)
    for (final token in tokens) {
      final normalized = _normalizeToken(token);
      if (normalized.isEmpty) continue;

      final localMatch = _dataSource.lookupSync(normalized);
      if (localMatch != null) {
        resolvedMap[token] = localMatch;
      } else {
        uncatalogedTokens.add(token);
      }
    }

    // Step 2: Bounded parallel external lookups for unknown tokens
    if (allowOnline && uncatalogedTokens.isNotEmpty) {
      try {
        final onlineLookups = uncatalogedTokens.take(6).map((token) async {
          final normalized = _normalizeToken(token);
          try {
            final match = await _dataSource.lookup(normalized).timeout(
              const Duration(seconds: 2),
              onTimeout: () => null,
            );
            return MapEntry(token, match);
          } catch (_) {
            return MapEntry(token, null);
          }
        });

        final results = await Future.wait(onlineLookups).timeout(
          const Duration(seconds: 3),
          onTimeout: () => [],
        );

        for (final entry in results) {
          if (entry.value != null) {
            resolvedMap[entry.key] = entry.value;
          }
        }
      } catch (e) {
        // External lookup skips gracefully on network/timeout/CORS errors
      }
    }

    // Step 3: Compile results in original token order
    final results = <IngredientItem>[];
    int beneficial = 0;
    int neutral = 0;
    int concerns = 0;
    int unknownCount = 0;
    int localCount = 0;
    int cosingCount = 0;
    int cacheCount = 0;

    final highlights = <String>[];
    final formulationCautions = <String>[];
    final uncataloged = <String>[];
    final regulatoryAlerts = <String>[];

    for (final token in tokens) {
      final normalized = _normalizeToken(token);
      if (normalized.isEmpty) continue;

      final item = resolvedMap[token];
      if (item != null) {
        final matchedItem = item.copyWith(matchedText: token);
        results.add(matchedItem);
        _tallyIngredient(
          matchedItem,
          token,
          onBeneficial: () => beneficial++,
          onNeutral: () => neutral++,
          onConcern: () => concerns++,
          onLocal: () => localCount++,
          onCosIng: () => cosingCount++,
          onCache: () => cacheCount++,
          highlights: highlights,
          formulationCautions: formulationCautions,
          regulatoryAlerts: regulatoryAlerts,
        );
      } else {
        unknownCount++;
        uncataloged.add(token);
        results.add(_createUnknownItem(token));
      }
    }

    return _buildResult(
      results: results,
      beneficial: beneficial,
      neutral: neutral,
      concerns: concerns,
      unknownCount: unknownCount,
      localCount: localCount,
      cosingCount: cosingCount,
      cacheCount: cacheCount,
      highlights: highlights,
      formulationCautions: formulationCautions,
      uncataloged: uncataloged,
      regulatoryAlerts: regulatoryAlerts,
    );
  }

  void _tallyIngredient(
    IngredientItem item,
    String token, {
    required void Function() onBeneficial,
    required void Function() onNeutral,
    required void Function() onConcern,
    required void Function() onLocal,
    required void Function() onCosIng,
    required void Function() onCache,
    required List<String> highlights,
    required List<String> formulationCautions,
    required List<String> regulatoryAlerts,
  }) {
    // Source stats
    if (item.dataSource.contains('CosIng')) {
      onCosIng();
    } else if (item.dataSource.contains('Cache')) {
      onCache();
    } else {
      onLocal();
    }

    // Regulatory alerts
    if (item.regulatoryStatus.contains('Annex II')) {
      regulatoryAlerts.add('${item.name} (EU Prohibited)');
    } else if (item.regulatoryStatus.contains('Annex III')) {
      if (!regulatoryAlerts.contains(item.name)) {
        regulatoryAlerts.add('${item.name} (Restricted)');
      }
    }

    // Safety category
    switch (item.category) {
      case IngredientSafetyCategory.beneficial:
        onBeneficial();
        if (highlights.length < 5 && !highlights.contains(item.name)) {
          highlights.add(item.name);
        }
        break;
      case IngredientSafetyCategory.neutral:
        onNeutral();
        break;
      case IngredientSafetyCategory.concern:
        onConcern();
        if (formulationCautions.length < 5 && !formulationCautions.contains(item.name)) {
          formulationCautions.add(item.name);
        }
        break;
      case IngredientSafetyCategory.unknown:
        break;
    }
  }

  IngredientItem _createUnknownItem(String token) {
    return IngredientItem(
      name: 'Unknown – Not in Database',
      category: IngredientSafetyCategory.unknown,
      function: 'Uncataloged Compound',
      comedogenicRating: -1,
      irritancyRating: -1,
      description: 'This ingredient was not found in our verified cosmetic INCI database or external registries. '
          'Please verify the ingredient spelling or standard INCI nomenclature.',
      benefits: const [],
      cautions: const [
        'Safety, irritancy, and comedogenic ratings cannot be determined without verified INCI data.',
      ],
      matchedText: token,
      dataSource: 'Uncataloged',
      regulatoryStatus: 'Unverified',
      isVerifiedIdentity: false,
    );
  }

  IngredientAnalysisResult _emptyResult() {
    return const IngredientAnalysisResult(
      totalIngredients: 0,
      recognizedCount: 0,
      unrecognizedCount: 0,
      beneficialCount: 0,
      neutralCount: 0,
      concernCount: 0,
      databaseCoveragePercent: 0.0,
      formulationProfile: 'No Formulation Provided',
      summaryDetails: 'Paste or type a product ingredient list to analyze its cosmetic formulation.',
      ingredients: [],
    );
  }

  IngredientAnalysisResult _buildResult({
    required List<IngredientItem> results,
    required int beneficial,
    required int neutral,
    required int concerns,
    required int unknownCount,
    required int localCount,
    required int cosingCount,
    required int cacheCount,
    required List<String> highlights,
    required List<String> formulationCautions,
    required List<String> uncataloged,
    required List<String> regulatoryAlerts,
  }) {
    final total = results.length;
    final recognized = beneficial + neutral + concerns;
    final coveragePercent = total > 0 ? (recognized / total) * 100.0 : 0.0;

    String profileHeadline;
    String details;

    if (total == 0) {
      profileHeadline = 'No Ingredients Recognized';
      details = 'Please ensure ingredients are separated by commas, semicolons, or lines.';
    } else if (regulatoryAlerts.any((a) => a.contains('Prohibited'))) {
      profileHeadline = 'Formulation Alert: Prohibited Substance';
      details = '$recognized of $total ingredients verified (${coveragePercent.toStringAsFixed(0)}% coverage). '
          'Contains substances flagged under EU Cosmetics Regulation Annex II (${regulatoryAlerts.where((a) => a.contains("Prohibited")).join(", ")}). '
          'Prohibited in compliant over-the-counter cosmetic formulations.';
    } else if (unknownCount > 0 && recognized == 0) {
      profileHeadline = 'Unverified Formulation';
      details = 'All $total entered ingredient(s) are uncataloged across local and external databases. '
          'Please verify spelling or check standard cosmetic INCI naming.';
    } else if (concerns > 0 || regulatoryAlerts.isNotEmpty) {
      profileHeadline = 'Formulation with Sensitizer / Restriction Notice';
      final alertText = regulatoryAlerts.isNotEmpty ? ' [Regulatory Notes: ${regulatoryAlerts.join(", ")}]' : '';
      details = '$recognized of $total ingredients verified (${coveragePercent.toStringAsFixed(0)}% coverage). '
          'Features active components alongside potential sensitizers or restricted ingredients (${formulationCautions.join(', ')})$alertText. '
          'Individual tolerance depends on formulation concentration and skin barrier resilience.';
    } else if (beneficial >= 3) {
      profileHeadline = 'Active-Enriched Formulation';
      details = '$recognized of $total ingredients verified (${coveragePercent.toStringAsFixed(0)}% coverage). '
          'Features a high concentration of skin-supportive actives with zero identified harsh drying agents or pore-cloggers.';
    } else {
      profileHeadline = 'Balanced Gentle Base';
      details = '$recognized of $total ingredients verified (${coveragePercent.toStringAsFixed(0)}% coverage). '
          'Well-balanced functional and conditioning base free from flagged high-irritancy surfactants or stripping alcohols.';
    }

    // Append regulatory distinction notice
    details += '\n\nRegulatory Notice: European Commission CosIng and registry presence confirms standardized INCI nomenclature and declared cosmetic functions, but does not constitute medical safety approval. Safety is concentration- and formulation-dependent.';

    return IngredientAnalysisResult(
      totalIngredients: total,
      recognizedCount: recognized,
      unrecognizedCount: unknownCount,
      beneficialCount: beneficial,
      neutralCount: neutral,
      concernCount: concerns,
      databaseCoveragePercent: coveragePercent,
      localVerifiedCount: localCount,
      cosingVerifiedCount: cosingCount,
      cachedLookupCount: cacheCount,
      formulationProfile: profileHeadline,
      summaryDetails: details,
      ingredients: results,
      keyActiveHighlights: highlights,
      formulationCautions: formulationCautions,
      uncatalogedIngredients: uncataloged,
    );
  }

  /// Tokenizes raw ingredient strings, handling commas, semicolons, bullets, and newlines.
  List<String> _tokenizeIngredients(String raw) {
    return raw
        .replaceAll('\r\n', '\n')
        .split(RegExp(r'[,;\n•·\t]+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

  /// Normalizes multi-word cosmetic names, stripping percentages, parenthetical bullets, and trailing marks.
  String _normalizeToken(String token) {
    var s = token;
    // Strip leading list numbers: "1.", "2)", "•"
    s = s.replaceAll(RegExp(r'^[0-9]+[\.\)\-]\s*'), '');
    // Strip percentage markers: "10%", "2.5% BHA", "5%"
    s = s.replaceAll(RegExp(r'\b[0-9]+(?:\.[0-9]+)?%\s*'), '');
    // Clean outer punctuation
    s = s.replaceAll(RegExp(r'^[^\w\(\)]+|[^\w\(\)]+$'), '');
    return s.trim();
  }
}
