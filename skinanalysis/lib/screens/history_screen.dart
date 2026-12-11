import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/analysis_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/api_adapter.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import '../widgets/analysis_chart.dart';

class HistoryScreen extends StatefulWidget {
  final bool isActive;
  @visibleForTesting
  final List<AnalysisModel>? initialAnalysesOverride;

  const HistoryScreen({
    super.key,
    this.isActive = false,
    this.initialAnalysesOverride,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<AnalysisModel> _analyses = [];
  List<String> _analysisUuids = [];
  bool _isLoading = true;
  final Map<String, Uint8List?> _thumbnailCache = {};
  final Set<String> _loadingThumbnailUuids = {};

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _loadHistory();
    }
  }

  Future<void> _loadThumbnail(String uuid) async {
    if (uuid.isEmpty || _thumbnailCache.containsKey(uuid) || _loadingThumbnailUuids.contains(uuid)) {
      return;
    }
    _loadingThumbnailUuids.add(uuid);
    try {
      final bytes = await ApiService.instance.getAnalysisImageBytes(uuid);
      if (mounted) {
        setState(() {
          _thumbnailCache[uuid] = bytes;
          _loadingThumbnailUuids.remove(uuid);
        });
      }
    } catch (e) {
      debugPrint('Error loading thumbnail for $uuid: $e');
      if (mounted) {
        setState(() {
          _thumbnailCache[uuid] = null;
          _loadingThumbnailUuids.remove(uuid);
        });
      }
    }
  }

  Future<void> _loadHistory() async {
    if (widget.initialAnalysesOverride != null) {
      if (mounted) {
        setState(() {
          _analyses = List<AnalysisModel>.from(widget.initialAnalysesOverride!);
          _analysisUuids = [];
          _isLoading = false;
        });
      }
      return;
    }
    setState(() => _isLoading = true);
    try {
      try {
        final historyData = await ApiService.instance.getHistory(limit: 50);
        final rawItems = (historyData['items'] as List?) ?? [];
        final models = <AnalysisModel>[];
        final uuids = <String>[];
        for (final item in rawItems) {
          if (item is Map<String, dynamic>) {
            models.add(ApiAdapter.historyItemToAnalysisModel(item));
            uuids.add((item['id'] ?? '').toString());
          }
        }
        _analyses = models;
        _analysisUuids = uuids;
      } catch (apiErr) {
        debugPrint('Backend history fetch error: $apiErr');
        final userId = await AuthService.instance.getCurrentUserId();
        if (userId != null) {
          _analyses = await DatabaseService.instance.getAnalyses(userId);
          _analysisUuids = [];
        }
      }
    } catch (e) {
      debugPrint('Error loading history: $e');
    }
    if (mounted) setState(() => _isLoading = false);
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
                  final isWide = constraints.maxWidth >= 880;
                  final hPad = constraints.maxWidth >= 1100 ? 32.0 : 20.0;

                  return RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _loadHistory,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1600),
                        child: _analyses.isEmpty
                            ? _buildEmptyState()
                            : _buildHistoryList(
                                isWide: isWide,
                                hPad: hPad,
                                contentWidth: constraints.maxWidth.clamp(0.0, 1600.0),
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
            width: 56,
            height: 56,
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
            'Retrieving scan records...',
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

  Widget _buildHistoryList({
    required bool isWide,
    required double hPad,
    required double contentWidth,
  }) {
    final headerSection = SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'SKIN JOURNAL ARCHIVE',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'History',
                style: AppTheme.editorialHeadline(fontSize: 27),
              ),
              const SizedBox(height: 3),
              Text(
                '${_analyses.length} analysis reports',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          if (_analyses.length >= 2)
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pushNamed(
                  context,
                  '/scan-comparison',
                  arguments: {
                    'scans': _analyses,
                    'uuids': _analysisUuids,
                  },
                );
              },
              icon: const Icon(Icons.compare_rounded, size: 18),
              label: const Text('Compare'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
        ],
      ),
    );

    final compareBanner = InkWell(
      onTap: () {
        Navigator.pushNamed(
          context,
          '/scan-comparison',
          arguments: {
            'scans': _analyses,
            'uuids': _analysisUuids,
          },
        );
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        constraints: isWide ? const BoxConstraints(minHeight: 220) : null,
        padding: EdgeInsets.symmetric(
          horizontal: isWide ? 20 : 16,
          vertical: isWide ? 20 : 14,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: AppColors.softShadow,
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: isWide
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: AppColors.primarySubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.compare_rounded,
                          color: AppColors.primary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Before & After Comparison',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Compare any two scans side-by-side with metric deltas across all four skin indicators.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                  const Row(
                    children: [
                      Text(
                        'Compare Scans',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primarySubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.compare_rounded, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Before & After Comparison',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Compare any two scans side-by-side with metric deltas',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.primary, size: 20),
                ],
              ),
      ),
    );

    if (isWide) {
      final colCount = contentWidth >= 1080 ? 3 : 2;
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            headerSection,
            const SizedBox(height: 22),
            if (_analyses.length > 1) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Visual Comparison',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        compareBanner,
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 7,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Score Trend',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        ScoreTrendChart(
                          analyses: _analyses.length > 7
                              ? _analyses.sublist(0, 7)
                              : _analyses,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Saved Analysis Reports',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${_analyses.length} ${_analyses.length == 1 ? 'scan' : 'scans'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < _analyses.length; i += colCount)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int c = 0; c < colCount; c++) ...[
                      if (c > 0) const SizedBox(width: 14),
                      Expanded(
                        child: i + c < _analyses.length
                            ? _buildHistoryCard(_analyses[i + c], i + c)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 20),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                headerSection,
                const SizedBox(height: 16),
                if (_analyses.length >= 2) ...[
                  compareBanner,
                  const SizedBox(height: 20),
                ],
                if (_analyses.length > 1) ...[
                  Text('Score Trend',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  ScoreTrendChart(
                    analyses: _analyses.length > 7
                        ? _analyses.sublist(0, 7)
                        : _analyses,
                  ),
                  const SizedBox(height: 20),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final analysis = _analyses[index];
                return _buildHistoryCard(analysis, index);
              },
              childCount: _analyses.length,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _buildHistoryCard(AnalysisModel analysis, int index) {
    final color = AnalysisModel.getScoreColor(analysis.overallScore);
    final dateStr =
        DateFormat('MMM d, yyyy • h:mm a').format(analysis.analysisDate);
    final uuid = index < _analysisUuids.length ? _analysisUuids[index] : '';

    return GestureDetector(
      onTap: () async {
        if (uuid.isNotEmpty) {
          try {
            final fullDetail = await ApiService.instance.getAnalysisById(uuid);
            if (!mounted) return;
            // Use cached bytes if loaded, or fetch asynchronously
            Uint8List? cachedBytes = _thumbnailCache[uuid];
            if (cachedBytes == null && !_thumbnailCache.containsKey(uuid)) {
              cachedBytes = await ApiService.instance.getAnalysisImageBytes(uuid);
            }
            final modelMap = ApiAdapter.responseToModelMap(
              fullDetail,
              imageBytes: cachedBytes,
            );
            modelMap['analysis_id'] = uuid;
            Navigator.pushNamed(
              context,
              '/analysis-report',
              arguments: modelMap,
            );
            return;
          } catch (_) {}
        }
        if (!mounted) return;
        Navigator.pushNamed(
          context,
          '/analysis-report',
          arguments: analysis.toMap(),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // Thumbnail
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: _buildThumbnail(uuid, analysis.imagePath),
            ),
            const SizedBox(width: 14),
            // Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Scan #${_analyses.length - index}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dateStr,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${analysis.overallScore.toStringAsFixed(0)} / 100',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          analysis.overallLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textLight,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnail(String uuid, String path) {
    if (uuid.isNotEmpty) {
      if (_thumbnailCache.containsKey(uuid)) {
        final bytes = _thumbnailCache[uuid];
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            width: 64,
            height: 64,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _thumbnailPlaceholder(),
          );
        }
        return _thumbnailPlaceholder();
      }

      if (!_loadingThumbnailUuids.contains(uuid)) {
        _loadThumbnail(uuid);
      }

      return _thumbnailLoading();
    }

    // ── Native fallback for local file ──
    if (!kIsWeb && path.isNotEmpty) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          return Image.file(
            file,
            width: 64,
            height: 64,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _thumbnailPlaceholder(),
          );
        }
      } catch (_) {}
    }

    return _thumbnailPlaceholder();
  }

  Widget _thumbnailLoading() {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _thumbnailPlaceholder() {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Center(
        child: Icon(Icons.face_retouching_natural, size: 28, color: AppColors.primaryLight),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      color: AppColors.primarySubtle,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      size: 38,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'No Scan History Yet',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Complete a facial scan to track score progress, condition changes, and personalized routines over time.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
