import 'package:material_ui/material_ui.dart';

import 'core/constants.dart';
import 'data/database_helper.dart';
import 'data/disease_repository.dart';
import 'data/scan_repository.dart';
import 'models/disease.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Khởi tạo SQLite và seed 10 bệnh từ assets/diseases.json trong lần mở đầu tiên.
  await DatabaseHelper.instance.database;

  // Log kiểm tra Bước 2: xác nhận bảng diseases có đủ 10 bệnh và truy vấn repository.
  final diseases = await DiseaseRepository().getAllDiseases();
  debugPrint('[DB CHECK] Tong so benh trong SQLite: ${diseases.length}');
  for (final disease in diseases) {
    debugPrint(
      '[DB CHECK] class=${disease.classIndex} | ${disease.labelEn} -> ${disease.nameVi}',
    );
  }
  final scanRepo = ScanRepository();
  final scans = await scanRepo.getAllScans();
  final pendingFeedbacks = await scanRepo.countPendingFeedbacks();
  debugPrint(
    '[DB CHECK] scans=${scans.length}, pendingFeedbacks=$pendingFeedbacks',
  );

  runApp(TomatoApp(initialDiseases: diseases));
}

/// Ứng dụng nền tảng ở Bước 2 để kiểm tra khởi tạo SQLite, seed dữ liệu và repository.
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
      home: _Step2DbCheckScreen(initialDiseases: initialDiseases),
    );
  }
}

class _Step2DbCheckScreen extends StatefulWidget {
  final List<Disease>? initialDiseases;

  const _Step2DbCheckScreen({this.initialDiseases});

  @override
  State<_Step2DbCheckScreen> createState() => _Step2DbCheckScreenState();
}

class _Step2DbCheckScreenState extends State<_Step2DbCheckScreen> {
  List<Disease> _diseases = const [];
  bool _loading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialDiseases != null) {
      _diseases = widget.initialDiseases!;
      _loading = false;
    } else {
      _loadFromDb();
    }
  }

  Future<void> _loadFromDb() async {
    try {
      final list = await DiseaseRepository().getAllDiseases();
      if (!mounted) return;
      setState(() {
        _diseases = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Lỗi truy vấn SQLite: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_errorMessage!, textAlign: TextAlign.center),
                  ),
                )
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      color: AppConstants.lightGreenSurface,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bước 2 sẵn sàng: SQLite đã nạp ${_diseases.length} lớp bệnh',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppConstants.primaryGreen,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            AppConstants.tomatoOnlyNotice,
                            style: TextStyle(color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        itemCount: _diseases.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = _diseases[index];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: item.isHealthy
                                  ? AppConstants.healthyBoxColor
                                  : AppConstants.diseaseBoxColor,
                              foregroundColor: Colors.white,
                              child: Text('${item.classIndex}'),
                            ),
                            title: Text(item.nameVi),
                            subtitle: Text(item.labelEn),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
