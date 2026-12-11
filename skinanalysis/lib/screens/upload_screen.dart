import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_service.dart';
import '../services/image_service.dart';
import '../services/web_camera.dart';
import '../utils/api_adapter.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import '../widgets/custom_button.dart';

enum ImageValidationStatus {
  idle,
  validating,
  valid,
  invalid,
}

class UploadScreen extends StatefulWidget {
  final Uint8List? initialImageBytes;
  final String? initialImageName;
  final Future<Map<String, dynamic>> Function(Uint8List bytes, String filename)?
      validateImageOverride;
  final Future<Map<String, dynamic>> Function(Uint8List bytes, String filename)?
      scanSubmitOverride;
  final Future<({Uint8List bytes, String name})?> Function(String source)?
      pickImageOverride;

  const UploadScreen({
    super.key,
    this.initialImageBytes,
    this.initialImageName,
    this.validateImageOverride,
    this.scanSubmitOverride,
    this.pickImageOverride,
  });

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen>
    with TickerProviderStateMixin {
  Uint8List? _selectedImageBytes;
  String? _selectedImageName;
  File? _selectedImageFile;
  double? _selectedAspectRatio;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;
  ImageValidationStatus _validationStatus = ImageValidationStatus.idle;
  int _validationRequestSeq = 0;

  // Analysis State & Multi-Step Progress
  bool _isAnalyzing = false;
  int _analysisStep = 0; // 0: Quality, 1: CV Indicators, 2: Routine formulation
  String _statusMessage = '';
  Timer? _stepTimer;

  // Diagnostic Quality Error Feedback
  String? _errorCode;
  String? _errorMessage;
  String? _errorTip;

  // Animation Controllers
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  late AnimationController _scannerController;
  late Animation<double> _scannerAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );
    _pulseAnimation = Tween<double>(begin: 0.97, end: 1.03).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _scannerController = AnimationController(
      duration: const Duration(milliseconds: 2000),
      vsync: this,
    );
    _scannerAnimation = Tween<double>(begin: 0.05, end: 0.95).animate(
      CurvedAnimation(parent: _scannerController, curve: Curves.easeInOut),
    );

    if (widget.initialImageBytes != null && widget.initialImageBytes!.isNotEmpty) {
      _selectedImageBytes = widget.initialImageBytes;
      _selectedImageName = widget.initialImageName;
      _validationStatus = ImageValidationStatus.validating;
      _probeSelectedAspectRatio(widget.initialImageBytes!);
      Future.microtask(_validateSelectedImage);
    }
  }

  void _disposeImageListener() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _probeSelectedAspectRatio(Uint8List bytes) {
    _disposeImageListener();
    if (bytes.isEmpty) return;
    try {
      final stream = MemoryImage(bytes).resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          final w = info.image.width.toDouble();
          final h = info.image.height.toDouble();
          if (mounted && w > 0 && h > 0) {
            final ratio = w / h;
            if (_selectedAspectRatio == null ||
                (_selectedAspectRatio! - ratio).abs() > 0.001) {
              setState(() => _selectedAspectRatio = ratio);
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

  Future<void> _validateSelectedImage() async {
    final bytes = _selectedImageBytes;
    if (bytes == null || bytes.isEmpty) return;

    final seq = ++_validationRequestSeq;
    final filename =
        _selectedImageName ?? 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg';

    try {
      if (widget.validateImageOverride != null) {
        await widget.validateImageOverride!(bytes, filename);
      } else {
        await ApiService.instance.validateImage(
          imageBytes: bytes,
          filename: filename,
          imageFile: _selectedImageFile,
        );
      }
      if (!mounted || seq != _validationRequestSeq) return;
      setState(() {
        _validationStatus = ImageValidationStatus.valid;
        _errorCode = null;
        _errorMessage = null;
        _errorTip = null;
      });
    } catch (e) {
      if (!mounted || seq != _validationRequestSeq) return;
      setState(() {
        _validationStatus = ImageValidationStatus.invalid;
      });
      _handleScanError(e);
    }
  }

  void _setSelectedImage(Uint8List bytes, String? name, File? file) {
    setState(() {
      _selectedImageBytes = bytes;
      _selectedImageName = name;
      _selectedImageFile = file;
      _selectedAspectRatio = null;
      _validationStatus = ImageValidationStatus.validating;
      _errorCode = null;
      _errorMessage = null;
      _errorTip = null;
    });
    _probeSelectedAspectRatio(bytes);
    _validateSelectedImage();
  }

  void _clearSelectedImage() {
    _validationRequestSeq++;
    _disposeImageListener();
    setState(() {
      _selectedImageBytes = null;
      _selectedImageName = null;
      _selectedImageFile = null;
      _selectedAspectRatio = null;
      _validationStatus = ImageValidationStatus.idle;
      _errorCode = null;
      _errorMessage = null;
      _errorTip = null;
    });
  }

  bool get _hasValidationFailure =>
      _validationStatus == ImageValidationStatus.invalid ||
      _errorCode != null ||
      _errorMessage != null;

  bool get _canAnalyze =>
      _selectedImageBytes != null &&
      !_isAnalyzing &&
      _validationStatus == ImageValidationStatus.valid &&
      !_hasValidationFailure;

  @override
  void dispose() {
    _disposeImageListener();
    _stepTimer?.cancel();
    _pulseController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  /// Opens the live webcam dialog on Web, or native camera on Android/native.
  Future<void> _takePhoto() async {
    setState(() {
      _errorCode = null;
      _errorMessage = null;
      _errorTip = null;
    });

    if (widget.pickImageOverride != null) {
      try {
        final picked = await widget.pickImageOverride!('camera');
        if (picked != null && mounted) {
          _setSelectedImage(picked.bytes, picked.name, null);
        }
      } catch (e) {
        if (mounted) _handleScanError(e);
      }
      return;
    }

    if (kIsWeb) {
      try {
        final bytes = await showWebcamCaptureDialog(context);
        if (bytes != null && mounted) {
          _setSelectedImage(
            bytes,
            'webcam_${DateTime.now().millisecondsSinceEpoch}.jpg',
            null,
          );
        }
      } catch (e) {
        if (mounted) _handleScanError(e);
      }
    } else {
      await _pickFromPicker(ImageSource.camera);
    }
  }

  /// Opens the system image gallery / file picker.
  Future<void> _pickFromGallery() async {
    setState(() {
      _errorCode = null;
      _errorMessage = null;
      _errorTip = null;
    });
    if (widget.pickImageOverride != null) {
      try {
        final picked = await widget.pickImageOverride!('gallery');
        if (picked != null && mounted) {
          _setSelectedImage(picked.bytes, picked.name, null);
        }
      } catch (e) {
        if (mounted) _handleScanError(e);
      }
      return;
    }
    await _pickFromPicker(ImageSource.gallery);
  }

  /// Shared helper that calls ImagePicker and stores the result in state.
  Future<void> _pickFromPicker(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 92,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        if (bytes.isEmpty) {
          throw Exception('The selected image is empty (0 bytes).');
        }
        File? localFile;
        if (!kIsWeb && pickedFile.path.isNotEmpty) {
          try {
            localFile = File(pickedFile.path);
          } catch (_) {}
        }
        if (mounted) {
          _setSelectedImage(bytes, pickedFile.name, localFile);
        }
      }
    } catch (e) {
      if (mounted) _handleScanError(e);
    }
  }

  /// Shows a bottom-sheet letting the user choose between camera and gallery.
  void _showSourceDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select Photo Source',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _buildSourceOption(
                    Icons.videocam_rounded,
                    'Take Photo',
                    kIsWeb ? 'Live Webcam' : 'Native Camera',
                    () {
                      Navigator.pop(ctx);
                      _takePhoto();
                    },
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _buildSourceOption(
                    Icons.photo_library_rounded,
                    'Choose Gallery',
                    'Pick existing image',
                    () {
                      Navigator.pop(ctx);
                      _pickFromGallery();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceOption(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: AppColors.primarySubtle,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: AppColors.primary, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textLight,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startAnalysis() async {
    if (!_canAnalyze) return;

    setState(() {
      _isAnalyzing = true;
      _analysisStep = 0;
      _statusMessage = 'Step 1/3: Verifying image resolution & lighting...';
      _errorCode = null;
      _errorMessage = null;
      _errorTip = null;
    });

    _pulseController.repeat(reverse: true);
    _scannerController.repeat(reverse: true);

    // Dynamic multi-step progress progression
    _stepTimer?.cancel();
    _stepTimer = Timer.periodic(const Duration(milliseconds: 1400), (timer) {
      if (!mounted || !_isAnalyzing) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_analysisStep == 0) {
          _analysisStep = 1;
          _statusMessage = 'Step 2/3: Analyzing facial indicators & tone balance...';
        } else if (_analysisStep == 1) {
          _analysisStep = 2;
          _statusMessage = 'Step 3/3: Formulating personalized AM/PM skincare routine...';
        }
      });
    });

    try {
      // 1. On native platforms, save a local copy for persistent gallery
      String? localSavedPath;
      if (!kIsWeb && _selectedImageFile != null) {
        try {
          final savedImage =
              await ImageService.instance.saveImage(_selectedImageFile!);
          localSavedPath = savedImage.path;
        } catch (_) {}
      }

      // 2. Perform complete facial analysis via FastAPI backend using image bytes
      final filename = _selectedImageName ?? 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final response = widget.scanSubmitOverride != null
          ? await widget.scanSubmitOverride!(_selectedImageBytes!, filename)
          : await ApiService.instance.scanSkin(
              imageBytes: _selectedImageBytes!,
              filename: filename,
              imageFile: _selectedImageFile,
            );

      _stepTimer?.cancel();
      _pulseController.stop();
      _scannerController.stop();

      if (!mounted) return;

      // 3. Adapt backend response to UI-compatible model map with image bytes
      final modelMap = ApiAdapter.responseToModelMap(
        response,
        localImagePath: localSavedPath,
        imageBytes: _selectedImageBytes,
      );

      // 4. Navigate to report
      Navigator.pushNamed(
        context,
        '/analysis-report',
        arguments: modelMap,
      );

      _validationRequestSeq++;
      _disposeImageListener();
      setState(() {
        _selectedImageBytes = null;
        _selectedImageName = null;
        _selectedImageFile = null;
        _selectedAspectRatio = null;
        _validationStatus = ImageValidationStatus.idle;
        _isAnalyzing = false;
        _analysisStep = 0;
        _statusMessage = '';
      });
    } catch (e) {
      _stepTimer?.cancel();
      _pulseController.stop();
      _scannerController.stop();

      if (!mounted) return;

      setState(() {
        _isAnalyzing = false;
        _analysisStep = 0;
        _statusMessage = '';
        _validationStatus = ImageValidationStatus.invalid;
      });

      _handleScanError(e);
    }
  }

  void _handleScanError(dynamic error) {
    String message = error.toString();
    String? code;
    String? tip;

    if (error is ApiException) {
      message = error.message;
      code = error.errorCode;
    }

    // Map backend quality codes to actionable diagnostic guidance
    switch (code) {
      case 'IMAGE_TOO_DARK':
        tip = 'The photo has insufficient ambient illumination. Please face a bright window or turn on a diffused soft room light, and avoid backlighting.';
        break;
      case 'IMAGE_OVEREXPOSED':
        tip = 'Direct flash or intense light washed out facial contrast. Turn off your camera flash and avoid harsh overhead spotlights.';
        break;
      case 'IMAGE_BLURRY':
        tip = 'Camera movement caused blurriness. Hold your phone steady with both hands, rest your elbows on a surface, and allow the lens to focus before snapping.';
        break;
      case 'NO_FACE_DETECTED':
        tip = 'The optical detector could not find a frontal face. Keep your full face upright and unobstructed—no exact centering required.';
        break;
      case 'FACE_INCOMPLETE':
        tip = 'Part of your face (forehead, eyes, nose, cheeks, or chin) appears cropped at the edge. Please provide an uncropped portrait.';
        break;
      case 'ANIMAL_IMAGE_REJECTED':
        tip = 'SkinGlow AI is engineered specifically for human facial skin evaluation. Please provide a clear photograph of a human face.';
        break;
      case 'FACE_TOO_SMALL':
        tip = 'The detected face lacks enough original resolution or is too far away for reliable analysis. Please upload a clearer portrait or move closer.';
        break;
      case 'MULTIPLE_FACES_DETECTED':
        tip = 'More than one face was found in the frame. Please take a solo portrait to ensure your personal skin scores are accurate.';
        break;
      case 'CORRUPTED_IMAGE':
        tip = 'The image file could not be read or is damaged. Please select or capture a fresh photo.';
        break;
      case 'RESOLUTION_TOO_LOW':
        tip = 'The image resolution is below 200x200 px. Please use standard photo mode on your device camera.';
        break;
      case 'FILE_TOO_LARGE':
        tip = 'The file size exceeds the 10 MB limit. Please select a standard JPEG or PNG image.';
        break;
      default:
        if (message.toLowerCase().contains('connect') || message.toLowerCase().contains('socket')) {
          tip = 'Please make sure the FastAPI backend is running at ${AppConstants.apiBaseUrl}.';
        } else {
          tip = 'Review our photo capture guide below to ensure your image satisfies quality criteria.';
        }
        break;
    }

    setState(() {
      _errorCode = code;
      _errorMessage = message;
      _errorTip = tip;
    });
  }

  void _showGuidanceModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildGuidanceSheet(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 880;
            final hPad = constraints.maxWidth >= 1100 ? 32.0 : 20.0;

            final headerRow = Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'OPTICAL FACE CAPTURE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'AI Skin Scan',
                        style: AppTheme.editorialHeadline(
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Capture or upload a clear face photo for multi-indicator cosmetic evaluation',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _showGuidanceModal,
                  icon: const Icon(Icons.help_outline_rounded, size: 16),
                  label: const Text('Guide'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.border, width: 1.1),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            );

            final scanWorkspaceColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildImageArea(),
                const SizedBox(height: 18),
                if (_errorMessage != null) ...[
                  _buildQualityErrorCard(),
                  const SizedBox(height: 18),
                ],
                if (!_isAnalyzing && _selectedImageBytes == null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _buildPickOption(
                          icon: Icons.camera_alt_rounded,
                          label: 'Take Photo',
                          subtitle: kIsWeb ? 'Live webcam' : 'Use front camera',
                          onTap: _takePhoto,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _buildPickOption(
                          icon: Icons.photo_library_rounded,
                          label: 'Choose Gallery',
                          subtitle: 'Upload existing portrait',
                          onTap: _pickFromGallery,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_selectedImageBytes != null && !_isAnalyzing) ...[
                  CustomButton(
                    text: 'Retake Photo',
                    isOutlined: true,
                    icon: Icons.refresh_rounded,
                    onPressed: _clearSelectedImage,
                  ),
                  const SizedBox(height: 10),
                  CustomButton(
                    text: 'Analyze Skin',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: _canAnalyze ? _startAnalysis : null,
                  ),
                ],
                if (_isAnalyzing) ...[
                  _buildSteppedAnalyzingCard(),
                ],
              ],
            );

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      headerRow,
                      const SizedBox(height: 22),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 7, child: scanWorkspaceColumn),
                            const SizedBox(width: 24),
                            Expanded(
                              flex: 5,
                              child: _isAnalyzing
                                  ? Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: AppColors.border),
                                      ),
                                      child: const Text(
                                        'Processing optical regions across luminance, erythema, pore contrast, and texture balance...',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: AppColors.textSecondary,
                                          height: 1.5,
                                        ),
                                      ),
                                    )
                                  : _buildGuidanceCards(),
                            ),
                          ],
                        )
                      else ...[
                        scanWorkspaceColumn,
                        const SizedBox(height: 24),
                        if (!_isAnalyzing) _buildGuidanceCards(),
                      ],
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ===========================================================================
  // VALIDATION STATUS BADGE & IMAGE PREVIEW AREA
  // ===========================================================================
  String _invalidBadgeLabel() {
    switch (_errorCode) {
      case 'NO_FACE_DETECTED':
        return 'Not Ready — No Face Detected';
      case 'FACE_TOO_SMALL':
        return 'Not Ready — Face Too Small';
      case 'FACE_INCOMPLETE':
        return 'Not Ready — Face Cropped';
      case 'IMAGE_BLURRY':
        return 'Not Ready — Image Blurry';
      case 'IMAGE_TOO_DARK':
        return 'Not Ready — Too Dark';
      case 'IMAGE_OVEREXPOSED':
        return 'Not Ready — Overexposed';
      case 'ANIMAL_IMAGE_REJECTED':
        return 'Not Ready — Animal Image Detected';
      case 'RESOLUTION_TOO_LOW':
        return 'Not Ready — Resolution Too Low';
      case 'FILE_TOO_LARGE':
        return 'Not Ready — File Too Large';
      case 'CORRUPTED_IMAGE':
      case 'UNSUPPORTED_FORMAT':
        return 'Not Ready — Invalid Image';
      case 'MULTIPLE_FACES_DETECTED':
        return 'Not Ready — Multiple Faces';
      default:
        return 'Not Ready — Validation Failed';
    }
  }

  Widget _buildValidationStatusBadge() {
    Color badgeColor;
    Widget leading;
    String label;

    if (_hasValidationFailure) {
      badgeColor = AppColors.error;
      leading = const Icon(Icons.cancel_rounded, color: Colors.white, size: 16);
      label = _invalidBadgeLabel();
    } else if (_validationStatus == ImageValidationStatus.validating) {
      badgeColor = AppColors.primary;
      leading = const SizedBox(
        width: 13,
        height: 13,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      );
      label = 'Checking Photo...';
    } else if (_validationStatus == ImageValidationStatus.valid) {
      badgeColor = AppColors.success;
      leading = const Icon(Icons.check_circle_rounded, color: Colors.white, size: 16);
      label = 'Ready for Analysis';
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: badgeColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          leading,
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContainPreviewCard({
    required Widget imageWidget,
    double? aspectRatio,
    List<Widget> overlays = const [],
  }) {
    final framedImage = aspectRatio != null && aspectRatio > 0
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
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: framedImage,
                ),
              ),
            ),
            ...overlays,
          ],
        ),
      ),
    );
  }

  Widget _buildImageArea() {
    if (_isAnalyzing && _selectedImageBytes != null) {
      return AnimatedBuilder(
        animation: Listenable.merge([_pulseAnimation, _scannerAnimation]),
        builder: (context, child) {
          return Transform.scale(
            scale: _pulseAnimation.value,
            child: _buildContainPreviewCard(
              aspectRatio: _selectedAspectRatio,
              imageWidget: Image.memory(
                _selectedImageBytes!,
                fit: BoxFit.contain,
              ),
              overlays: [
                Positioned.fill(
                  child: Container(
                    color: AppColors.primaryDeep.withValues(alpha: 0.30),
                  ),
                ),
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final laserTop = constraints.maxHeight * _scannerAnimation.value;
                      return Stack(
                        children: [
                          Positioned(
                            top: laserTop,
                            left: 0,
                            right: 0,
                            child: Container(
                              height: 3,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    AppColors.primaryLight,
                                    Colors.white,
                                    AppColors.primaryLight,
                                    Colors.transparent,
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primaryLight.withValues(alpha: 0.8),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (_selectedImageBytes != null) {
      return _buildContainPreviewCard(
        aspectRatio: _selectedAspectRatio,
        imageWidget: Image.memory(
          _selectedImageBytes!,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Container(
            height: 220,
            width: double.infinity,
            color: AppColors.surfaceSubtle,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(20),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image_rounded, size: 42, color: AppColors.error),
                SizedBox(height: 10),
                Text(
                  'Image preview unavailable',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'The selected file may be corrupted or unsupported. Tap Analyze Skin to verify or choose another photo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        overlays: [
          Positioned(
            top: 10,
            left: 10,
            right: 10,
            child: Align(
              alignment: Alignment.topRight,
              child: _buildValidationStatusBadge(),
            ),
          ),
        ],
      );
    }

    // Default Empty Selection Placeholder
    return GestureDetector(
      onTap: _showSourceDialog,
      child: Container(
        height: 260,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: AppColors.border,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.softShadow,
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.primarySubtle,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Icon(
                Icons.add_a_photo_rounded,
                size: 30,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Select Facial Photo',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap to use camera or choose from gallery',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // STEPPED ANALYSIS PROGRESS CARD
  // ===========================================================================
  Widget _buildSteppedAnalyzingCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.4)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.1),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _statusMessage,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Stepper indicator
          Row(
            children: [
              _buildStepItem(0, 'Quality Check'),
              _buildStepDivider(0),
              _buildStepItem(1, 'Skin Metrics'),
              _buildStepDivider(1),
              _buildStepItem(2, 'AM/PM Routine'),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Analyzing multi-space chrominance and micro-texture. This takes 2-4 seconds...',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textLight,
              fontStyle: FontStyle.italic,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildStepItem(int stepIndex, String title) {
    final isDone = _analysisStep > stepIndex;
    final isCurrent = _analysisStep == stepIndex;

    Color circleColor = AppColors.surfaceSubtle;
    Color textColor = AppColors.textLight;
    Widget icon = Text(
      '${stepIndex + 1}',
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textColor),
    );

    if (isDone) {
      circleColor = AppColors.success;
      textColor = AppColors.success;
      icon = const Icon(Icons.check, size: 14, color: Colors.white);
    } else if (isCurrent) {
      circleColor = AppColors.primary;
      textColor = AppColors.primary;
      icon = Text(
        '${stepIndex + 1}',
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
      );
    }

    return Expanded(
      child: Column(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isCurrent || isDone ? circleColor : AppColors.surfaceVariant,
            ),
            child: Center(child: icon),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
              color: textColor,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildStepDivider(int stepIndex) {
    final isPassed = _analysisStep > stepIndex;
    return Container(
      width: 28,
      height: 2,
      margin: const EdgeInsets.only(bottom: 14),
      color: isPassed ? AppColors.success : AppColors.border,
    );
  }

  // ===========================================================================
  // DIAGNOSTIC QUALITY ERROR FEEDBACK CARD
  // ===========================================================================
  Widget _buildQualityErrorCard() {
    IconData errorIcon = Icons.warning_amber_rounded;
    String title = 'Image Quality Issue';

    if (_errorCode == 'IMAGE_TOO_DARK') {
      errorIcon = Icons.brightness_4_rounded;
      title = 'Lighting Too Low';
    } else if (_errorCode == 'IMAGE_OVEREXPOSED') {
      errorIcon = Icons.wb_sunny_rounded;
      title = 'Overexposed / Flash Glare';
    } else if (_errorCode == 'IMAGE_BLURRY') {
      errorIcon = Icons.blur_on_rounded;
      title = 'Image Too Blurry';
    } else if (_errorCode == 'NO_FACE_DETECTED') {
      errorIcon = Icons.face_retouching_off_rounded;
      title = 'No Human Face Detected';
    } else if (_errorCode == 'FACE_INCOMPLETE') {
      errorIcon = Icons.crop_free_rounded;
      title = 'Incomplete or Cropped Face';
    } else if (_errorCode == 'ANIMAL_IMAGE_REJECTED') {
      errorIcon = Icons.pets_rounded;
      title = 'Animal Image Detected — Please Upload a Human Face';
    } else if (_errorCode == 'FACE_TOO_SMALL') {
      errorIcon = Icons.zoom_in_rounded;
      title = 'Face Too Small or Far Away';
    } else if (_errorCode == 'MULTIPLE_FACES_DETECTED') {
      errorIcon = Icons.people_outline_rounded;
      title = 'Multiple Faces in Frame';
    } else if (_errorCode == 'CORRUPTED_IMAGE' || _errorCode == 'UNSUPPORTED_FORMAT') {
      errorIcon = Icons.broken_image_rounded;
      title = 'Invalid or Corrupted Image';
    } else if (_errorCode == 'RESOLUTION_TOO_LOW') {
      errorIcon = Icons.photo_size_select_small_rounded;
      title = 'Image Resolution Too Low';
    } else if (_errorCode == 'FILE_TOO_LARGE') {
      errorIcon = Icons.sd_storage_rounded;
      title = 'File Size Too Large';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.errorLight.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(errorIcon, color: AppColors.error, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.error,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _errorMessage ?? 'The photo could not be validated.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_errorTip != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lightbulb_outline, size: 16, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorTip!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // PICK BUTTON TILES
  // ===========================================================================
  Widget _buildPickOption({
    required IconData icon,
    required String label,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.softShadow,
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primarySubtle,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: AppColors.primary, size: 26),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textLight,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // ILLUSTRATED GUIDANCE CHECKLIST (ON SCREEN & MODAL)
  // ===========================================================================
  Widget _buildGuidanceCards() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.softShadow,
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
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.tips_and_updates_rounded,
                    color: AppColors.primary, size: 18),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Photo Capture Standards',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _guidanceRow(
            icon: Icons.wb_sunny_outlined,
            title: 'Soft, Natural Daylight',
            desc: 'Face a bright window. Avoid direct camera flash, dim rooms, and backlighting.',
          ),
          const SizedBox(height: 10),
          _guidanceRow(
            icon: Icons.center_focus_strong_outlined,
            title: 'Hold Steady at Eye Level',
            desc: 'Hold camera steady with your full face visible—no exact centering required.',
          ),
          const SizedBox(height: 10),
          _guidanceRow(
            icon: Icons.face_outlined,
            title: 'Clean, Bare Face',
            desc: 'Remove heavy foundation and tinted SPF for honest skin surface visibility.',
          ),
          const SizedBox(height: 10),
          _guidanceRow(
            icon: Icons.remove_red_eye_outlined,
            title: 'Glasses & Hair Off Forehead',
            desc: 'Remove eyeglasses and pull back hair to prevent false shadow detection.',
          ),
        ],
      ),
    );
  }

  Widget _guidanceRow({
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                desc,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGuidanceSheet(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Row(
            children: [
              Icon(Icons.camera_enhance_rounded, color: AppColors.primary, size: 24),
              SizedBox(width: 10),
              Text(
                'Guidelines for Accurate Analysis',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'The AI computer vision engine uses multi-space optical chrominance. Following these tips ensures optimal confidence scores.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 18),
          _guidanceRow(
            icon: Icons.wb_sunny_rounded,
            title: '1. Even Indirect Daylight',
            desc: 'Stand facing a window during daytime. Avoid overhead bathroom lights or yellow bulbs.',
          ),
          const SizedBox(height: 12),
          _guidanceRow(
            icon: Icons.crop_free_rounded,
            title: '2. Framing & Distance',
            desc: 'Keep your whole face visible from forehead to chin without tilt—no manual circle alignment needed.',
          ),
          const SizedBox(height: 12),
          _guidanceRow(
            icon: Icons.water_drop_outlined,
            title: '3. Bare Skin',
            desc: 'Wash away makeup and excess surface oil. Let skin dry for 5 minutes before photo.',
          ),
          const SizedBox(height: 12),
          _guidanceRow(
            icon: Icons.visibility_off_outlined,
            title: '4. Remove Accessories',
            desc: 'Take off glasses and move bangs away from forehead to prevent shadow artifacts.',
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('I Understand, Continue'),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
