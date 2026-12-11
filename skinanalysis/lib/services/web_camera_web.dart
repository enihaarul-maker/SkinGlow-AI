// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import '../utils/constants.dart';

Future<Uint8List?> captureWebcamPhoto(BuildContext context) async {
  return showDialog<Uint8List?>(
    context: context,
    barrierDismissible: false,
    builder: (context) => const WebcamCaptureDialog(),
  );
}

class WebcamCaptureDialog extends StatefulWidget {
  const WebcamCaptureDialog({super.key});

  @override
  State<WebcamCaptureDialog> createState() => _WebcamCaptureDialogState();
}

class _WebcamCaptureDialogState extends State<WebcamCaptureDialog> {
  html.MediaStream? _mediaStream;
  html.VideoElement? _videoElement;
  String? _viewType;
  bool _isLoading = true;
  String? _errorMessage;
  String? _errorTip;

  Uint8List? _capturedBytes;
  List<html.MediaDeviceInfo> _videoDevices = [];
  int _currentDeviceIndex = 0;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _stopCamera();
    super.dispose();
  }

  void _stopCamera() {
    if (_mediaStream != null) {
      for (final track in _mediaStream!.getTracks()) {
        try {
          track.stop();
        } catch (_) {}
      }
      _mediaStream = null;
    }
    if (_videoElement != null) {
      _videoElement!.srcObject = null;
    }
  }

  Future<void> _initCamera({String? deviceId}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorTip = null;
    });

    _stopCamera();

    final nav = html.window.navigator;
    if (nav.mediaDevices == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Webcam access is not supported in this browser context.';
        _errorTip = 'Please ensure you are accessing the app over localhost or HTTPS, and that camera access is enabled.';
      });
      return;
    }

    try {
      // Enumerate available video devices
      try {
        final devices = await nav.mediaDevices!.enumerateDevices();
        _videoDevices = devices
            .where((d) => d.kind == 'videoinput')
            .cast<html.MediaDeviceInfo>()
            .toList();
      } catch (_) {}

      // Configure media constraints
      final Map<String, dynamic> videoConstraints = {
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      };

      if (deviceId != null && deviceId.isNotEmpty) {
        videoConstraints['deviceId'] = {'exact': deviceId};
      } else {
        videoConstraints['facingMode'] = 'user';
      }

      html.MediaStream stream;
      try {
        stream = await nav.mediaDevices!.getUserMedia({
          'video': videoConstraints,
          'audio': false,
        });
      } catch (firstError) {
        // Fallback to basic video constraint if ideal resolution fails
        stream = await nav.mediaDevices!.getUserMedia({
          'video': true,
          'audio': false,
        });
      }

      _mediaStream = stream;

      // Unique view identifier
      final viewId = 'webcam-view-${DateTime.now().millisecondsSinceEpoch}';

      final video = html.VideoElement()
        ..autoplay = true
        ..muted = true
        ..setAttribute('playsinline', 'true')
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'contain'
        ..style.transform = 'scaleX(-1)'; // Mirror for natural selfie orientation

      video.srcObject = stream;

      // Register platform view
      ui_web.platformViewRegistry.registerViewFactory(viewId, (int id) => video);

      _videoElement = video;
      _viewType = viewId;

      // Wait briefly for metadata to render
      try {
        await video.play();
      } catch (_) {}

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      _handleCameraError(e);
    }
  }

  void _handleCameraError(dynamic error) {
    String message = 'Unable to access camera.';
    String tip = 'Please check your browser permissions.';

    final errStr = error.toString().toLowerCase();

    if (errStr.contains('notallowederror') || errStr.contains('permissiondenied')) {
      message = 'Camera permission was denied.';
      tip = 'Click the camera / lock icon in your Chrome address bar, switch Camera to "Allow", and try again.';
    } else if (errStr.contains('notfounderror') || errStr.contains('devicesnotfound')) {
      message = 'No webcam was detected.';
      tip = 'Please connect a USB webcam or ensure your built-in camera is enabled in Windows Device Manager.';
    } else if (errStr.contains('notreadableerror') || errStr.contains('trackstart')) {
      message = 'Camera is currently in use.';
      tip = 'Another application (such as Zoom, Teams, or another browser tab) is using your webcam. Please close it and retry.';
    } else {
      message = 'Camera initialization failed: $error';
      tip = 'Ensure camera access is allowed in Windows Settings > Privacy & security > Camera.';
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
        _errorMessage = message;
        _errorTip = tip;
      });
    }
  }

  void _switchCamera() {
    if (_videoDevices.length < 2) return;
    _currentDeviceIndex = (_currentDeviceIndex + 1) % _videoDevices.length;
    final nextDevice = _videoDevices[_currentDeviceIndex];
    _initCamera(deviceId: nextDevice.deviceId);
  }

  void _capturePhoto() {
    if (_videoElement == null) return;

    try {
      final video = _videoElement!;
      final width = video.videoWidth > 0 ? video.videoWidth : 1280;
      final height = video.videoHeight > 0 ? video.videoHeight : 720;

      final canvas = html.CanvasElement(width: width, height: height);
      final ctx = canvas.context2D;

      // Mirror horizontally to match the mirrored on-screen preview
      ctx.translate(width, 0);
      ctx.scale(-1, 1);
      ctx.drawImage(video, 0, 0);

      final dataUrl = canvas.toDataUrl('image/jpeg', 0.92);
      final commaIndex = dataUrl.indexOf(',');
      if (commaIndex != -1) {
        final base64Str = dataUrl.substring(commaIndex + 1);
        final bytes = Uint8List.fromList(base64Decode(base64Str));
        setState(() {
          _capturedBytes = bytes;
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to capture frame: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _retakePhoto() {
    setState(() {
      _capturedBytes = null;
    });
  }

  void _confirmPhoto() {
    if (_capturedBytes != null) {
      _stopCamera();
      Navigator.pop(context, _capturedBytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 700),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primarySubtle,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.videocam_rounded, color: AppColors.primary, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _capturedBytes == null ? 'Live Camera Capture' : 'Confirm Photo',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
                  onPressed: () {
                    _stopCamera();
                    Navigator.pop(context, null);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Viewfinder / Captured Preview Area
            Flexible(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  color: Colors.black,
                  height: 380,
                  width: double.infinity,
                  child: _buildCameraContent(),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Controls
            _buildControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraContent() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.primary),
            SizedBox(height: 14),
            Text(
              'Connecting to webcam...',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.videocam_off_rounded, color: AppColors.error, size: 36),
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
              if (_errorTip != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorTip!,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.35,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _initCamera(),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Try Again'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Showing Captured Photo Preview (uncropped, aspect-ratio preserved)
    if (_capturedBytes != null) {
      return Center(
        child: Image.memory(
          _capturedBytes!,
          fit: BoxFit.contain,
        ),
      );
    }

    // Showing Live Webcam Video
    if (_viewType != null) {
      return Stack(
        alignment: Alignment.center,
        children: [
          HtmlElementView(viewType: _viewType!),
          // Non-compulsory status chip at Top
          Positioned(
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.face_rounded, color: Colors.white, size: 14),
                  SizedBox(width: 6),
                  Text(
                    'Auto face framing enabled — keep full face visible',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Flip camera button if multiple cameras
          if (_videoDevices.length > 1)
            Positioned(
              bottom: 12,
              right: 12,
              child: IconButton(
                icon: const Icon(Icons.flip_camera_ios_rounded, color: Colors.white),
                onPressed: _switchCamera,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ),
        ],
      );
    }

    return const SizedBox();
  }

  Widget _buildControls() {
    if (_capturedBytes != null) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _retakePhoto,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retake'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _confirmPhoto,
              icon: const Icon(Icons.check_circle_rounded, size: 18),
              label: const Text('Use Photo'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: (_isLoading || _errorMessage != null) ? null : _capturePhoto,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: (_isLoading || _errorMessage != null)
                  ? null
                  : AppColors.primaryGradient,
              color: (_isLoading || _errorMessage != null) ? Colors.grey.shade300 : null,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Center(
              child: Icon(Icons.camera_alt_rounded, color: Colors.white, size: 28),
            ),
          ),
        ),
      ],
    );
  }
}
