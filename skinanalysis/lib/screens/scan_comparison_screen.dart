import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/analysis_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/api_adapter.dart';
import '../utils/constants.dart';

class ScanComparisonScreen extends StatefulWidget {
  const ScanComparisonScreen({super.key});

  @override
  State<ScanComparisonScreen> createState() => _ScanComparisonScreenState();
}

class _ScanComparisonScreenState extends State<ScanComparisonScreen> {
  List<AnalysisModel> _analyses = [];
  List<String> _analysisUuids = [];
  bool _isLoading = true;
  String? _errorMessage;

  int _beforeIndex = 1;
  int _afterIndex = 0;

  final Map<String, Uint8List?> _imageCache = {};
  final Set<String> _loadingImages = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initData();
    });
  }

  void _initData() {
    final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    if (args != null && args['scans'] is List<AnalysisModel> && (args['scans'] as List).isNotEmpty) {
      final scans = args['scans'] as List<AnalysisModel>;
      final uuids = (args['uuids'] as List<String>?) ?? [];
      setState(() {
        _analyses = scans;
        _analysisUuids = uuids;
        _isLoading = false;
        _setupDefaultSelection();
      });
      _fetchImagesForSelection();
    } else {
      _fetchHistoryFromBackend();
    }
  }

  Future<void> _fetchHistoryFromBackend() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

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
        debugPrint('Backend history fetch error in comparison: $apiErr');
        final userId = await AuthService.instance.getCurrentUserId();
        if (userId != null) {
          _analyses = await DatabaseService.instance.getAnalyses(userId);
          _analysisUuids = [];
        }
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _setupDefaultSelection();
        });
        _fetchImagesForSelection();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Unable to load scan records for comparison: $e';
        });
      }
    }
  }

  void _setupDefaultSelection() {
    if (_analyses.length >= 2) {
      // Index 0 is newest, Index 1 is previous
      _afterIndex = 0;
      _beforeIndex = 1;
    } else if (_analyses.length == 1) {
      _afterIndex = 0;
      _beforeIndex = 0;
    }
  }

  void _fetchImagesForSelection() {
    if (_analyses.isEmpty) return;
    _loadImageForIndex(_beforeIndex);
    _loadImageForIndex(_afterIndex);
  }

  Future<void> _loadImageForIndex(int index) async {
    if (index < 0 || index >= _analysisUuids.length) return;
    final uuid = _analysisUuids[index];
    if (uuid.isEmpty || _imageCache.containsKey(uuid) || _loadingImages.contains(uuid)) {
      return;
    }

    setState(() {
      _loadingImages.add(uuid);
    });

    try {
      final bytes = await ApiService.instance.getAnalysisImageBytes(uuid);
      if (mounted) {
        setState(() {
          _imageCache[uuid] = bytes;
          _loadingImages.remove(uuid);
        });
      }
    } catch (e) {
      debugPrint('Failed to load image for scan $uuid: $e');
      if (mounted) {
        setState(() {
          _imageCache[uuid] = null;
          _loadingImages.remove(uuid);
        });
      }
    }
  }

  void _swapSelections() {
    setState(() {
      final temp = _beforeIndex;
      _beforeIndex = _afterIndex;
      _afterIndex = temp;
    });
    _fetchImagesForSelection();
  }

  void _showScanPicker(bool isBefore) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isBefore ? 'Select "Before" Scan' : 'Select "After" Scan',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose a scan from your chronological history:',
                  style: TextStyle(fontSize: 13, color: AppColors.textLight),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.45,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _analyses.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.divider),
                    itemBuilder: (context, index) {
                      final scan = _analyses[index];
                      final isSelected = isBefore ? _beforeIndex == index : _afterIndex == index;
                      final isOtherSelected = isBefore ? _afterIndex == index : _beforeIndex == index;
                      final dateFormatted = DateFormat('MMM d, yyyy • h:mm a').format(scan.analysisDate);
                      final scoreColor = AnalysisModel.getScoreColor(scan.overallScore);

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        tileColor: isSelected ? AppColors.primarySubtle : Colors.transparent,
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: scoreColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              scan.overallScore.toStringAsFixed(0),
                              style: TextStyle(
                                color: scoreColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                        title: Text(
                          'Scan #${_analyses.length - index}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          dateFormatted,
                          style: const TextStyle(fontSize: 12, color: AppColors.textLight),
                        ),
                        trailing: isSelected
                            ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
                            : isOtherSelected
                                ? Text(
                                    isBefore ? 'Selected as After' : 'Selected as Before',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textLight),
                                  )
                                : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          if (isSelected) return;
                          setState(() {
                            if (isBefore) {
                              _beforeIndex = index;
                            } else {
                              _afterIndex = index;
                            }
                          });
                          _fetchImagesForSelection();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatElapsedTime(DateTime before, DateTime after) {
    // If chronological order is reversed, swap for calculation
    if (after.isBefore(before)) {
      final temp = before;
      before = after;
      after = temp;
    }
    final difference = after.difference(before);
    final days = difference.inDays;
    final hours = difference.inHours;

    if (days >= 365) {
      final years = (days / 365).floor();
      final remDays = days % 365;
      final months = (remDays / 30).floor();
      if (months > 0) {
        return '$years ${years == 1 ? "year" : "years"}, $months ${months == 1 ? "month" : "months"} apart';
      }
      return '$years ${years == 1 ? "year" : "years"} apart';
    } else if (days >= 30) {
      final months = (days / 30).floor();
      final remDays = days % 30;
      if (remDays >= 7) {
        final weeks = (remDays / 7).floor();
        return '$months ${months == 1 ? "month" : "months"}, $weeks ${weeks == 1 ? "week" : "weeks"} apart';
      }
      return '$months ${months == 1 ? "month" : "months"} apart';
    } else if (days >= 7) {
      final weeks = (days / 7).floor();
      final remDays = days % 7;
      if (remDays > 0) {
        return '$weeks ${weeks == 1 ? "week" : "weeks"}, $remDays ${remDays == 1 ? "day" : "days"} apart';
      }
      return '$weeks ${weeks == 1 ? "week" : "weeks"} apart';
    } else if (days >= 1) {
      return '$days ${days == 1 ? "day" : "days"} apart';
    } else if (hours >= 1) {
      return '$hours ${hours == 1 ? "hour" : "hours"} apart';
    } else {
      return 'Scanned on the same day';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Scan Comparison'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return _buildLoadingState();
    }

    if (_errorMessage != null) {
      return _buildErrorState();
    }

    if (_analyses.length < 2) {
      return _buildInsufficientScansState();
    }

    final beforeScan = _analyses[_beforeIndex];
    final afterScan = _analyses[_afterIndex];
    final beforeUuid = _beforeIndex < _analysisUuids.length ? _analysisUuids[_beforeIndex] : '';
    final afterUuid = _afterIndex < _analysisUuids.length ? _analysisUuids[_afterIndex] : '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 940;
        final hPad = constraints.maxWidth >= 1100 ? 32.0 : 20.0;

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSelectorHeader(),
                  const SizedBox(height: 16),
                  _buildElapsedBadge(beforeScan.analysisDate, afterScan.analysisDate),
                  const SizedBox(height: 20),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              _buildImagesSection(beforeScan, afterScan, beforeUuid, afterUuid),
                              const SizedBox(height: 20),
                              _buildOverallScoreComparison(beforeScan, afterScan),
                              const SizedBox(height: 20),
                              _buildDisclaimer(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              _buildMetricsComparison(beforeScan, afterScan),
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _buildImagesSection(beforeScan, afterScan, beforeUuid, afterUuid),
                    const SizedBox(height: 20),
                    _buildOverallScoreComparison(beforeScan, afterScan),
                    const SizedBox(height: 24),
                    _buildMetricsComparison(beforeScan, afterScan),
                    const SizedBox(height: 24),
                    _buildDisclaimer(),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Return to History'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        side: const BorderSide(color: AppColors.border, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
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
            'Preparing scan comparison...',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: AppColors.error),
            const SizedBox(height: 16),
            Text(
              _errorMessage ?? 'Something went wrong',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _fetchHistoryFromBackend,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInsufficientScansState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.primarySubtle,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.compare_rounded,
                size: 48,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Before & After Comparison',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'At least two skin analysis scans are required to compare progress and visualize changes over time.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
              },
              icon: const Icon(Icons.history_rounded, size: 18),
              label: const Text('Back to History'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectorHeader() {
    final beforeScan = _analyses[_beforeIndex];
    final afterScan = _analyses[_afterIndex];
    final beforeDateStr = DateFormat('MMM d, yyyy').format(beforeScan.analysisDate);
    final afterDateStr = DateFormat('MMM d, yyyy').format(afterScan.analysisDate);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Before Selector Button
          Expanded(
            child: InkWell(
              onTap: () => _showScanPicker(true),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Text(
                          'BEFORE',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppColors.textLight,
                          ),
                        ),
                        Spacer(),
                        Icon(Icons.arrow_drop_down_rounded, size: 18, color: AppColors.textLight),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scan #${_analyses.length - _beforeIndex}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      beforeDateStr,
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Quick Swap Button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: IconButton(
              icon: const Icon(Icons.swap_horiz_rounded, color: AppColors.primary),
              tooltip: 'Swap Before and After',
              onPressed: _swapSelections,
            ),
          ),

          // After Selector Button
          Expanded(
            child: InkWell(
              onTap: () => _showScanPicker(false),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.primarySubtle,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Text(
                          'AFTER',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppColors.primary,
                          ),
                        ),
                        Spacer(),
                        Icon(Icons.arrow_drop_down_rounded, size: 18, color: AppColors.primary),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scan #${_analyses.length - _afterIndex}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      afterDateStr,
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildElapsedBadge(DateTime beforeDate, DateTime afterDate) {
    final elapsedStr = _formatElapsedTime(beforeDate, afterDate);
    final isIdenticalScan = _beforeIndex == _afterIndex;

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isIdenticalScan ? AppColors.warningLight : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isIdenticalScan ? AppColors.warning : AppColors.border,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isIdenticalScan ? Icons.info_outline_rounded : Icons.schedule_rounded,
              size: 16,
              color: isIdenticalScan ? AppColors.warning : AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Text(
              isIdenticalScan
                  ? 'Comparing identical scan records (Select two different scans)'
                  : elapsedStr,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isIdenticalScan ? AppColors.warning : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagesSection(
    AnalysisModel beforeScan,
    AnalysisModel afterScan,
    String beforeUuid,
    String afterUuid,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 420;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildImageCard(
                label: 'BEFORE',
                labelColor: AppColors.textSecondary,
                labelBg: AppColors.surfaceSubtle,
                scan: beforeScan,
                uuid: beforeUuid,
                isNarrow: isNarrow,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildImageCard(
                label: 'AFTER',
                labelColor: AppColors.primary,
                labelBg: AppColors.primarySubtle,
                scan: afterScan,
                uuid: afterUuid,
                isNarrow: isNarrow,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildImageCard({
    required String label,
    required Color labelColor,
    required Color labelBg,
    required AnalysisModel scan,
    required String uuid,
    required bool isNarrow,
  }) {
    final dateStr = DateFormat('MMM d, yyyy').format(scan.analysisDate);
    final timeStr = DateFormat('h:mm a').format(scan.analysisDate);
    final scoreColor = AnalysisModel.getScoreColor(scan.overallScore);
    final cachedBytes = uuid.isNotEmpty ? _imageCache[uuid] : null;
    final isLoadingImage = _loadingImages.contains(uuid);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Tag & Date Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: labelBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: labelColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isNarrow ? dateStr : '$dateStr • $timeStr',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppColors.textLight),
                  ),
                ),
              ],
            ),
          ),

          // Image Viewport
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            child: Container(
              height: 190,
              color: AppColors.surfaceSubtle,
              child: _renderImageContent(cachedBytes, isLoadingImage),
            ),
          ),

          // Footer Score Pill
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Text(
                  '${scan.overallScore.toStringAsFixed(0)} / 100',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scoreColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    scan.overallLabel,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scoreColor,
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

  Widget _renderImageContent(Uint8List? bytes, bool isLoading) {
    if (isLoading) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.primary,
          ),
        ),
      );
    }

    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildImagePlaceholder(),
      );
    }

    return _buildImagePlaceholder();
  }

  Widget _buildImagePlaceholder() {
    return Container(
      color: AppColors.surfaceSubtle,
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.face_retouching_natural, size: 38, color: AppColors.primaryLight),
            SizedBox(height: 6),
            Text(
              'Photo on file',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textLight,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverallScoreComparison(AnalysisModel before, AnalysisModel after) {
    final delta = after.overallScore - before.overallScore;
    final isImproved = delta > 0.5;
    final isDeclined = delta < -0.5;

    Color deltaColor = AppColors.textSecondary;
    String statusTitle = 'Overall Score Steady';
    IconData deltaIcon = Icons.horizontal_rule_rounded;
    String deltaPrefix = '';

    if (isImproved) {
      deltaColor = AppColors.success;
      statusTitle = 'Overall Skin Health Improved';
      deltaIcon = Icons.arrow_upward_rounded;
      deltaPrefix = '+';
    } else if (isDeclined) {
      deltaColor = AppColors.error;
      statusTitle = 'Overall Skin Score Declined';
      deltaIcon = Icons.arrow_downward_rounded;
      deltaPrefix = '';
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: deltaColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(deltaIcon, color: deltaColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusTitle,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Higher scores indicate clearer, calmer, and healthier skin surface indicators.',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textLight,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: deltaColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$deltaPrefix${delta.toStringAsFixed(1)} pts',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: deltaColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Score progress trajectory
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Flexible(child: _buildTrajectoryScore('BEFORE', before.overallScore)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.arrow_forward_rounded, color: AppColors.textLight, size: 20),
                ),
                Flexible(child: _buildTrajectoryScore('AFTER', after.overallScore)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrajectoryScore(String tag, double score) {
    final color = AnalysisModel.getScoreColor(score);
    return Column(
      children: [
        Text(
          tag,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppColors.textLight,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${score.toStringAsFixed(1)} / 100',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(
          AnalysisModel.getLabel(score),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsComparison(AnalysisModel before, AnalysisModel after) {
    // 4 Key metrics from backend
    final metrics = [
      _MetricComparison(
        name: 'Acne & Blemishes',
        icon: Icons.bubble_chart_rounded,
        iconColor: AppColors.chartAcne,
        beforeScore: before.acneScore,
        afterScore: after.acneScore,
        positiveInsight: 'Fewer visible blemishes and clearer skin tone (+score).',
        negativeInsight: 'Elevated surface blemish and papule activity (-score).',
        steadyInsight: 'Blemish levels remain consistent between scans.',
      ),
      _MetricComparison(
        name: 'Facial Redness',
        icon: Icons.water_drop_rounded,
        iconColor: AppColors.chartRedness,
        beforeScore: before.rednessScore,
        afterScore: after.rednessScore,
        positiveInsight: 'Skin is calmer with reduced erythema redness (+score).',
        negativeInsight: 'Elevated redness and potential skin reactivity (-score).',
        steadyInsight: 'Redness tone remains stable and consistent.',
      ),
      _MetricComparison(
        name: 'Skin Texture',
        icon: Icons.grain_rounded,
        iconColor: AppColors.chartTexture,
        beforeScore: before.textureScore,
        afterScore: after.textureScore,
        positiveInsight: 'Smoother surface micro-relief and refined texture (+score).',
        negativeInsight: 'Rougher surface optical micro-relief detected (-score).',
        steadyInsight: 'Surface roughness index is unchanged between scans.',
      ),
      _MetricComparison(
        name: 'Dark Spots',
        icon: Icons.blur_on_rounded,
        iconColor: AppColors.chartDarkSpots,
        beforeScore: before.darkSpotsScore,
        afterScore: after.darkSpotsScore,
        positiveInsight: 'More uniform complexion with fewer dark clusters (+score).',
        negativeInsight: 'Higher hyperpigmentation contrast detected (-score).',
        steadyInsight: 'Hyperpigmentation contrast remains steady.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Condition Breakdown Comparison',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Positively oriented: A positive score change indicates visible improvement.',
          style: TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
        const SizedBox(height: 12),
        ...metrics.map((m) => _buildMetricCard(m)),
      ],
    );
  }

  Widget _buildMetricCard(_MetricComparison m) {
    final delta = m.delta;
    final isImproved = delta > 0.5;
    final isDeclined = delta < -0.5;

    Color deltaColor = AppColors.textSecondary;
    IconData deltaIcon = Icons.horizontal_rule_rounded;
    String prefix = '';

    if (isImproved) {
      deltaColor = AppColors.success;
      deltaIcon = Icons.arrow_upward_rounded;
      prefix = '+';
    } else if (isDeclined) {
      deltaColor = AppColors.error;
      deltaIcon = Icons.arrow_downward_rounded;
      prefix = '';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: m.iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(m.icon, color: m.iconColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  m.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: deltaColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(deltaIcon, size: 14, color: deltaColor),
                    const SizedBox(width: 3),
                    Text(
                      '$prefix${delta.toStringAsFixed(1)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: deltaColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Scores comparison line
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  'Before: ${m.beforeScore.toStringAsFixed(1)} (${AnalysisModel.getLabel(m.beforeScore)})',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const Icon(Icons.arrow_right_alt_rounded, size: 18, color: AppColors.textLight),
                Text(
                  'After: ${m.afterScore.toStringAsFixed(1)} (${AnalysisModel.getLabel(m.afterScore)})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AnalysisModel.getScoreColor(m.afterScore),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Dual Visual Bar Indicator
          Stack(
            children: [
              // Background track
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              // Before marker (neutral dot)
              FractionallySizedBox(
                widthFactor: (m.beforeScore / 100).clamp(0.02, 1.0),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              // After marker (colored active)
              FractionallySizedBox(
                widthFactor: (m.afterScore / 100).clamp(0.02, 1.0),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: AnalysisModel.getScoreColor(m.afterScore),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Informative Contextual Insight
          Text(
            m.insight,
            style: const TextStyle(
              fontSize: 11,
              fontStyle: FontStyle.italic,
              color: AppColors.textSecondary,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisclaimer() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: AppColors.textLight),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Visual & Cosmetic Indicators Only: Score shifts are experimental optical heuristics based on face contrast, color balance, and edge frequencies. Variations may result from camera calibration, framing, and room lighting. This is not a clinical dermatological diagnosis.',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricComparison {
  final String name;
  final IconData icon;
  final Color iconColor;
  final double beforeScore;
  final double afterScore;
  final String positiveInsight;
  final String negativeInsight;
  final String steadyInsight;

  _MetricComparison({
    required this.name,
    required this.icon,
    required this.iconColor,
    required this.beforeScore,
    required this.afterScore,
    required this.positiveInsight,
    required this.negativeInsight,
    required this.steadyInsight,
  });

  double get delta => afterScore - beforeScore;

  String get insight {
    if (delta > 0.5) return positiveInsight;
    if (delta < -0.5) return negativeInsight;
    return steadyInsight;
  }
}
