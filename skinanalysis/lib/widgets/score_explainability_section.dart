import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/analysis_model.dart';
import '../utils/constants.dart';

class ScoreExplainabilitySection extends StatefulWidget {
  final AnalysisModel analysis;
  final Uint8List? imageBytes;

  const ScoreExplainabilitySection({
    super.key,
    required this.analysis,
    this.imageBytes,
  });

  @override
  State<ScoreExplainabilitySection> createState() =>
      _ScoreExplainabilitySectionState();
}

class _ScoreExplainabilitySectionState
    extends State<ScoreExplainabilitySection> {
  bool _isExpanded = false;
  String _selectedOverlay = 'face_roi';
  Size? _decodedImageSize;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  Map<String, dynamic>? get _expl => widget.analysis.explanation;

  @override
  void initState() {
    super.initState();
    _probeImageBytes(widget.imageBytes);
  }

  @override
  void didUpdateWidget(covariant ScoreExplainabilitySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageBytes != widget.imageBytes) {
      _decodedImageSize = null;
      _probeImageBytes(widget.imageBytes);
    }
  }

  @override
  void dispose() {
    _disposeImageStream();
    super.dispose();
  }

  void _disposeImageStream() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _probeImageBytes(Uint8List? bytes) {
    _disposeImageStream();
    if (bytes == null || bytes.isEmpty) return;
    try {
      final stream = MemoryImage(bytes).resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          final size = Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          );
          if (mounted && size.width > 0 && size.height > 0 && _decodedImageSize != size) {
            setState(() => _decodedImageSize = size);
          }
        },
        onError: (_, _) {},
      );
      stream.addListener(listener);
      _imageStream = stream;
      _imageStreamListener = listener;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final expl = _expl;
    final isLegacy = expl == null || (expl['is_legacy_fallback'] == true);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isExpanded
              ? AppColors.primaryLight.withValues(alpha: 0.6)
              : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Expandable Header Trigger
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.analytics_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'How is this score calculated?',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isLegacy
                              ? 'Weighted formula & summary (partial record)'
                              : 'Formula weights, optical features & region inspection',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.primarySubtle,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _isExpanded ? 'Hide' : 'Inspect',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          _isExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_isExpanded) ...[
            const Divider(height: 1, color: AppColors.divider),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Overall Score Breakdown
                  _buildOverallBreakdownCard(expl),
                  const SizedBox(height: 16),

                  // 2. Genuine Visual Explainability (only if bytes & real telemetry exist)
                  if (widget.imageBytes != null &&
                      widget.imageBytes!.isNotEmpty &&
                      expl != null &&
                      expl['is_legacy_fallback'] != true) ...[
                    _buildVisualOverlaySection(expl),
                    const SizedBox(height: 16),
                  ],

                  // 3. Per-Metric Explanation Cards
                  _subHeader(
                    Icons.tune_rounded,
                    'Metric-by-Metric Breakdown',
                  ),
                  const SizedBox(height: 10),
                  ..._buildMetricCards(expl),
                  const SizedBox(height: 16),

                  // 4. Image Quality & Face Detection Info
                  _buildQualityAndFaceCard(expl),
                  const SizedBox(height: 16),

                  // 5. Limitations & Uncertainty
                  _buildLimitationsCard(expl),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _subHeader(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppColors.primary),
        const SizedBox(width: 7),
        Text(
          title,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildOverallBreakdownCard(Map<String, dynamic>? expl) {
    final a = widget.analysis;
    final overallMap = expl?['overall'] as Map<String, dynamic>?;
    final formula = (overallMap?['formula'] as String?) ??
        '0.30 × Acne + 0.25 × Redness + 0.25 × Dark Spots + 0.20 × Texture';
    final methodNote = (overallMap?['methodology_note'] as String?) ??
        'Weighted composite of the four normalized skin indicators (each scored 25.0–95.0 from optical severity).';

    final contributions = (overallMap?['contributions'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        [
          {
            'display_name': 'Acne',
            'weight': 0.30,
            'score': a.acneScore,
            'weighted_contribution': double.parse((0.30 * a.acneScore).toStringAsFixed(2)),
          },
          {
            'display_name': 'Redness',
            'weight': 0.25,
            'score': a.rednessScore,
            'weighted_contribution': double.parse((0.25 * a.rednessScore).toStringAsFixed(2)),
          },
          {
            'display_name': 'Dark Spots',
            'weight': 0.25,
            'score': a.darkSpotsScore,
            'weighted_contribution': double.parse((0.25 * a.darkSpotsScore).toStringAsFixed(2)),
          },
          {
            'display_name': 'Texture',
            'weight': 0.20,
            'score': a.drynessScore,
            'weighted_contribution': double.parse((0.20 * a.drynessScore).toStringAsFixed(2)),
          },
        ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primaryLighter.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _subHeader(Icons.calculate_outlined, 'Overall Score Formula'),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              formula,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDeep,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...contributions.map((c) {
            final name = (c['display_name'] ?? '').toString();
            final weight = ((c['weight'] ?? 0) as num).toDouble();
            final score = ((c['score'] ?? 0) as num).toDouble();
            final contrib = ((c['weighted_contribution'] ?? (weight * score)) as num).toDouble();
            final pct = (weight * 100).round();

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$name ($pct%)',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${score.toStringAsFixed(1)} × ${weight.toStringAsFixed(2)} = +${contrib.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (score / 100.0).clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: Colors.white,
                      color: AppColors.emerald,
                    ),
                  ),
                ],
              ),
            );
          }),
          const Divider(height: 14, color: AppColors.lavenderLight),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Final Overall Score',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.emeraldLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${a.overallScore.toStringAsFixed(1)} / 100',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            methodNote,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisualOverlaySection(Map<String, dynamic> expl) {
    final qualityMap = expl['image_quality'] as Map<String, dynamic>?;
    final metaW = ((qualityMap?['image_width'] ?? 0) as num).toDouble();
    final metaH = ((qualityMap?['image_height'] ?? 0) as num).toDouble();
    final imageSize = _decodedImageSize ??
        ((metaW > 0 && metaH > 0) ? Size(metaW, metaH) : const Size(1, 1));
    final aspect = (imageSize.width > 0 && imageSize.height > 0)
        ? (imageSize.width / imageSize.height)
        : 1.0;

    final faceBox = qualityMap?['face_box_normalized'] is Map
        ? Map<String, dynamic>.from(qualityMap!['face_box_normalized'] as Map)
        : null;

    final metricsList = (expl['metrics'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        [];

    Map<String, dynamic>? findMetric(String key) {
      for (final m in metricsList) {
        if (m['metric_key'] == key) return m;
      }
      return null;
    }

    final acneM = findMetric('acne');
    final redM = findMetric('redness');
    final spotsM = findMetric('dark_spots');
    final texM = findMetric('dryness');

    List<Map<String, dynamic>> boxesForKey(String key) {
      if (key == 'face_roi') {
        return faceBox != null ? [faceBox] : [];
      }
      final m = findMetric(key);
      return (m?['candidate_regions'] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          [];
    }

    final activeBoxes = boxesForKey(_selectedOverlay);
    String activeNote;
    if (_selectedOverlay == 'face_roi') {
      activeNote = (faceBox?['note'] as String?) ??
          'Detected face region normalized to 256×256 before analysis.';
    } else {
      final m = findMetric(_selectedOverlay);
      activeNote = (m?['overlay_limitation'] as String?) ??
          'Optical candidate regions matching heuristic thresholds.';
    }

    final acneCount = (acneM?['candidate_regions'] as List?)?.length ?? 0;
    final redCount = (redM?['candidate_regions'] as List?)?.length ?? 0;
    final spotsCount = (spotsM?['candidate_regions'] as List?)?.length ?? 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _subHeader(Icons.center_focus_weak_rounded, 'Visual Region Inspection'),
          const SizedBox(height: 4),
          const Text(
            'Toggle genuine algorithmic candidate regions (optical thresholds only, not confirmed diagnoses).',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.35),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _overlayChip('face_roi', 'Face ROI', AppColors.primary),
              _overlayChip('acne', 'Acne ($acneCount)', AppColors.rose),
              _overlayChip('dark_spots', 'Dark Spots ($spotsCount)', AppColors.amber),
              _overlayChip('redness', 'Redness ($redCount)', AppColors.emerald),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: AspectRatio(
                aspectRatio: aspect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final boxColor = _selectedOverlay == 'acne'
                          ? AppColors.rose
                          : _selectedOverlay == 'dark_spots'
                              ? AppColors.amber
                              : _selectedOverlay == 'redness'
                                  ? AppColors.emerald
                                  : AppColors.primary;

                      final fitted = applyBoxFit(
                        BoxFit.contain,
                        imageSize,
                        constraints.biggest,
                      );
                      final destW = fitted.destination.width > 0
                          ? fitted.destination.width
                          : constraints.maxWidth;
                      final destH = fitted.destination.height > 0
                          ? fitted.destination.height
                          : constraints.maxHeight;
                      final offsetX = (constraints.maxWidth - destW) / 2.0;
                      final offsetY = (constraints.maxHeight - destH) / 2.0;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(
                            widget.imageBytes!,
                            fit: BoxFit.contain,
                          ),
                          for (final b in activeBoxes)
                            () {
                              final normX = ((b['x'] ?? 0) as num).toDouble().clamp(0.0, 1.0);
                              final normY = ((b['y'] ?? 0) as num).toDouble().clamp(0.0, 1.0);
                              final boxW = (((b['width'] ?? 0) as num).toDouble() * destW)
                                  .clamp(6.0, destW);
                              final boxH = (((b['height'] ?? 0) as num).toDouble() * destH)
                                  .clamp(6.0, destH);
                              final boxLeft = offsetX +
                                  (normX * destW).clamp(0.0, (destW - boxW).clamp(0.0, destW));
                              final boxTop = offsetY +
                                  (normY * destH).clamp(0.0, (destH - boxH).clamp(0.0, destH));

                              return Positioned(
                                left: boxLeft,
                                top: boxTop,
                                width: boxW,
                                height: boxH,
                                child: Tooltip(
                                  message: (b['note'] ?? '').toString(),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: boxColor, width: 2),
                                      color: boxColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              );
                            }(),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            activeNote,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
          if (texM?['overlay_limitation'] != null) ...[
            const SizedBox(height: 6),
            Text(
              'Texture: ${texM!['overlay_limitation']}',
              style: const TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: AppColors.textLight,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _overlayChip(String key, String label, Color color) {
    final selected = _selectedOverlay == key;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : AppColors.textPrimary,
        ),
      ),
      selected: selected,
      selectedColor: color,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? color : AppColors.border),
      onSelected: (_) => setState(() => _selectedOverlay = key),
    );
  }

  List<Widget> _buildMetricCards(Map<String, dynamic>? expl) {
    final metricsList = (expl?['metrics'] as List?)
        ?.whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    if (metricsList != null && metricsList.isNotEmpty) {
      return metricsList.map(_buildDetailedMetricCard).toList();
    }

    // Fallback when explanation is null (offline SQLite / mocked record)
    final a = widget.analysis;
    final fallbacks = [
      ('Acne', a.acneScore, 0.30, 'Bandpass CIELAB a* DoG lesion density'),
      ('Redness', a.rednessScore, 0.25, 'CIELAB a* spread & elevated erythema ratio'),
      ('Dark Spots', a.darkSpotsScore, 0.25, 'Local L* background contrast & spot filtering'),
      ('Texture', a.drynessScore, 0.20, 'Mid-frequency L* surface micro-relief index'),
    ];

    return fallbacks.map((item) {
      final (name, score, weight, method) = item;
      final color = AnalysisModel.getScoreColor(score);
      final sev = ((95.0 - score) / 70.0).clamp(0.0, 1.0);
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  '${score.toStringAsFixed(1)} / 100 • ${(weight * 100).round()}% weight',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Method: $method • Clarity index (higher = clearer) • Derived severity: ${(sev * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }).toList();
  }

  Widget _buildDetailedMetricCard(Map<String, dynamic> m) {
    final name = (m['display_name'] ?? m['metric_key'] ?? '').toString();
    final score = ((m['score'] ?? 0) as num).toDouble();
    final weight = ((m['weight'] ?? 0) as num).toDouble();
    final contrib = ((m['weighted_contribution'] ?? 0) as num).toDouble();
    final severity = ((m['raw_severity'] ?? 0) as num).toDouble();
    final formula = (m['formula'] ?? '').toString();
    final summary = (m['summary'] ?? '').toString();
    final features = m['measured_features'] is Map
        ? Map<String, dynamic>.from(m['measured_features'] as Map)
        : <String, dynamic>{};
    final params = m['thresholds_and_parameters'] is Map
        ? Map<String, dynamic>.from(m['thresholds_and_parameters'] as Map)
        : <String, dynamic>{};
    final factors = (m['influencing_factors'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final color = AnalysisModel.getScoreColor(score);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Clarity: ${score.toStringAsFixed(1)} / 100',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Weight: ${(weight * 100).round()}% (+${contrib.toStringAsFixed(2)} pts) • Optical severity: ${(severity * 100).toStringAsFixed(1)}% (higher score = clearer)',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryDark,
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              summary,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textPrimary,
                height: 1.35,
              ),
            ),
          ],
          if (features.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: features.entries.map((entry) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${_prettifyKey(entry.key)}: ${entry.value}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (factors.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...factors.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
                    Expanded(
                      child: Text(
                        f,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (formula.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Formula: $formula',
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.textLight,
                fontFamily: 'monospace',
              ),
            ),
          ],
          if (params.isNotEmpty && params['legacy_record'] != true) ...[
            const SizedBox(height: 4),
            Text(
              'Parameters: ${params.entries.map((e) => '${_prettifyKey(e.key)}=${e.value}').join(', ')}',
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.textLight,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQualityAndFaceCard(Map<String, dynamic>? expl) {
    final q = expl?['image_quality'] as Map<String, dynamic>?;
    final a = widget.analysis;
    final detector = (q?['detector_used'] as String?) ?? 'Recorded server-side';
    final dims = (q != null && (q['image_width'] ?? 0) > 0)
        ? '${q['image_width']}×${q['image_height']} px → ${q['canonical_face_size'] ?? 256}×${q['canonical_face_size'] ?? 256} ROI'
        : 'Normalized 256×256 ROI';
    final blurVal = q?['blur_variance'];
    final lumVal = q?['average_luminance'];
    final skinPx = q?['skin_pixel_count'];
    final intPx = q?['interior_skin_pixel_count'];
    final skinCov = q?['skin_coverage_ratio'];
    final faceCount = q?['face_count'] ?? 1;
    final selNote = q?['face_selection_note'] as String?;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.emeraldLight.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined, size: 17, color: AppColors.emerald),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Image Quality & Face Detection',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  a.qualityStatus,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _qualityChip('Detector', detector),
              _qualityChip('Faces Detected', '$faceCount'),
              _qualityChip('Resolution', dims),
              _qualityChip('Confidence', '${(a.confidenceScore * 100).toStringAsFixed(0)}% (${a.confidenceScore.toStringAsFixed(2)})'),
              if (blurVal != null) _qualityChip('Blur Var.', '$blurVal (min 60)'),
              if (lumVal != null) _qualityChip('Luminance', '$lumVal / 255'),
              if (skinPx != null) _qualityChip('Skin Mask', '$skinPx px (interior: $intPx px)'),
              if (skinCov != null) _qualityChip('Skin Coverage', '${((skinCov as num) * 100).toStringAsFixed(1)}%'),
            ],
          ),
          if (selNote != null && selNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              selNote,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _qualityChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.2)),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
      ),
    );
  }

  Widget _buildLimitationsCard(Map<String, dynamic>? expl) {
    final limitations = (expl?['limitations'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [
          'Experimental OpenCV image-processing heuristics only — not a clinically validated or trained medical diagnosis model.',
          'Texture ("dryness") estimates optical surface micro-relief, not physiological stratum corneum hydration.',
          'Detailed intermediate measurements are unavailable for offline or legacy scan records.',
        ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningLight.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.science_outlined, size: 17, color: AppColors.amber),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Scope, Uncertainty & Limitations',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...limitations.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('• ', style: TextStyle(color: AppColors.amber, fontWeight: FontWeight.bold)),
                  Expanded(
                    child: Text(
                      item,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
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

  String _prettifyKey(String raw) {
    return raw
        .replaceAll('_', ' ')
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}
