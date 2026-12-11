import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class ImageService {
  static final ImageService instance = ImageService._internal();

  ImageService._internal();

  Future<String> get _localPath async {
    final directory = await getApplicationDocumentsDirectory();
    final imgDir = Directory(p.join(directory.path, 'skin_images'));
    if (!await imgDir.exists()) {
      await imgDir.create(recursive: true);
    }
    return imgDir.path;
  }

  Future<File> saveImage(File sourceFile) async {
    final localPath = await _localPath;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final extension = p.extension(sourceFile.path);
    final fileName = 'skin_$timestamp$extension';
    final savedFile = await sourceFile.copy(p.join(localPath, fileName));
    return savedFile;
  }

  Future<void> deleteImage(String imagePath) async {
    final file = File(imagePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<bool> imageExists(String imagePath) async {
    return await File(imagePath).exists();
  }
}
