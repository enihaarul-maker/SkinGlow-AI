import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/analysis_model.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/api_adapter.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import '../widgets/analysis_chart.dart';
import '../widgets/metric_pill.dart';
import '../widgets/premium_card.dart';
import '../widgets/skin_score_card.dart';

class DashboardScreen extends StatefulWidget {
  final bool isActive;
  final ValueChanged<int>? onNavigateTab;

  const DashboardScreen({
    super.key,
    this.isActive = false,
    this.onNavigateTab,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _routineSectionKey = GlobalKey();

  UserModel? _user;
  ProfileModel? _profile;
  AnalysisModel? _latestAnalysis;
  String _latestAnalysisUuid = '';
  Uint8List? _latestImageBytes;
  bool _isLoadingImage = false;
  List<AnalysisModel> _recentAnalyses = [];
  int _totalScans = 0;
  bool _isLoading = true;

  // Interactive AM/PM Skincare Routine Checklist state
  bool _isMorningSelected = true;
  Set<int> _completedAmSteps = {};
  Set<int> _completedPmSteps = {};

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
      value: 1.0,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );

    // Default to AM or PM based on current time of day
    final currentHour = DateTime.now().hour;
    _isMorningSelected = currentHour >= 5 && currentHour < 17;

    _loadData();
    _loadChecklistState();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _loadData();
      _loadChecklistState();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  String get _todayChecklistKeyPrefix {
    final todayStr = DateFormat('yyyyMMdd').format(DateTime.now());
    return 'skincare_checklist_$todayStr';
  }

  Future<void> _loadChecklistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final amList = prefs.getStringList('${_todayChecklistKeyPrefix}_am') ?? [];
      final pmList = prefs.getStringList('${_todayChecklistKeyPrefix}_pm') ?? [];
      if (mounted) {
        setState(() {
          _completedAmSteps = amList.map(int.parse).toSet();
          _completedPmSteps = pmList.map(int.parse).toSet();
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleStep(int index, bool isAm) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (isAm) {
        if (_completedAmSteps.contains(index)) {
          _completedAmSteps.remove(index);
        } else {
          _completedAmSteps.add(index);
        }
        prefs.setStringList(
          '${_todayChecklistKeyPrefix}_am',
          _completedAmSteps.map((i) => i.toString()).toList(),
        );
      } else {
        if (_completedPmSteps.contains(index)) {
          _completedPmSteps.remove(index);
        } else {
          _completedPmSteps.add(index);
        }
        prefs.setStringList(
          '${_todayChecklistKeyPrefix}_pm',
          _completedPmSteps.map((i) => i.toString()).toList(),
        );
      }
    });
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      _user = await AuthService.instance.getCurrentUserFromBackend();
      if (_user == null && mounted) {
        Navigator.pushReplacementNamed(context, '/login');
        return;
      }

      // Fetch user profile from backend for personalized skin type badge
      try {
        final profileJson = await ApiService.instance.getProfile();
        if (profileJson != null) {
          _profile = ProfileModel(
            id: 0,
            userId: 0,
            age: (profileJson['age'] as num).toInt(),
            gender: (profileJson['gender'] as String?) ?? 'Other',
            height: ((profileJson['height_cm'] ?? 170.0) as num).toDouble(),
            weight: ((profileJson['weight_kg'] ?? 65.0) as num).toDouble(),
            skinType: (profileJson['skin_type'] as String?) ?? 'Normal',
            allergies: profileJson['allergies'] as String?,
          );
        }
      } catch (_) {}

      // Fetch scan history and latest analysis from FastAPI backend
      List<dynamic> rawHistoryItems = [];
      try {
        final historyJson = await ApiService.instance.getHistory(limit: 10);
        rawHistoryItems = (historyJson['items'] as List?) ?? [];
        _recentAnalyses = rawHistoryItems
            .map((item) => ApiAdapter.historyItemToAnalysisModel(
                  item as Map<String, dynamic>,
                ))
            .toList();
        _totalScans = (historyJson['total'] as int?) ?? _recentAnalyses.length;
      } catch (histErr) {
        debugPrint('Backend history fetch error on dashboard: $histErr');
      }

      // Try fetching rich latest analysis details
      try {
        final latestJson = await ApiService.instance.getLatestAnalysis();
        if (latestJson != null) {
          _latestAnalysis = ApiAdapter.responseToAnalysisModel(latestJson);
          _latestAnalysisUuid = (latestJson['id'] ?? '').toString();
        }
      } catch (latestErr) {
        debugPrint('Backend latest analysis fetch error on dashboard: $latestErr');
      }

      // Robust fallback: If getLatestAnalysis returned null or threw, but history has scans,
      // use the most recent scan from history as the latest analysis!
      if (_latestAnalysis == null && _recentAnalyses.isNotEmpty) {
        _latestAnalysis = _recentAnalyses.first;
        if (rawHistoryItems.isNotEmpty && rawHistoryItems.first is Map) {
          _latestAnalysisUuid = (rawHistoryItems.first['id'] ?? '').toString();
        }
      }

      // If we have an analysis UUID, fetch image bytes
      if (_latestAnalysisUuid.isNotEmpty) {
        _fetchLatestImage(_latestAnalysisUuid);
      } else {
        _latestImageBytes = null;
      }

      // Offline SQLite fallback if backend returned nothing
      if (_latestAnalysis == null && _user != null && _user!.id != null && _user!.id! > 0) {
        try {
          _latestAnalysis =
              await DatabaseService.instance.getLatestAnalysis(_user!.id!);
          _recentAnalyses =
              await DatabaseService.instance.getLastNAnalyses(_user!.id!, 7);
          _totalScans =
              await DatabaseService.instance.getAnalysisCount(_user!.id!);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('Error loading dashboard: $e');
    }
    if (mounted) {
      setState(() => _isLoading = false);
      _fadeController.value = 1.0;
    }
  }

  Future<void> _fetchLatestImage(String uuid) async {
    if (uuid.isEmpty) return;
    setState(() => _isLoadingImage = true);
    try {
      final bytes = await ApiService.instance.getAnalysisImageBytes(uuid);
      if (mounted) {
        setState(() {
          _latestImageBytes = bytes;
          _isLoadingImage = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading scan preview image: $e');
      if (mounted) setState(() => _isLoadingImage = false);
    }
  }

  void _navigateToLatestReport() {
    if (_latestAnalysis == null) return;
    final map = _latestAnalysis!.toMap();
    if (_latestImageBytes != null) {
      map['image_bytes'] = _latestImageBytes;
    }
    if (_latestAnalysisUuid.isNotEmpty) {
      map['analysis_id'] = _latestAnalysisUuid;
    }
    Navigator.pushNamed(
      context,
      '/analysis-report',
      arguments: map,
    );
  }

  void _scrollToRoutine() {
    final ctx = _routineSectionKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? _buildLoadingState()
            : LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 860;
                  final hPad = constraints.maxWidth >= 1100 ? 32.0 : 20.0;

                  return RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _loadData,
                    child: FadeTransition(
                      opacity: _fadeAnimation,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1600),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildWelcomeHeader(),
                                const SizedBox(height: 18),
                                _buildQuickActions(),
                                const SizedBox(height: 24),
                                if (isWide && _latestAnalysis != null) ...[
                                  if (_recentAnalyses.length > 1) ...[
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          flex: 6,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              _buildHeroScoreCard(_latestAnalysis!),
                                              const SizedBox(height: 22),
                                              _buildSkinConcernSummary(_latestAnalysis!),
                                              const SizedBox(height: 20),
                                              _buildMedicalDisclaimerBanner(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 24),
                                        Expanded(
                                          flex: 6,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              _buildLatestScanPreview(_latestAnalysis!),
                                              const SizedBox(height: 22),
                                              KeyedSubtree(
                                                key: _routineSectionKey,
                                                child: _buildDailyRoutineSection(),
                                              ),
                                              const SizedBox(height: 22),
                                              _buildIngredientCheckerBanner(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 24),
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          flex: 6,
                                          child: _buildSkinProgressSection(),
                                        ),
                                        const SizedBox(width: 24),
                                        Expanded(
                                          flex: 6,
                                          child: _buildConditionBalanceSection(),
                                        ),
                                      ],
                                    ),
                                  ] else
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          flex: 6,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              _buildHeroScoreCard(_latestAnalysis!),
                                              const SizedBox(height: 22),
                                              _buildSkinConcernSummary(_latestAnalysis!),
                                              const SizedBox(height: 22),
                                              _buildProgressOverview(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 24),
                                        Expanded(
                                          flex: 6,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              _buildLatestScanPreview(_latestAnalysis!),
                                              const SizedBox(height: 22),
                                              KeyedSubtree(
                                                key: _routineSectionKey,
                                                child: _buildDailyRoutineSection(),
                                              ),
                                              const SizedBox(height: 22),
                                              _buildIngredientCheckerBanner(),
                                              const SizedBox(height: 20),
                                              _buildMedicalDisclaimerBanner(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                ]
                                else if (isWide) ...[
                                  _buildEmptyState(),
                                  const SizedBox(height: 24),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 6,
                                        child: KeyedSubtree(
                                          key: _routineSectionKey,
                                          child: _buildDailyRoutineSection(),
                                        ),
                                      ),
                                      const SizedBox(width: 24),
                                      Expanded(
                                        flex: 6,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            _buildIngredientCheckerBanner(),
                                            const SizedBox(height: 20),
                                            _buildMedicalDisclaimerBanner(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ]
                                else ...[
                                  if (_latestAnalysis != null) ...[
                                    _buildHeroScoreCard(_latestAnalysis!),
                                    const SizedBox(height: 22),
                                    _buildSkinConcernSummary(_latestAnalysis!),
                                    const SizedBox(height: 22),
                                    _buildLatestScanPreview(_latestAnalysis!),
                                    const SizedBox(height: 22),
                                    _buildProgressOverview(),
                                    const SizedBox(height: 24),
                                  ] else ...[
                                    _buildEmptyState(),
                                    const SizedBox(height: 24),
                                  ],
                                  KeyedSubtree(
                                    key: _routineSectionKey,
                                    child: _buildDailyRoutineSection(),
                                  ),
                                  const SizedBox(height: 24),
                                  _buildIngredientCheckerBanner(),
                                  const SizedBox(height: 20),
                                  _buildMedicalDisclaimerBanner(),
                                ],
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: AppColors.primarySubtle,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Synchronizing skin health data...',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 1. PERSONALISED WELCOME SECTION
  // ===========================================================================
  Widget _buildWelcomeHeader() {
    final now = DateTime.now();
    final dateStr = DateFormat('EEEE, MMM d').format(now).toUpperCase();
    final greeting = _getGreeting();
    final skinType = _profile?.skinType ?? 'Normal';
    final rawName = _user?.name.trim() ?? '';
    final firstName = rawName.isNotEmpty ? rawName.split(' ').first : 'Skincare Seeker';
    final initial = rawName.isNotEmpty ? rawName[0].toUpperCase() : 'S';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dateStr,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: AppColors.textLight,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$greeting, $firstName',
                style: AppTheme.editorialHeadline(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MetricPill(
                    icon: Icons.spa_rounded,
                    label: '$skinType Skin',
                    color: AppColors.primary,
                    backgroundColor: AppColors.accent,
                    size: MetricPillSize.small,
                  ),
                  if (_profile?.age != null && _profile!.age > 0)
                    MetricPill(
                      label: '${_profile!.age} yrs',
                      color: AppColors.textSecondary,
                      backgroundColor: AppColors.surfaceSubtle,
                      size: MetricPillSize.small,
                    ),
                ],
              ),
            ],
          ),
        ),
        // Clickable Profile Avatar
        Tooltip(
          message: 'View Profile',
          child: InkWell(
            onTap: () => widget.onNavigateTab?.call(3),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(18),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.floatingShadow,
                    blurRadius: 14,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 2. QUICK ACTIONS (Scan Skin, History, Routine, Ingredients)
  // ===========================================================================
  Widget _buildQuickActions() {
    return Row(
      children: [
        // Action 1: Scan Skin
        Expanded(
          child: _buildQuickActionCard(
            icon: Icons.camera_alt_rounded,
            title: 'Scan Skin',
            subtitle: 'AI Analysis',
            accentColor: AppColors.primary,
            iconBg: AppColors.primarySubtle,
            isPrimaryHighlight: true,
            onTap: () => widget.onNavigateTab?.call(1),
          ),
        ),
        const SizedBox(width: 8),

        // Action 2: History
        Expanded(
          child: _buildQuickActionCard(
            icon: Icons.auto_graph_rounded,
            title: 'History',
            subtitle: '$_totalScans logs',
            accentColor: AppColors.sky,
            iconBg: AppColors.skyLight,
            isPrimaryHighlight: false,
            onTap: () => widget.onNavigateTab?.call(2),
          ),
        ),
        const SizedBox(width: 8),

        // Action 3: Skin Routine
        Expanded(
          child: _buildQuickActionCard(
            icon: _isMorningSelected ? Icons.wb_sunny_rounded : Icons.nightlight_round,
            title: 'Routine',
            subtitle: _isMorningSelected ? 'AM Steps' : 'PM Steps',
            accentColor: _isMorningSelected ? AppColors.warning : AppColors.indigo,
            iconBg: _isMorningSelected ? AppColors.warningLight : AppColors.indigoLight,
            isPrimaryHighlight: false,
            onTap: _scrollToRoutine,
          ),
        ),
        const SizedBox(width: 8),

        // Action 4: Ingredient Checker
        Expanded(
          child: _buildQuickActionCard(
            icon: Icons.biotech_rounded,
            title: 'Ingredients',
            subtitle: 'Safety Check',
            accentColor: AppColors.emerald,
            iconBg: AppColors.emeraldLight,
            isPrimaryHighlight: false,
            onTap: () => Navigator.pushNamed(context, '/ingredient-checker'),
          ),
        ),
      ],
    );
  }

  Widget _buildIngredientCheckerBanner() {
    return PremiumCard(
      padding: const EdgeInsets.all(18),
      onTap: () => Navigator.pushNamed(context, '/ingredient-checker'),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: AppColors.lavenderGlowGradient,
              borderRadius: BorderRadius.circular(AppRadii.md),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Icon(
              Icons.biotech_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    const Text(
                      'Smart Ingredient Checker',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    MetricPill(
                      label: 'New',
                      color: AppColors.primary,
                      size: MetricPillSize.small,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                const Text(
                  'Paste any cosmetic formula to analyze safety, irritants, and comedogenic ratings.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            size: 14,
            color: AppColors.primary,
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accentColor,
    required Color iconBg,
    required bool isPrimaryHighlight,
    required VoidCallback onTap,
  }) {
    return PremiumCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      onTap: onTap,
      backgroundColor: isPrimaryHighlight ? Colors.white : Colors.white,
      border: Border.all(
        color: isPrimaryHighlight
            ? AppColors.primary.withValues(alpha: 0.25)
            : AppColors.borderLight,
        width: isPrimaryHighlight ? 1.4 : 1,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.1,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textLight,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 3. OVERALL SKIN SCORE (Actual backend data)
  // ===========================================================================
  Widget _buildHeroScoreCard(AnalysisModel a) {
    final score = a.overallScore;
    final label = AnalysisModel.getLabel(score);
    final confidencePct = (a.confidenceScore * 100).toStringAsFixed(0);

    return PremiumCard.gradient(
      padding: const EdgeInsets.all(22),
      gradient: AppColors.heroGradient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Badge & CV Confidence
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.3),
                    width: 0.8,
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome, color: Colors.white, size: 13),
                    SizedBox(width: 4),
                    Text(
                      'AI Skin Health Index',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: Text(
                  '$confidencePct% CV Confidence',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Main Score Row: Radial Gauge & Insights
          Row(
            children: [
              // Radial Gauge
              SizedBox(
                width: 90,
                height: 90,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 90,
                      height: 90,
                      child: CircularProgressIndicator(
                        value: (score / 100).clamp(0.0, 1.0),
                        strokeWidth: 8,
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                        color: Colors.white,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          score.toStringAsFixed(0),
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '/100',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),

              // Description and motivation
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _getMotivation(score),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.88),
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (a.comparisonNotes != null && a.comparisonNotes!.isNotEmpty)
                      Row(
                        children: [
                          Icon(
                            Icons.trending_up_rounded,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              a.comparisonNotes!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontStyle: FontStyle.italic,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Bottom Bar inside Hero Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.history_rounded, size: 15, color: Colors.white70),
                    const SizedBox(width: 6),
                    Text(
                      'Total Scans: $_totalScans',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: _navigateToLatestReport,
                  child: const Row(
                    children: [
                      Text(
                        'Full Report',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 14, color: Colors.white),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 4. SKIN CONCERN SUMMARY
  // ===========================================================================
  Widget _buildSkinConcernSummary(AnalysisModel a) {
    // Determine the concern needing the highest priority care (lowest score)
    final concerns = [
      {'name': 'Acne & Blemishes', 'score': a.acneScore, 'icon': Icons.circle_outlined},
      {'name': 'Facial Redness', 'score': a.rednessScore, 'icon': Icons.wb_sunny_outlined},
      {'name': 'Surface Texture', 'score': a.drynessScore, 'icon': Icons.texture_rounded},
      {'name': 'Dark Spots', 'score': a.darkSpotsScore, 'icon': Icons.blur_on_rounded},
    ];

    concerns.sort((x, y) => (x['score'] as double).compareTo(y['score'] as double));
    final priorityConcern = concerns.first;
    final priorityScore = priorityConcern['score'] as double;
    final priorityName = priorityConcern['name'] as String;

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionTitle(
                'Skin Concern Summary',
                subtitle: 'Clarity scores (25–95) • Higher = clearer skin',
              ),
              MetricPill(
                icon: Icons.analytics_outlined,
                label: '4 Metrics',
                color: AppColors.primary,
                size: MetricPillSize.small,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Priority Attention Highlight Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AnalysisModel.getScoreColor(priorityScore).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(
                color: AnalysisModel.getScoreColor(priorityScore).withValues(alpha: 0.22),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.priority_high_rounded,
                  color: AnalysisModel.getScoreColor(priorityScore),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                      children: [
                        const TextSpan(
                          text: 'Primary Focus Area: ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: '$priorityName (${priorityScore.toStringAsFixed(0)}/100) — ${_getConcernStatusText(priorityScore)}',
                          style: TextStyle(
                            color: AnalysisModel.getScoreColor(priorityScore),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4-Score Grid using SkinScoreCard
          _buildScoreGrid(a),
          const SizedBox(height: 10),

          // User allergies note if recorded in profile
          if (_profile?.allergies != null && _profile!.allergies!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.shield_outlined, size: 14, color: AppColors.textLight),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Recorded sensitivities: ${_profile!.allergies}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          _buildTextureDisclaimer(),
        ],
      ),
    );
  }

  String _getConcernStatusText(double score) {
    if (score >= 80) return 'Optimal clarity & balance';
    if (score >= 60) return 'Mild variation, well managed';
    if (score >= 40) return 'Attention suggested in daily routine';
    return 'Targeted care recommended';
  }

  // ===========================================================================
  // 5. LATEST SCAN PREVIEW (Actual Scan Photo Retrieval)
  // ===========================================================================
  Widget _buildLatestScanPreview(AnalysisModel a) {
    final dateStr = DateFormat('MMM d, yyyy • h:mm a').format(a.analysisDate);
    final scoreColor = AnalysisModel.getScoreColor(a.overallScore);

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionTitle(
                'Latest Scan Preview',
                subtitle: dateStr,
              ),
              MetricPill.score(
                label: 'Score',
                value: '${a.overallScore.toStringAsFixed(0)}/100',
                color: scoreColor,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Scan Photo + Details Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Photo Thumbnail Container
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: AppColors.surfaceLavender,
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                  border: Border.all(color: AppColors.borderLight, width: 1.2),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.softShadow,
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                  child: _buildScanThumbnail(),
                ),
              ),
              const SizedBox(width: 16),

              // Metric Chips & Quick Insights
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Condition Clarity Scores (Higher = Clearer)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        MetricPill(
                          label: 'Acne: ${a.acneScore.toStringAsFixed(0)}',
                          color: AppColors.chartAcne,
                          size: MetricPillSize.small,
                        ),
                        MetricPill(
                          label: 'Redness: ${a.rednessScore.toStringAsFixed(0)}',
                          color: AppColors.chartRedness,
                          size: MetricPillSize.small,
                        ),
                        MetricPill(
                          label: 'Texture: ${a.drynessScore.toStringAsFixed(0)}',
                          color: AppColors.chartTexture,
                          size: MetricPillSize.small,
                        ),
                        MetricPill(
                          label: 'Spots: ${a.darkSpotsScore.toStringAsFixed(0)}',
                          color: AppColors.chartDarkSpots,
                          size: MetricPillSize.small,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, size: 14, color: AppColors.success),
                        const SizedBox(width: 4),
                        Text(
                          'Quality: ${a.qualityStatus}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Action Button: View Full Analysis & Recommendations
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _navigateToLatestReport,
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('View Full Analysis & Routine Recommendations'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primaryLight, width: 1.2),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanThumbnail() {
    if (_isLoadingImage) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.primary,
          ),
        ),
      );
    }

    if (_latestImageBytes != null && _latestImageBytes!.isNotEmpty) {
      return Image.memory(
        _latestImageBytes!,
        fit: BoxFit.cover,
        width: 90,
        height: 90,
        errorBuilder: (_, __, ___) => _buildFallbackThumbnail(),
      );
    }

    return _buildFallbackThumbnail();
  }

  Widget _buildFallbackThumbnail() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.face_retouching_natural_rounded,
            color: AppColors.primary.withValues(alpha: 0.6),
            size: 32,
          ),
          const SizedBox(height: 2),
          const Text(
            'Facial Scan',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: AppColors.textLight,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 6. SKIN PROGRESS OVERVIEW
  // ===========================================================================
  Widget _buildSkinProgressSection() {
    final hasMultipleScans = _recentAnalyses.length > 1;
    double? scoreDelta;
    if (hasMultipleScans) {
      scoreDelta = _recentAnalyses[0].overallScore - _recentAnalyses[1].overallScore;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildSectionTitle(
              'Skin Progress Overview',
              subtitle: hasMultipleScans
                  ? 'Trajectory across your recent ${_recentAnalyses.length} scans'
                  : 'Establish routine consistency for comparative trends',
            ),
            if (scoreDelta != null)
              MetricPill(
                icon: scoreDelta >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                label: scoreDelta >= 0
                    ? '+${scoreDelta.toStringAsFixed(1)} pts'
                    : '${scoreDelta.toStringAsFixed(1)} pts',
                color: scoreDelta >= 0 ? AppColors.success : AppColors.error,
                backgroundColor: scoreDelta >= 0 ? AppColors.successLight : AppColors.errorLight,
                size: MetricPillSize.small,
              ),
          ],
        ),
        const SizedBox(height: 12),
        ScoreTrendChart(analyses: _recentAnalyses),
      ],
    );
  }

  Widget _buildConditionBalanceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          'Condition Balance',
          subtitle: 'Relative breakdown for latest scan',
        ),
        const SizedBox(height: 12),
        ConditionBarChart(analysis: _latestAnalysis!),
      ],
    );
  }

  Widget _buildProgressOverview() {
    final hasMultipleScans = _recentAnalyses.length > 1;

    if (hasMultipleScans) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSkinProgressSection(),
          const SizedBox(height: 18),
          _buildConditionBalanceSection(),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildSectionTitle(
              'Skin Progress Overview',
              subtitle: 'Establish routine consistency for comparative trends',
            ),
          ],
        ),
        const SizedBox(height: 12),
        PremiumCard.subtle(
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Baseline Established',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Take follow-up scans over time to unlock progress graphs and comparison metrics.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // INTERACTIVE AM/PM DAILY SKINCARE ROUTINE CHECKLIST
  // ===========================================================================
  Widget _buildDailyRoutineSection() {
    final isAm = _isMorningSelected;
    final completedSteps = isAm ? _completedAmSteps : _completedPmSteps;
    const totalSteps = 4;
    final progress = (completedSteps.length / totalSteps).clamp(0.0, 1.0);

    final steps = isAm
        ? [
            {
              'title': '1. Gentle Cleanser',
              'desc': 'Low-pH purifying wash to clear overnight sebum without barrier disruption.',
              'icon': Icons.water_drop_outlined,
            },
            {
              'title': '2. Targeted Antioxidant Serum',
              'desc': 'Niacinamide 5% or Vitamin C to defend against environmental stress.',
              'icon': Icons.science_outlined,
            },
            {
              'title': '3. Barrier Hydrating Moisturizer',
              'desc': 'Ceramides and hyaluronic acid to replenish skin moisture balance.',
              'icon': Icons.spa_outlined,
            },
            {
              'title': '4. Broad-Spectrum Sunscreen (SPF 50+)',
              'desc': 'Crucial defense against UV hyperpigmentation and photo-damage.',
              'icon': Icons.wb_sunny_outlined,
            },
          ]
        : [
            {
              'title': '1. Deep Evening Cleanse',
              'desc': 'Thoroughly dissolve daily sunscreen, particulate grime, and oil.',
              'icon': Icons.cleaning_services_outlined,
            },
            {
              'title': '2. Active Cellular Treatment',
              'desc': 'Azelaic Acid / gentle exfoliating serum to calm and balance tone.',
              'icon': Icons.healing_outlined,
            },
            {
              'title': '3. Lipid Barrier Night Cream',
              'desc': 'Rich ceramide-complex cream supporting overnight skin repair.',
              'icon': Icons.bedtime_outlined,
            },
            {
              'title': '4. Rest & Hydration Protocol',
              'desc': 'Maintain adequate hydration and sleep on a clean silk/cotton pillow.',
              'icon': Icons.nightlight_outlined,
            },
          ];

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title & Routine Toggle
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Daily Skincare Routine',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${completedSteps.length} of $totalSteps steps completed today',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textLight,
                      ),
                    ),
                  ],
                ),

                // AM / PM Toggle Pill
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: AppColors.border, width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildRoutineTogglePill(
                        label: 'AM',
                        icon: Icons.wb_sunny_rounded,
                        isActive: isAm,
                        activeColor: AppColors.warning,
                        onTap: () => setState(() => _isMorningSelected = true),
                      ),
                      _buildRoutineTogglePill(
                        label: 'PM',
                        icon: Icons.nightlight_round,
                        isActive: !isAm,
                        activeColor: AppColors.indigo,
                        onTap: () => setState(() => _isMorningSelected = false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.xs),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: AppColors.surfaceVariant,
              color: isAm ? AppColors.warning : AppColors.indigo,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 14),

          // Steps Checklist
          ...List.generate(steps.length, (index) {
            final step = steps[index];
            final isCompleted = completedSteps.contains(index);

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => _toggleStep(index, isAm),
                borderRadius: BorderRadius.circular(AppRadii.md),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? AppColors.successLight.withValues(alpha: 0.35)
                        : AppColors.surfaceSubtle.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(
                      color: isCompleted
                          ? AppColors.success.withValues(alpha: 0.3)
                          : AppColors.borderLight,
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCompleted ? AppColors.success : Colors.white,
                          border: Border.all(
                            color: isCompleted ? AppColors.success : AppColors.border,
                            width: 1.5,
                          ),
                        ),
                        child: isCompleted
                            ? const Icon(Icons.check, size: 15, color: Colors.white)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              step['title'] as String,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isCompleted
                                    ? AppColors.textSecondary
                                    : AppColors.textPrimary,
                                decoration:
                                    isCompleted ? TextDecoration.lineThrough : null,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              step['desc'] as String,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textLight,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        step['icon'] as IconData,
                        size: 18,
                        color: isCompleted ? AppColors.success : AppColors.textLight,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),

          // Celebratory Banner when all steps done
          if (completedSteps.length == totalSteps)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.successLight,
                borderRadius: BorderRadius.circular(AppRadii.md),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_rounded, size: 18, color: AppColors.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAm
                          ? '✨ All morning protection steps logged! Great job.'
                          : '🌙 Evening repair protocol complete! Sleep well.',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.success,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRoutineTogglePill({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isActive ? activeColor : AppColors.textLight,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? AppColors.textPrimary : AppColors.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // SCORE GRID
  // ===========================================================================
  Widget _buildScoreGrid(AnalysisModel a) {
    final cards = [
      SkinScoreCard(
        title: 'Acne',
        score: a.acneScore,
        icon: Icons.circle_outlined,
      ),
      SkinScoreCard(
        title: 'Redness',
        score: a.rednessScore,
        icon: Icons.wb_sunny_outlined,
      ),
      SkinScoreCard(
        title: 'Texture',
        score: a.drynessScore,
        icon: Icons.texture,
      ),
      SkinScoreCard(
        title: 'Dark Spots',
        score: a.darkSpotsScore,
        icon: Icons.blur_on,
      ),
    ];

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 12),
              Expanded(child: cards[1]),
            ],
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 12),
              Expanded(child: cards[3]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTextureDisclaimer() {
    return const Text(
      'Note: Texture score is an experimental cosmetic surface roughness indicator '
      'and does not measure biological stratum corneum hydration.',
      style: TextStyle(
        color: AppColors.textLight,
        fontSize: 11,
        fontStyle: FontStyle.italic,
        height: 1.35,
      ),
    );
  }

  // ===========================================================================
  // EMPTY STATE
  // ===========================================================================
  Widget _buildEmptyState() {
    return PremiumCard(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(AppRadii.card),
            ),
            child: const Icon(
              Icons.camera_alt_rounded,
              size: 34,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'No Skin Analysis Yet',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Take your first face photo to establish a baseline score and receive customized routine guidance.',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () => widget.onNavigateTab?.call(1),
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Start First Skin Scan'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.md),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // DISCLAIMER & HELPERS
  // ===========================================================================
  Widget _buildMedicalDisclaimerBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningLight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.2)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppColors.warning, size: 18),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Educational cosmetic indicators only. These experimental computer-vision '
              'metrics do not provide medical diagnosis. Please consult a licensed dermatologist '
              'for clinical skin concerns.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, {String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textLight,
            ),
          ),
        ],
      ],
    );
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _getMotivation(double score) {
    if (score >= 80) return '✨ Your skin barrier is in optimal condition! Continue your consistent protection routine.';
    if (score >= 65) return '👍 Balanced profile. Maintain daily hydration and active defense to elevate clarity.';
    if (score >= 50) return '🌱 Mild irritation detected. Focus on soothing barrier repair and sun protection.';
    return '💧 Elevated surface sensitivity. Follow gentle hydrating care and avoid harsh physical exfoliants.';
  }
}
