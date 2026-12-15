import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/database_helper.dart';
import 'data/disease_repository.dart';
import 'data/scan_repository.dart';
import 'services/export_service.dart';
import 'services/image_storage_service.dart';
import 'services/mock_detector.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Khởi tạo SQLite và nạp danh mục 10 bệnh từ assets/diseases.json (nếu mở lần đầu).
  await DatabaseHelper.instance.database;

  final diseaseRepository = DiseaseRepository();
  final scanRepository = ScanRepository();
  final detector = MockDetector(diseaseRepository: diseaseRepository);
  await detector.initialize();

  runApp(
    TomatoApp(
      detector: detector,
      diseaseRepository: diseaseRepository,
      scanRepository: scanRepository,
      imageStorageService: ImageStorageService(),
      exportService: ExportService(scanRepository: scanRepository),
    ),
  );
}
