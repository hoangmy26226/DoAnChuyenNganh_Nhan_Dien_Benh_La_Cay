import 'package:material_ui/material_ui.dart';

import 'core/constants.dart';
import 'data/database_helper.dart';
import 'data/disease_repository.dart';
import 'models/disease.dart';
import 'services/mock_detector.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Khởi tạo SQLite và nạp danh mục bệnh trước khi chạy app.
  await DatabaseHelper.instance.database;
  final diseases = await DiseaseRepository().getAllDiseases();

  final detector = MockDetector();
  await detector.initialize();
  debugPrint(
    '[STEP 3 CHECK] MockDetector initialized=${detector.isInitialized}, diseases=${diseases.length}',
  );

  runApp(TomatoApp(initialDiseases: diseases));
}

/// Ứng dụng tạm ở Bước 3 trước khi dựng luồng màn hình chính ở Bước 4.
class TomatoApp extends StatelessWidget {
  final List<Disease>? initialDiseases;

  const TomatoApp({super.key, this.initialDiseases});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppConstants.primaryGreen,
        ),
        useMaterial3: true,
      ),
      home: _Step3CheckScreen(diseases: initialDiseases ?? const []),
    );
  }
}

class _Step3CheckScreen extends StatelessWidget {
  final List<Disease> diseases;

  const _Step3CheckScreen({required this.diseases});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.eco,
                size: 56,
                color: AppConstants.primaryGreen,
              ),
              const SizedBox(height: 12),
              Text(
                'Bước 3 sẵn sàng: MockDetector & ${diseases.length} lớp bệnh',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                AppConstants.tomatoOnlyNotice,
                style: TextStyle(color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
