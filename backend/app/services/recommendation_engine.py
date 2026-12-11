from dataclasses import dataclass
from typing import Dict, List, Optional, Set
from app.services.skin_analyzer import ConditionMetricResult


@dataclass
class RecommendationItemResult:
    category: str             # cleanser, treatment, moisturizer, sunscreen, lifestyle
    title: str
    description: str
    contraindications: Optional[str] = None
    priority_order: int = 1


class RecommendationEngine:
    """
    Deterministic rule-based cosmetic routine generator based on experimental skin indicators,
    skin type (Oily, Dry, Combination, Sensitive, Normal), and recorded allergies.

    Disclaimer: These suggestions are general cosmetic care tips, not medical treatments
    or clinical prescriptions. Users should always patch-test new products.
    """

    def generate_recommendations(
        self,
        metrics: Dict[str, ConditionMetricResult],
        skin_type: Optional[str] = None,
        allergies: Optional[str] = None,
    ) -> List[RecommendationItemResult]:
        """
        Generates 4 to 5 tailored routine steps while strictly filtering recorded allergens.
        """
        norm_skin_type = (skin_type or "Normal").strip().title()
        allergen_set = self._parse_allergies(allergies)

        acne_score = metrics.get("acne", ConditionMetricResult("acne", 75.0, 0.25, 0.8)).score
        redness_score = metrics.get("redness", ConditionMetricResult("redness", 75.0, 0.25, 0.8)).score
        dark_spots_score = metrics.get("dark_spots", ConditionMetricResult("dark_spots", 75.0, 0.25, 0.8)).score
        texture_score = metrics.get("dryness", ConditionMetricResult("dryness", 75.0, 0.25, 0.8)).score

        recommendations: List[RecommendationItemResult] = []

        # 1. Cleanser Recommendation
        cleanser_item = self._recommend_cleanser(acne_score, norm_skin_type, allergen_set)
        recommendations.append(cleanser_item)

        # 2. Targeted Treatment Recommendation
        treatment_item = self._recommend_treatment(
            acne_score, redness_score, dark_spots_score, texture_score, norm_skin_type, allergen_set
        )
        recommendations.append(treatment_item)

        # 3. Moisturizer Recommendation
        moisturizer_item = self._recommend_moisturizer(texture_score, norm_skin_type, allergen_set)
        recommendations.append(moisturizer_item)

        # 4. Sunscreen Recommendation
        sunscreen_item = self._recommend_sunscreen(dark_spots_score, norm_skin_type, allergen_set)
        recommendations.append(sunscreen_item)

        # 5. Lifestyle & Care Habits
        lifestyle_item = self._recommend_lifestyle(acne_score, redness_score, texture_score)
        recommendations.append(lifestyle_item)

        return recommendations

    def _parse_allergies(self, allergies_str: Optional[str]) -> Set[str]:
        if not allergies_str:
            return set()
        items = allergies_str.lower().replace(";", ",").split(",")
        return {item.strip() for item in items if item.strip()}

    def _matches_any_allergen(self, ingredients: List[str], allergen_set: Set[str]) -> Optional[str]:
        for ing in ingredients:
            ing_lower = ing.lower()
            for user_allergy in allergen_set:
                if user_allergy in ing_lower or ing_lower in user_allergy:
                    return user_allergy
        return None

    def _recommend_cleanser(
        self,
        acne_score: float,
        skin_type: str,
        allergen_set: Set[str],
    ) -> RecommendationItemResult:
        # Check potential active ingredients
        is_oily_or_acne = (skin_type in ["Oily", "Combination"]) or (acne_score < 70)
        salicylic_match = self._matches_any_allergen(["salicylic acid", "bha", "benzoyl peroxide"], allergen_set)
        fragrance_match = self._matches_any_allergen(["fragrance", "parfum"], allergen_set)

        if is_oily_or_acne and not salicylic_match:
            title = "Purifying Foaming Cleanser (with Salicylic Acid 1-2%)"
            desc = (
                "Cleanse twice daily with a gentle foaming wash containing low-dose Salicylic Acid "
                "to assist with unclogging surface sebum and dead skin cells. Follow with a gentle rinse."
            )
            contra = None
        else:
            matched_reason = f"Excluded Salicylic Acid / BHA due to recorded allergy ({salicylic_match})." if salicylic_match else None
            title = "Gentle Hydrating Non-Foaming Cleanser"
            desc = (
                "Use a mild, sulfate-free cream or gel cleanser with glycerin and ceramides. "
                "Helps cleanse surface impurities without disrupting the outer skin barrier."
            )
            contra = matched_reason

        if fragrance_match:
            desc += " Ensure cleanser is fragrance-free."

        return RecommendationItemResult(
            category="cleanser",
            title=title,
            description=desc,
            contraindications=contra,
            priority_order=1,
        )

    def _recommend_treatment(
        self,
        acne_score: float,
        redness_score: float,
        dark_spots_score: float,
        texture_score: float,
        skin_type: str,
        allergen_set: Set[str],
    ) -> RecommendationItemResult:
        # Determine highest priority concern
        scores = [
            ("acne", acne_score),
            ("redness", redness_score),
            ("dark_spots", dark_spots_score),
            ("texture", texture_score),
        ]
        scores.sort(key=lambda x: x[1])
        primary_concern, lowest_score = scores[0]

        niacinamide_match = self._matches_any_allergen(["niacinamide", "vitamin b3"], allergen_set)
        vit_c_match = self._matches_any_allergen(["vitamin c", "ascorbic acid"], allergen_set)
        azelaic_match = self._matches_any_allergen(["azelaic acid"], allergen_set)
        retinol_match = self._matches_any_allergen(["retinol", "retinoid"], allergen_set)

        if primary_concern == "redness" and lowest_score < 75:
            if not azelaic_match:
                title = "Soothing Azelaic Acid 10% or Centella Asiatica Serum"
                desc = (
                    "Apply a thin layer of azelaic acid or centella asiatica (cica) extract once daily. "
                    "Aids in visibly calming surface redness and soothing skin appearance."
                )
                contra = None
            else:
                title = "Soothing Green Tea & Allantoin Serum"
                desc = "Apply an antioxidant green tea and allantoin serum to assist with calming visible irritation."
                contra = f"Excluded Azelaic Acid due to recorded allergy ({azelaic_match})."

        elif primary_concern == "dark_spots" and lowest_score < 75:
            if not vit_c_match:
                title = "Brightening Vitamin C (Ascorbic Acid / Derivative 10%)"
                desc = (
                    "Apply 3-4 drops in the morning before sunscreen. Helps support an even skin tone appearance "
                    "and protects against environmental oxidative stress."
                )
                contra = None
            elif not niacinamide_match:
                title = "Niacinamide 5% & Alpha Arbutin 2% Serum"
                desc = "Apply in the morning and evening to help address visible post-inflammatory marks and uneven tone."
                contra = f"Substituted Vitamin C due to recorded allergy ({vit_c_match})."
            else:
                title = "Licorice Root & Tranexamic Acid Topical Serum"
                desc = "Helps support visible tone balance gently without Vitamin C or Niacinamide."
                contra = "Substituted multiple actives due to recorded allergy preferences."

        elif primary_concern == "acne" and lowest_score < 75:
            if not niacinamide_match:
                title = "Balancing Niacinamide 5-10% + Zinc PCA 1% Serum"
                desc = (
                    "Apply after cleansing to help balance visible surface shine and reduce "
                    "the appearance of congested pores. Patch-test before full facial use."
                )
                contra = None
            else:
                title = "Zinc PCA & Tea Tree Leaf Extract Gel"
                desc = "Lightweight gel targeting congested areas. Patch-test a small area first."
                contra = f"Excluded Niacinamide due to recorded allergy ({niacinamide_match})."

        else:
            # Baseline maintenance
            if not niacinamide_match:
                title = "Barrier Support Serum with Niacinamide & Peptides"
                desc = "Supports general skin resilience, elasticity appearance, and smooth texture."
                contra = None
            else:
                title = "Hyaluronic Acid & Multi-Peptide Hydration Drops"
                desc = "Lightweight multi-molecular hydration drops for daily moisture support."
                contra = f"Excluded Niacinamide due to recorded allergy ({niacinamide_match})."

        return RecommendationItemResult(
            category="treatment",
            title=title,
            description=desc,
            contraindications=contra,
            priority_order=2,
        )

    def _recommend_moisturizer(
        self,
        texture_score: float,
        skin_type: str,
        allergen_set: Set[str],
    ) -> RecommendationItemResult:
        fragrance_match = self._matches_any_allergen(["fragrance", "parfum", "essential oil"], allergen_set)

        if skin_type in ["Dry", "Sensitive"] or texture_score < 65:
            title = "Ceramide Barrier Restoration Cream"
            desc = (
                "Rich, fragrance-free cream containing ceramides NP/AP, fatty acids, and glycerin. "
                "Apply morning and night to replenish the appearance of smooth surface skin texture."
            )
        elif skin_type in ["Oily"]:
            title = "Oil-Free Lightweight Hydrating Gel-Cream"
            desc = (
                "Non-comedogenic water-gel formulation with hyaluronic acid and betaine. "
                "Hydrates without leaving a heavy or greasy surface film."
            )
        else:
            title = "Balanced Daily Daily Emulsion with Squalane"
            desc = "Lightweight lotion offering balanced surface hydration for combination skin."

        contra = "Formulated fragrance-free due to user sensitivity/allergy preference." if fragrance_match else None

        return RecommendationItemResult(
            category="moisturizer",
            title=title,
            description=desc,
            contraindications=contra,
            priority_order=3,
        )

    def _recommend_sunscreen(
        self,
        dark_spots_score: float,
        skin_type: str,
        allergen_set: Set[str],
    ) -> RecommendationItemResult:
        chemical_match = self._matches_any_allergen(
            ["avobenzone", "oxybenzone", "octinoxate", "chemical sunscreen"], allergen_set
        )

        if chemical_match or skin_type == "Sensitive":
            title = "Mineral / Physical Sunscreen (Zinc Oxide / Titanium Dioxide SPF 50+)"
            desc = (
                "Broad-spectrum mineral sunscreen that reflects UVA and UVB rays physically. "
                "Gentle on sensitive skin. Reapply every 2 hours during continuous sun exposure."
            )
            contra = f"Excluded chemical UV filters due to recorded allergy ({chemical_match})." if chemical_match else None
        else:
            title = "Broad-Spectrum Daily Sunscreen Fluid SPF 50+ / PA++++"
            desc = (
                "Lightweight, non-greasy daily sunscreen fluid. Essential for preventing darkening "
                "of visible pigmentation marks and defending against premature UV aging."
            )
            contra = None

        return RecommendationItemResult(
            category="sunscreen",
            title=title,
            description=desc,
            contraindications=contra,
            priority_order=4,
        )

    def _recommend_lifestyle(
        self,
        acne_score: float,
        redness_score: float,
        texture_score: float,
    ) -> RecommendationItemResult:
        tips = [
            "Maintain adequate daily hydration by drinking water consistently throughout the day.",
            "Wash or change your pillowcase every 3-4 days to minimize surface debris transfer.",
            "Avoid picking, rubbing, or squeezing visible blemishes to reduce irritation marks.",
            "Always patch-test new cosmetic products on your inner forearm before applying to the full face.",
        ]
        if redness_score < 70:
            tips.append("Rinse face with lukewarm water rather than hot water to prevent triggering flushed skin.")

        return RecommendationItemResult(
            category="lifestyle",
            title="Daily Cosmetic Hygiene & Skin Habits",
            description=" • " + "\n • ".join(tips),
            contraindications=None,
            priority_order=5,
        )


recommendation_engine = RecommendationEngine()

