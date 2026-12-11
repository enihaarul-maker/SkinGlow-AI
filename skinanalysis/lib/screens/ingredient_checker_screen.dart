import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ingredient_model.dart';
import '../services/external_lookup_service.dart';
import '../services/inci_asset_database.dart';
import '../services/ingredient_service.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import '../widgets/custom_button.dart';
import '../widgets/metric_pill.dart';
import '../widgets/premium_card.dart';

class IngredientCheckerScreen extends StatefulWidget {
  const IngredientCheckerScreen({super.key});

  @override
  State<IngredientCheckerScreen> createState() => _IngredientCheckerScreenState();
}

class _IngredientCheckerScreenState extends State<IngredientCheckerScreen> {
  final TextEditingController _controller = TextEditingController();
  IngredientAnalysisResult? _analysisResult;
  bool _isAnalyzing = false;
  String _selectedFilter = 'all'; // 'all', 'beneficial', 'neutral', 'concern', 'unknown'

  final List<Map<String, String>> _sampleProducts = [
    {
      'label': 'Minimalist 10% Niacinamide',
      'ingredients':
          'Water/Aqua, Niacinamide, Butylene Glycol, Zinc PCA, Centella Asiatica Extract, Glycerin, Hydroxyethylcellulose, Phenoxyethanol, Ethylhexylglycerin',
    },
    {
      'label': 'CeraVe Moisturizing Cream',
      'ingredients':
          'Water, Glycerin, Cetearyl Alcohol, Caprylic/Capric Triglyceride, Cetyl Alcohol, Ceramide NP, Ceramide AP, Ceramide EOP, Phytosphingosine, Cholesterol, Hyaluronic Acid, Petrolatum, Dimethicone, Phenoxyethanol, Ethylhexylglycerin',
    },
    {
      'label': 'La Roche-Posay Anthelios SPF',
      'ingredients':
          'Water, Alcohol Denat, Diisopropyl Sebacate, Silica, Avobenzone, Octocrylene, Titanium Dioxide, Dimethicone, Glycerin, Tocopherol',
    },
    {
      'label': 'Cetaphil Gentle Cleanser',
      'ingredients':
          'Water, Cetyl Alcohol, Propylene Glycol, Sodium Lauryl Sulfate, Stearyl Alcohol, Methylparaben, Propylparaben',
    },
  ];

  @override
  void initState() {
    super.initState();
    _configureExternalServices();
  }

  void _configureExternalServices() {
    IngredientCacheService.instance.configureStorage(
      reader: (key) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          return prefs.getString(key);
        } catch (_) {
          return null;
        }
      },
      writer: (key, val) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, val);
        } catch (_) {}
      },
    );

    IngredientService.instance.configureExternalHttp((uri) async {
      try {
        final res = await http.get(uri, headers: {
          'Accept': 'application/json',
        }).timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          return json.decode(res.body) as Map<String, dynamic>;
        }
        return null;
      } catch (_) {
        return null;
      }
    });

    // Wire Flutter's rootBundle as the asset loader for the INCI asset database
    InciAssetDatabase.instance.configureLoader(
      (path) => rootBundle.loadString(path),
    );

    // Pre-warm the bundled INCI asset database (500+ ingredients) in background
    IngredientService.instance.preloadAssetDatabase();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _runAnalysis() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter or paste an ingredient list to analyze.'),
          backgroundColor: AppColors.primary,
        ),
      );
      return;
    }

    setState(() => _isAnalyzing = true);

    try {
      // Step 1: Instant local and cached analysis
      // Renders recognized ingredients, counts, coverage, and formulation assessment immediately
      final initialResult = IngredientService.instance.analyze(text);
      if (mounted) {
        setState(() {
          _analysisResult = initialResult;
          _selectedFilter = 'all';
        });
      }

      // Step 2: If uncataloged ingredients exist, attempt asynchronous enrichment
      if (initialResult.unrecognizedCount > 0) {
        try {
          final enrichedResult = await IngredientService.instance
              .analyzeAsync(text, allowOnline: true)
              .timeout(const Duration(seconds: 3));

          if (mounted && enrichedResult.recognizedCount > initialResult.recognizedCount) {
            setState(() {
              _analysisResult = enrichedResult;
            });
          }
        } catch (enrichErr) {
          debugPrint('External lookup enrichment skipped: $enrichErr');
          // Available local results are already displayed
        }
      }
    } catch (e) {
      debugPrint('Ingredient analysis error: $e');
      if (mounted && _analysisResult == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to analyze formulation. Please verify the entered text.'),
            backgroundColor: AppColors.rose,
          ),
        );
      }
    } finally {
      // Step 3: Guaranteed loading state reset on success, failure, or timeout
      if (mounted) {
        setState(() => _isAnalyzing = false);
      }
    }
  }

  void _loadSample(String sampleText) {
    _controller.text = sampleText;
    _runAnalysis();
  }

  void _clearInput() {
    _controller.clear();
    setState(() {
      _analysisResult = null;
      _isAnalyzing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: AppColors.border)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Universal Ingredient Checker',
              style: AppTheme.editorialHeadline(fontSize: 20),
            ),
            const Text(
              'Brand-Agnostic Formulation Analysis',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.textLight,
              ),
            ),
          ],
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_rounded, color: AppColors.textLight, size: 22),
              tooltip: 'Clear input',
              onPressed: _clearInput,
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 920;
                  final hasResults = !_isAnalyzing &&
                      _analysisResult != null &&
                      _analysisResult!.totalIngredients > 0;

                  if (isWide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildInputCard(),
                                  const SizedBox(height: 18),
                                  _buildSamplePills(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              flex: 7,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (_isAnalyzing)
                                    _buildLoadingState()
                                  else if (hasResults) ...[
                                    _buildOverviewSummaryCard(_analysisResult!),
                                    const SizedBox(height: 12),
                                    _buildCosIngNoticeCard(),
                                  ] else if (_analysisResult != null)
                                    _buildEmptyAnalysisState()
                                  else
                                    _buildPreAnalysisGuide(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildDisclaimer(),
                        if (hasResults) ...[
                          const SizedBox(height: 24),
                          _buildFilterTabs(_analysisResult!),
                          const SizedBox(height: 16),
                          _buildIngredientList(_analysisResult!),
                          const SizedBox(height: 24),
                        ] else
                          const SizedBox(height: 20),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Input Section Card
                      _buildInputCard(),
                      const SizedBox(height: 18),

                      // 2. Multi-Brand Sample Quick Buttons
                      _buildSamplePills(),
                      const SizedBox(height: 22),

                      // 3. Results Section
                      if (_isAnalyzing)
                        _buildLoadingState()
                      else if (hasResults) ...[
                        _buildOverviewSummaryCard(_analysisResult!),
                        const SizedBox(height: 12),
                        _buildCosIngNoticeCard(),
                        const SizedBox(height: 16),
                        _buildFilterTabs(_analysisResult!),
                        const SizedBox(height: 16),
                        _buildIngredientList(_analysisResult!),
                        const SizedBox(height: 24),
                      ] else if (_analysisResult != null)
                        _buildEmptyAnalysisState(),

                      // Educational Scientific Disclaimer
                      _buildDisclaimer(),
                      const SizedBox(height: 20),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreAnalysisGuide() {
    const steps = [
      (
        icon: Icons.science_outlined,
        title: 'INCI Ingredient Parsing',
        subtitle: 'Splits copied label lists cleanly, normalizing synonyms and concentrations.',
      ),
      (
        icon: Icons.verified_outlined,
        title: 'Profile & Tolerance Alignment',
        subtitle: 'Highlights beneficial actives and potential irritants for your skin context.',
      ),
      (
        icon: Icons.public_outlined,
        title: 'EU CosIng Reference Lookup',
        subtitle: 'Cross-references unrecognized ingredients against public cosmetic dictionaries.',
      ),
    ];

    return PremiumCard(
      padding: const EdgeInsets.all(24),
      border: Border.all(color: AppColors.border),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLavender,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.lavenderLight),
                ),
                child: const Icon(
                  Icons.biotech_outlined,
                  color: AppColors.lavender,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'How Formulation Evaluation Works',
                  style: AppTheme.editorialHeadline(fontSize: 19),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Paste any full INCI list on the left or pick a reference formulation preset to review individual ingredient roles.',
            style: TextStyle(
              fontSize: 13.5,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          ...steps.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(s.icon, size: 18, color: AppColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.subtitle,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputCard() {
    return PremiumCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.science_rounded, size: 20, color: AppColors.primary),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Paste Product Ingredients',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                MetricPill(
                  icon: Icons.public_rounded,
                  label: 'Universal INCI',
                  color: AppColors.primary,
                  size: MetricPillSize.small,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.borderLight, width: 1),
            ),
            child: TextField(
              controller: _controller,
              maxLines: 5,
              minLines: 3,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
              decoration: const InputDecoration(
                hintText:
                    'Paste ingredients from ANY skincare brand (face wash, moisturizer, sunscreen, serum, toner)...\n(e.g. Water, Niacinamide, Glycerin, Ceramide NP, Hyaluronic Acid, Fragrance...)',
                hintStyle: TextStyle(fontSize: 12.5, color: AppColors.textLight, height: 1.4),
                contentPadding: EdgeInsets.all(14),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          CustomButton(
            text: 'Analyze Product Formulation',
            icon: Icons.auto_awesome_rounded,
            isLoading: _isAnalyzing,
            onPressed: _runAnalysis,
          ),
        ],
      ),
    );
  }

  Widget _buildSamplePills() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Test Across Brand Formulations:',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _sampleProducts.map((sample) {
            return InkWell(
              onTap: () => _loadSample(sample['ingredients']!),
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.borderLight),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.softShadow,
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.flash_on_rounded, size: 13, color: AppColors.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        sample['label']!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildOverviewSummaryCard(IngredientAnalysisResult r) {
    Color badgeColor;
    if (r.concernCount > 0) {
      badgeColor = AppColors.rose;
    } else if (r.beneficialCount >= 3) {
      badgeColor = AppColors.success;
    } else {
      badgeColor = AppColors.sky;
    }

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Circular Database Coverage Gauge
              SizedBox(
                width: 76,
                height: 76,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 76,
                      height: 76,
                      child: CircularProgressIndicator(
                        value: (r.databaseCoveragePercent / 100).clamp(0.0, 1.0),
                        strokeWidth: 7,
                        backgroundColor: AppColors.primarySubtle,
                        color: AppColors.primary,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${r.databaseCoveragePercent.toInt()}%',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Coverage',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textLight,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Headline & Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            r.formulationProfile,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        MetricPill(
                          label: '${r.totalIngredients} INCI',
                          color: badgeColor,
                          size: MetricPillSize.small,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      r.summaryDetails,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Database Recognition Metrics
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              MetricPill(
                icon: Icons.check_circle_rounded,
                label: '${r.recognizedCount} Recognized',
                color: AppColors.success,
                size: MetricPillSize.small,
              ),
              MetricPill(
                icon: r.unrecognizedCount > 0 ? Icons.help_outline_rounded : Icons.verified_rounded,
                label: '${r.unrecognizedCount} Unrecognized',
                color: r.unrecognizedCount > 0 ? AppColors.warning : AppColors.textLight,
                size: MetricPillSize.small,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Count Breakdown Pills
          Row(
            children: [
              Expanded(
                child: _buildSummaryPill(
                  label: 'Beneficial',
                  count: r.beneficialCount,
                  color: AppColors.success,
                  bg: AppColors.successLight,
                  icon: Icons.check_circle_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSummaryPill(
                  label: 'Neutral Base',
                  count: r.neutralCount,
                  color: AppColors.sky,
                  bg: AppColors.skyLight,
                  icon: Icons.layers_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSummaryPill(
                  label: 'Concerns',
                  count: r.concernCount,
                  color: r.concernCount > 0 ? AppColors.rose : AppColors.textLight,
                  bg: r.concernCount > 0 ? AppColors.roseLight : AppColors.surfaceSubtle,
                  icon: Icons.warning_rounded,
                ),
              ),
              if (r.unrecognizedCount > 0) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSummaryPill(
                    label: 'Unknown',
                    count: r.unrecognizedCount,
                    color: AppColors.warning,
                    bg: AppColors.warningLight,
                    icon: Icons.help_outline_rounded,
                  ),
                ),
              ],
            ],
          ),

          // Multi-Source Data Origin Breakdown
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceAround,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  _buildSourceMetric('Curated Base', r.localVerifiedCount, Icons.verified_rounded, AppColors.primary),
                  _buildSourceMetric('EU CosIng', r.cosingVerifiedCount, Icons.policy_rounded, AppColors.accent),
                  if (r.cachedLookupCount > 0)
                    _buildSourceMetric('Cached/Online', r.cachedLookupCount, Icons.cloud_done_rounded, AppColors.sky),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceMetric(String label, int count, IconData icon, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 10.5, color: AppColors.textLight, fontWeight: FontWeight.w500),
        ),
        Text(
          '$count',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
        ),
      ],
    );
  }

  Widget _buildCosIngNoticeCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primarySubtle.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.6)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.policy_rounded, size: 16, color: AppColors.primary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Regulatory Notice: European Commission CosIng listing verifies official INCI nomenclature and declared cosmetic functions. CosIng listing does not constitute safety endorsement or medical approval; individual safety depends on formulation concentration and skin barrier tolerance.',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryPill({
    required String label,
    required int count,
    required Color color,
    required Color bg,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs(IngredientAnalysisResult r) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _buildFilterChip('all', 'All (${r.totalIngredients})'),
        _buildFilterChip('beneficial', 'Beneficial (${r.beneficialCount})', color: AppColors.success),
        _buildFilterChip('neutral', 'Neutral (${r.neutralCount})', color: AppColors.sky),
        _buildFilterChip('concern', 'Concerns (${r.concernCount})', color: AppColors.rose),
        if (r.unrecognizedCount > 0)
          _buildFilterChip('unknown', 'Unknown (${r.unrecognizedCount})', color: AppColors.warning),
      ],
    );
  }

  Widget _buildFilterChip(String filterKey, String label, {Color? color}) {
    final isSelected = _selectedFilter == filterKey;
    final activeColor = color ?? AppColors.primary;

    return InkWell(
      onTap: () => setState(() => _selectedFilter = filterKey),
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(
            color: isSelected ? activeColor : AppColors.borderLight,
            width: 1.2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildIngredientList(IngredientAnalysisResult r) {
    final filtered = r.ingredients.where((item) {
      if (_selectedFilter == 'all') return true;
      if (_selectedFilter == 'beneficial') return item.category == IngredientSafetyCategory.beneficial;
      if (_selectedFilter == 'neutral') return item.category == IngredientSafetyCategory.neutral;
      if (_selectedFilter == 'concern') return item.category == IngredientSafetyCategory.concern;
      if (_selectedFilter == 'unknown') return item.category == IngredientSafetyCategory.unknown;
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No ingredients in the selected category.',
            style: const TextStyle(fontSize: 13, color: AppColors.textLight),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 540;

        if (!useTwoColumns) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < filtered.length; i++) ...[
                _buildIngredientCard(filtered[i]),
                if (i + 1 < filtered.length) const SizedBox(height: 10),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (int i = 0; i < filtered.length; i += 2) {
          final leftItem = filtered[i];
          final rightItem = i + 1 < filtered.length ? filtered[i + 1] : null;
          rows.add(
            Padding(
              padding: EdgeInsets.only(bottom: i + 2 < filtered.length ? 12 : 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildIngredientCard(leftItem)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: rightItem != null
                        ? _buildIngredientCard(rightItem)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        );
      },
    );
  }

  Widget _buildIngredientCard(IngredientItem item) {
    Color badgeColor;
    String categoryLabel;
    IconData categoryIcon;

    switch (item.category) {
      case IngredientSafetyCategory.beneficial:
        badgeColor = AppColors.success;
        categoryLabel = 'Beneficial Active';
        categoryIcon = Icons.verified_rounded;
        break;
      case IngredientSafetyCategory.neutral:
        badgeColor = AppColors.sky;
        categoryLabel = 'Neutral Base';
        categoryIcon = Icons.layers_rounded;
        break;
      case IngredientSafetyCategory.concern:
        badgeColor = AppColors.rose;
        categoryLabel = 'Potential Concern';
        categoryIcon = Icons.warning_amber_rounded;
        break;
      case IngredientSafetyCategory.unknown:
        badgeColor = AppColors.warning;
        categoryLabel = 'Unknown';
        categoryIcon = Icons.help_outline_rounded;
        break;
    }

    return PremiumCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Name + Category Pill
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.category == IngredientSafetyCategory.unknown
                          ? (item.matchedText.isNotEmpty
                              ? item.matchedText
                              : (item.name.contains('Not in Database') ? 'Unknown' : item.name))
                          : item.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: item.category == IngredientSafetyCategory.unknown
                            ? AppColors.warning
                            : AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (item.category != IngredientSafetyCategory.unknown &&
                        item.matchedText.isNotEmpty &&
                        item.matchedText.toLowerCase() != item.name.toLowerCase()) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Entered: "${item.matchedText}"',
                        style: const TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: AppColors.textLight,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MetricPill(
                icon: categoryIcon,
                label: categoryLabel,
                color: badgeColor,
                size: MetricPillSize.small,
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Function badge & ratings
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: item.category == IngredientSafetyCategory.unknown
                      ? AppColors.warningLight.withValues(alpha: 0.6)
                      : AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: Text(
                  item.function,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: item.category == IngredientSafetyCategory.unknown
                        ? AppColors.warning
                        : AppColors.textSecondary,
                  ),
                ),
              ),
              if (item.category == IngredientSafetyCategory.unknown)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: const Text(
                    'Safety Data: Unrated',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textLight,
                    ),
                  ),
                )
              else if (item.comedogenicRating >= 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: item.comedogenicRating >= 3 ? AppColors.warningLight : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Text(
                    'Comedogenic: ${item.comedogenicRating}/5',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: item.comedogenicRating >= 3 ? AppColors.warning : AppColors.textLight,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Source & Regulatory Status Pills
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              // Source Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: item.dataSource.contains('CosIng')
                      ? AppColors.primarySubtle
                      : item.dataSource.contains('PubChem')
                          ? AppColors.skyLight
                          : item.category == IngredientSafetyCategory.unknown
                              ? AppColors.surfaceSubtle
                              : AppColors.primaryLight.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.dataSource.contains('CosIng')
                          ? Icons.verified_user_rounded
                          : item.dataSource.contains('PubChem')
                              ? Icons.biotech_rounded
                              : Icons.dns_rounded,
                      size: 11,
                      color: item.dataSource.contains('CosIng')
                          ? AppColors.primary
                          : item.dataSource.contains('PubChem')
                              ? AppColors.sky
                              : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 3.5),
                    Flexible(
                      child: Text(
                        item.dataSource,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: item.dataSource.contains('CosIng')
                              ? AppColors.primary
                              : item.dataSource.contains('PubChem')
                                  ? AppColors.sky
                                  : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Regulatory Status Pill
              if (item.regulatoryStatus.isNotEmpty && item.regulatoryStatus != 'Unverified')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: item.regulatoryStatus.contains('Annex II')
                        ? AppColors.roseLight
                        : item.regulatoryStatus.contains('Annex III')
                            ? AppColors.warningLight
                            : item.regulatoryStatus.contains('Annex V')
                                ? AppColors.skyLight
                                : item.regulatoryStatus.contains('Annex VI')
                                    ? AppColors.primarySubtle
                                    : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.regulatoryStatus.contains('Annex II')
                            ? Icons.dangerous_rounded
                            : item.regulatoryStatus.contains('Annex III')
                                ? Icons.shield_outlined
                                : Icons.policy_rounded,
                        size: 11,
                        color: item.regulatoryStatus.contains('Annex II')
                            ? AppColors.rose
                            : item.regulatoryStatus.contains('Annex III')
                                ? AppColors.warning
                                : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 3.5),
                      Flexible(
                        child: Text(
                          item.regulatoryStatus,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: item.regulatoryStatus.contains('Annex II')
                                ? AppColors.rose
                                : item.regulatoryStatus.contains('Annex III')
                                    ? AppColors.warning
                                    : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // CAS Number if available
              if (item.casNumber != null && item.casNumber!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Text(
                    'CAS: ${item.casNumber}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textLight,
                    ),
                  ),
                ),
            ],
          ),
          if (item.category == IngredientSafetyCategory.unknown) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.warningLight.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppRadii.sm),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.spellcheck_rounded, size: 16, color: AppColors.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Please verify the spelling or standard INCI name of "${item.matchedText}". Generic benefits and safety classifications are withheld for uncataloged ingredients.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),

          // Description
          Text(
            item.description,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),

          // Benefits
          if (item.benefits.isNotEmpty) ...[
            const SizedBox(height: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: item.benefits.map((b) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check_circle_outline, size: 13, color: AppColors.success),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          b,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textPrimary,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],

          // Cautions
          if (item.cautions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: item.cautions.map((c) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          c,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                            fontStyle: FontStyle.italic,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: AppColors.primarySubtle,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
              ),
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Parsing cosmetic ingredients...',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyAnalysisState() {
    return PremiumCard(
      padding: const EdgeInsets.all(28),
      child: const Center(
        child: Column(
          children: [
            Icon(Icons.search_off_rounded, size: 40, color: AppColors.textLight),
            SizedBox(height: 12),
            Text(
              'No Ingredients Recognized',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            SizedBox(height: 4),
            Text(
              'Ensure ingredients are separated by commas, semicolons, or lines.',
              style: TextStyle(fontSize: 12, color: AppColors.textLight),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisclaimer() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.2)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, color: AppColors.warning, size: 17),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Educational cosmetic formulation analysis only. Results do not constitute clinical '
              'allergy diagnosis or medical advice. Cosmetic tolerance depends on ingredient concentration, '
              'formulation pH, delivery vehicle, and individual skin barrier health. Always patch test new active formulas.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
