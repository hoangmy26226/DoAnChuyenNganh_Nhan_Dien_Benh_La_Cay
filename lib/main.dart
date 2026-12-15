import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/constants.dart';
import 'data/database_helper.dart';
import 'data/disease_repository.dart';
import 'data/scan_repository.dart';
import 'services/detector_service.dart';
import 'services/export_service.dart';
import 'services/image_storage_service.dart';
import 'services/mock_detector.dart';
import 'services/tflite_detector.dart';

/// Cờ duy nhất chọn bộ nhận diện tại điểm khởi tạo:
/// - `false` (mặc định): dùng [TfliteDetector] với model thật `assets/models/best.tflite`.
/// - `true`: dùng [MockDetector] (chỉ dùng khi muốn thử UI nhanh ở chế độ debug).
const bool kUseMockDetector = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Khóa ứng dụng ở hướng dọc để đồng bộ hướng hiển thị và tọa độ bbox camera thời gian thực.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  // Khởi tạo SQLite và nạp danh mục 10 bệnh từ assets/diseases.json (nếu mở lần đầu).
  await DatabaseHelper.instance.database;

  final diseaseRepository = DiseaseRepository();
  final scanRepository = ScanRepository();

  DetectorService detector;
  String? startupWarning;

  if (kUseMockDetector) {
    detector = MockDetector(diseaseRepository: diseaseRepository);
    await detector.initialize();
  } else {
    final tfliteDetector = TfliteDetector(diseaseRepository: diseaseRepository);
    try {
      await tfliteDetector.initialize();
      detector = tfliteDetector;
    } catch (e) {
      debugPrint('[TFLITE ERROR] Không thể nạp model: $e');
      if (kDebugMode) {
        startupWarning =
            'Không thể nạp mô hình AI (${AppConstants.modelAssetPath}). '
            'Đang tạm dùng bộ nhận diện giả lập ở chế độ debug.\nChi tiết: $e';
        detector = MockDetector(diseaseRepository: diseaseRepository);
        await detector.initialize();
      } else {
        startupWarning =
            'Không thể nạp mô hình AI (${AppConstants.modelAssetPath}). '
            'Vui lòng kiểm tra lại file model.';
        detector = tfliteDetector;
      }
    }
  }

  runApp(
    TomatoApp(
      detector: detector,
      diseaseRepository: diseaseRepository,
      scanRepository: scanRepository,
      imageStorageService: ImageStorageService(),
      exportService: ExportService(scanRepository: scanRepository),
      startupWarning: startupWarning,
    ),
  );
}
