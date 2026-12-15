import 'dart:io';

import 'package:dacn/data/database_helper.dart';
import 'package:dacn/services/tflite_detector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Test tích hợp chạy [TfliteDetector] trên TOÀN BỘ ảnh trong thư mục `test_images/`.
///
/// Chạy trên thiết bị/emulator bằng lệnh:
/// `flutter test integration_test/tflite_test_images_test.dart -d emulator-5554`
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Chạy TfliteDetector trên toàn bộ ảnh trong test_images/', (
    WidgetTester tester,
  ) async {
    await DatabaseHelper.instance.database;

    final detector = TfliteDetector();
    await detector.initialize();
    addTearDown(detector.dispose);

    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    const validExts = {'.jpg', '.jpeg', '.png', '.webp', '.bmp'};
    final imageAssets = manifest
        .listAssets()
        .where(
          (key) =>
              key.startsWith('test_images/') &&
              validExts.contains(p.extension(key).toLowerCase()),
        )
        .toList()
      ..sort();

    expect(
      imageAssets,
      isNotEmpty,
      reason: 'Không tìm thấy ảnh nào trong test_images/ (kiểm tra pubspec.yaml).',
    );

    final tempDir = await getTemporaryDirectory();
    final workDir = Directory(p.join(tempDir.path, 'batch_test_images'));
    if (await workDir.exists()) {
      await workDir.delete(recursive: true);
    }
    await workDir.create(recursive: true);

    debugPrint('=== BAT DAU CHAY TFLITE TREN ${imageAssets.length} ANH TEST ===');
    for (final assetKey in imageAssets) {
      final fileName = p.basename(assetKey);
      final data = await rootBundle.load(assetKey);
      final file = File(p.join(workDir.path, fileName));
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );

      final result = await detector.detect(file);
      final top3 = result.detections.take(3).toList();

      debugPrint(
        '[BATCH_RESULT] file=$fileName | inference_ms=${result.inferenceMs} | total=${result.detections.length}',
      );
      if (top3.isEmpty) {
        debugPrint('[BATCH_RESULT]   (khong co phat hien >= 0.4)');
      } else {
        for (var i = 0; i < top3.length; i++) {
          final d = top3[i];
          debugPrint(
            '[BATCH_RESULT]   #${i + 1}: ${d.displayName} (${d.disease?.labelEn ?? "class=${d.classIndex}"}) '
            '| conf=${(d.confidence * 100).toStringAsFixed(1)}% '
            '| bbox=[x=${d.x.toStringAsFixed(3)}, y=${d.y.toStringAsFixed(3)}, '
            'w=${d.w.toStringAsFixed(3)}, h=${d.h.toStringAsFixed(3)}]',
          );
        }
      }
    }
    debugPrint('=== KET THUC CHAY TFLITE TREN ${imageAssets.length} ANH TEST ===');
  });
}
