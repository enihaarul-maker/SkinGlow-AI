import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/analysis_model.dart';
import '../services/api_service.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import '../widgets/score_explainability_section.dart';
import '../widgets/skin_score_card.dart';

class AnalysisReportScreen extends StatefulWidget {
  const AnalysisReportScreen({super.key});

  @override
  State<AnalysisReportScreen> createState() => _AnalysisReportScreenState();
}

class _AnalysisReportScreenState extends State<AnalysisReportScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  AnalysisModel? _analysis;
  Uint8List? _imageBytes;
  bool _isLoadingImage = false;
  double? _decodedImageAspectRatio;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOut),
    );
  }

  void _disposeImageListener() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _probeImageAspectRatio(ImageProvider provider) {
    _disposeImageListener();
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          final w = info.image.width.toDouble();
          final h = info.image.height.toDouble();
          if (mounted && w > 0 && h > 0) {
            final ratio = w / h;
            if (_decodedImageAspectRatio == null ||
                (_decodedImageAspectRatio! - ratio).abs() > 0.001) {
              setState(() => _decodedImageAspectRatio = ratio);
            }
          }
        },
        onError: (_, _) {},
      );
      stream.addListener(listener);
      _imageStream = stream;
      _imageStreamListener = listener;
    } catch (_) {}
  }

  Future<void> _fetchImageIfMissing(String? analysisId) async {
    if (analysisId == null || analysisId.isEmpty || analysisId == 'null') return;
    setState(() => _isLoadingImage = true);
    try {
      final bytes = await ApiService.instance.getAnalysisImageBytes(analysisId);
      if (mounted && bytes != null && bytes.isNotEmpty) {
        setState(() {
          _imageBytes = bytes;
          _isLoadingImage = false;
        });
        _probeImageAspectRatio(MemoryImage(bytes));
      } else {
        if (mounted) setState(() => _isLoadingImage = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingImage = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    if (args != null && _analysis == null) {
      _analysis = AnalysisModel.fromMap(args);
      // args['image_bytes'] may arrive as List<int> (not Uint8List) on Flutter Web
      // due to JS interop type widening — handle both cases.
      final rawBytes = args['image_bytes'];
      if (rawBytes is Uint8List) {
        _imageBytes = rawBytes;
      } else if (rawBytes is List<int>) {
        _imageBytes = Uint8List.fromList(rawBytes);
      }

      if (_imageBytes != null && _imageBytes!.isNotEmpty) {
        _probeImageAspectRatio(MemoryImage(_imageBytes!));
      } else if (!kIsWeb && _analysis!.imagePath.isNotEmpty) {
        try {
          final file = File(_analysis!.imagePath);
          if (file.existsSync()) {
            _probeImageAspectRatio(FileImage(file));
          }
        } catch (_) {}
      }

      final analysisId = (args['analysis_id'] ?? args['uuid'] ?? args['id'])?.toString();
      if (_imageBytes == null && analysisId != null && analysisId.isNotEmpty) {
        _fetchImageIfMissing(analysisId);
      }

      _animController.forward();
    }
  }

  @override
  void dispose() {
    _disposeImageListener();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_analysis == null) {
      return const Scaffold(
        body: Center(child: Text('No analysis data')),
      );
    }

    final a = _analysis!;
    List<String> recommendations = [];
    try {
      recommendations = List<String>.from(json.decode(a.recommendations));
    } catch (_) {
      recommendations = [a.recommendations];
    }

    final Widget conditionsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, 'Condition Scores'),
        const SizedBox(height: 4),
        const Text(
          'Clarity scores (25–95): higher values mean clearer, calmer skin — not greater condition severity.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        // Two-column grid — height is content-driven, not aspect-ratio-locked
        _buildConditionGrid(a),
        const SizedBox(height: 8),
        const Text(
          'Note: Texture score is an experimental cosmetic surface roughness '
          'indicator and does not measure biological hydration or clinical skin dryness.',
          style: TextStyle(
            color: AppColors.textLight,
            fontSize: 11,
            fontStyle: FontStyle.italic,
            height: 1.4,
          ),
        ),
      ],
    );

    final Widget? comparisonSection =
        (a.comparisonNotes != null && a.comparisonNotes!.isNotEmpty)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(context, 'Comparison with Previous'),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.primaryLighter),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.compare_arrows_rounded,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            a.comparisonNotes!,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : null;

    final Widget recommendationsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, 'Recommendations'),
        const SizedBox(height: 10),
        ...recommendations.asMap().entries.map(
              (entry) => _buildRecommendation(
                entry.key + 1,
                entry.value,
              ),
            ),
      ],
    );

    final Widget disclaimerCard = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.25)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppColors.warning, size: 18),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'This analysis is AI-generated and not a substitute for '
              'professional medical advice. Consult a dermatologist for '
              'accurate diagnosis.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );

    final Widget backButton = SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton.icon(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.dashboard_rounded, size: 18),
        label: const Text('Back to Dashboard'),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        shape: const Border(bottom: BorderSide(color: AppColors.border)),
        title: Text(
          'Analysis Report',
          style: AppTheme.editorialHeadline(fontSize: 22),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Center(
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 920;
                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildImage(a),
                              const SizedBox(height: 16),
                              OverallScoreWidget(score: a.overallScore),
                              const SizedBox(height: 16),
                              disclaimerCard,
                              const SizedBox(height: 18),
                              backButton,
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              conditionsSection,
                              const SizedBox(height: 20),
                              ScoreExplainabilitySection(
                                analysis: a,
                                imageBytes: _imageBytes,
                              ),
                              if (comparisonSection != null) ...[
                                const SizedBox(height: 20),
                                comparisonSection,
                              ],
                              const SizedBox(height: 20),
                              recommendationsSection,
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Image Preview ──────────────────────────────────────────
                      _buildImage(a),
                      const SizedBox(height: 16),

                      // ── Overall Score ──────────────────────────────────────────
                      OverallScoreWidget(score: a.overallScore),
                      const SizedBox(height: 20),

                      // ── Condition Scores ───────────────────────────────────────
                      conditionsSection,
                      const SizedBox(height: 18),

                      // ── Expandable Scoring Explainability ──────────────────────
                      ScoreExplainabilitySection(
                        analysis: a,
                        imageBytes: _imageBytes,
                      ),
                      const SizedBox(height: 20),

                      // ── Comparison Notes ───────────────────────────────────────
                      if (comparisonSection != null) ...[
                        comparisonSection,
                        const SizedBox(height: 20),
                      ],

                      // ── Recommendations ────────────────────────────────────────
                      recommendationsSection,
                      const SizedBox(height: 20),

                      // ── Medical Disclaimer ─────────────────────────────────────
                      disclaimerCard,
                      const SizedBox(height: 20),

                      // ── Back Button ────────────────────────────────────────────
                      backButton,
                      const SizedBox(height: 16),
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

  // ── Helpers ────────────────────────────────────────────────────────────────

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: AppTheme.editorialHeadline(fontSize: 19),
    );
  }

  /// Content-driven two-column grid — no aspect-ratio lock.
  /// Cards grow only as tall as their content; never leaves empty white space.
  Widget _buildConditionGrid(AnalysisModel a) {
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

  double? _resolveDisplayAspectRatio(AnalysisModel a) {
    if (_decodedImageAspectRatio != null && _decodedImageAspectRatio! > 0) {
      return _decodedImageAspectRatio;
    }
    final quality = a.explanation?['image_quality'];
    if (quality is Map) {
      final w = (quality['image_width'] as num?)?.toDouble() ?? 0;
      final h = (quality['image_height'] as num?)?.toDouble() ?? 0;
      if (w > 0 && h > 0) {
        return w / h;
      }
    }
    return null;
  }

  Widget _buildContainImageFrame({
    required Widget imageWidget,
    double? aspectRatio,
  }) {
    final framed = aspectRatio != null && aspectRatio > 0
        ? AspectRatio(
            aspectRatio: aspectRatio,
            child: imageWidget,
          )
        : imageWidget;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: framed,
          ),
        ),
      ),
    );
  }

  Widget _buildImage(AnalysisModel analysis) {
    if (_isLoadingImage) {
      return Container(
        height: 220,
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    final displayAspectRatio = _resolveDisplayAspectRatio(analysis);

    if (_imageBytes != null && _imageBytes!.isNotEmpty) {
      return _buildContainImageFrame(
        aspectRatio: displayAspectRatio,
        imageWidget: Image.memory(
          _imageBytes!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _imagePlaceholder(),
        ),
      );
    }

    if (!kIsWeb && analysis.imagePath.isNotEmpty) {
      try {
        final file = File(analysis.imagePath);
        if (file.existsSync()) {
          return _buildContainImageFrame(
            aspectRatio: displayAspectRatio,
            imageWidget: Image.file(
              file,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _imagePlaceholder(),
            ),
          );
        }
      } catch (_) {}
    }

    return _imagePlaceholder();
  }

  Widget _imagePlaceholder() {
    return Container(
      height: 200,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.face_retouching_natural, size: 48, color: AppColors.primaryLight),
            SizedBox(height: 8),
            Text(
              'Photo on file (Preview unavailable)',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textLight,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecommendation(int index, String text) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                '$index',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
