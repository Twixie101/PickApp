import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;

class ImageCompressor {
  static Future<String> compress(
    File file, {
    int maxWidth = 1024,
    int maxHeight = 1024,
    int quality = 85,
  }) async {
    final bytes = await file.readAsBytes();
    final image = img.decodeImage(bytes);

    if (image == null) return file.path;

    // Resize if needed
    img.Image resizedImage = image;
    if (image.width > maxWidth || image.height > maxHeight) {
      resizedImage = img.copyResize(
        image,
        width: maxWidth,
        height: maxHeight,
        maintainAspect: true,
      );
    }

    // Compress
    final compressedBytes = img.encodeJpg(resizedImage, quality: quality);

    // Save to temp file
    final tempDir =
        !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)
        ? Directory.systemTemp
        : await getTemporaryDirectory();
    final fileName =
        '${path.basenameWithoutExtension(file.path)}_compressed.jpg';
    final outputPath = path.join(tempDir.path, fileName);
    await File(outputPath).writeAsBytes(compressedBytes);

    return outputPath;
  }
}
