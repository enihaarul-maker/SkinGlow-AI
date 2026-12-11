import 'dart:typed_data';
import 'package:flutter/material.dart';

import 'web_camera_stub.dart'
    if (dart.library.html) 'web_camera_web.dart' as camera_impl;

Future<Uint8List?> showWebcamCaptureDialog(BuildContext context) {
  return camera_impl.captureWebcamPhoto(context);
}

