import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';

/// Kết quả kiểm tra và lưu ảnh vào bộ nhớ riêng của ứng dụng.
class StoredImageInfo {
  /// File ảnh đã được sao chép vào thư mục `scan_images`.
  final File file;

  /// Chiều rộng ảnh gốc (pixel).
  final int width;

  /// Chiều cao ảnh gốc (pixel).
  final int height;

  const StoredImageInfo({
    required this.file,
    required this.width,
    required this.height,
  });

  ui.Size get size => ui.Size(width.toDouble(), height.toDouble());
}

/// Dịch vụ lưu trữ, đọc kích thước và xóa file ảnh quét trong thư mục ứng dụng.
class ImageStorageService {
  /// Thư mục lưu toàn bộ ảnh đã quét.
  Future<Directory> _getScanImagesDir() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final targetDir = Directory(
      p.join(docsDir.path, AppConstants.scanImagesDirName),
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    return targetDir;
  }

  /// Kiểm tra file ảnh có đọc được không và sao chép vào thư mục lưu trữ lâu dài của app.
  Future<StoredImageInfo> saveScanImage(File sourceFile) async {
    if (!await sourceFile.exists()) {
      throw FileSystemException('Không tìm thấy file ảnh', sourceFile.path);
    }

    final bytes = await sourceFile.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('File ảnh rỗng hoặc không hợp lệ');
    }

    final size = await decodeImageSize(bytes);
    final dir = await _getScanImagesDir();
    final ext = p.extension(sourceFile.path).toLowerCase();
    final safeExt =
        (ext == '.png' || ext == '.jpg' || ext == '.jpeg' || ext == '.webp')
        ? ext
        : '.jpg';
    final fileName = 'scan_${DateTime.now().millisecondsSinceEpoch}$safeExt';
    final savedFile = File(p.join(dir.path, fileName));
    await savedFile.writeAsBytes(bytes, flush: true);

    return StoredImageInfo(
      file: savedFile,
      width: size.width.round(),
      height: size.height.round(),
    );
  }

  /// Lưu mảng byte ảnh (PNG/JPEG) thành file trong thư mục ứng dụng.
  Future<StoredImageInfo> saveImageBytes(
    Uint8List bytes, {
    String extension = '.jpg',
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('Dữ liệu ảnh rỗng');
    }
    final size = await decodeImageSize(bytes);
    final dir = await _getScanImagesDir();
    final fileName = 'scan_${DateTime.now().millisecondsSinceEpoch}$extension';
    final savedFile = File(p.join(dir.path, fileName));
    await savedFile.writeAsBytes(bytes, flush: true);

    return StoredImageInfo(
      file: savedFile,
      width: size.width.round(),
      height: size.height.round(),
    );
  }

  /// Đọc kích thước thực của ảnh từ file trên đĩa (phục vụ vẽ bbox chính xác).
  Future<ui.Size?> readImageSize(String imagePath) async {
    final file = File(imagePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return decodeImageSize(bytes);
  }

  /// Giải mã ảnh để xác minh tính hợp lệ và lấy kích thước pixel gốc.
  Future<ui.Size> decodeImageSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width.toDouble();
      final height = frame.image.height.toDouble();
      frame.image.dispose();
      codec.dispose();
      if (width <= 0 || height <= 0) {
        throw const FormatException('Kích thước ảnh không hợp lệ');
      }
      return ui.Size(width, height);
    } catch (e) {
      throw FormatException('Không thể đọc dữ liệu ảnh: $e');
    }
  }

  /// Xóa file ảnh khỏi bộ nhớ app khi người dùng xóa lịch sử quét.
  Future<void> deleteImage(String imagePath) async {
    if (imagePath.isEmpty) return;
    final file = File(imagePath);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
