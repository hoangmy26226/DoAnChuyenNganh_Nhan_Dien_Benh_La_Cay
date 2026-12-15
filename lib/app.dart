import 'package:material_ui/material_ui.dart';

import 'core/constants.dart';
import 'data/disease_repository.dart';
import 'data/scan_repository.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'services/detector_service.dart';
import 'services/export_service.dart';
import 'services/image_storage_service.dart';

/// Widget gốc của ứng dụng với theme xanh lá và Bottom Navigation (Quét | Lịch sử).
class TomatoApp extends StatefulWidget {
  final DetectorService detector;
  final DiseaseRepository diseaseRepository;
  final ScanRepository scanRepository;
  final ImageStorageService imageStorageService;
  final ExportService exportService;

  /// Cảnh báo hiển thị trên Trang chủ nếu có lỗi nạp model khi khởi động.
  final String? startupWarning;

  const TomatoApp({
    super.key,
    required this.detector,
    required this.diseaseRepository,
    required this.scanRepository,
    required this.imageStorageService,
    required this.exportService,
    this.startupWarning,
  });

  @override
  State<TomatoApp> createState() => _TomatoAppState();
}

class _TomatoAppState extends State<TomatoApp> {
  int _currentTabIndex = 0;
  int _historyRefreshToken = 0;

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
      home: Scaffold(
        appBar: AppBar(
          title: Text(
            _currentTabIndex == 0 ? AppConstants.appName : 'Lịch sử quét',
          ),
          backgroundColor: AppConstants.primaryGreen,
          foregroundColor: Colors.white,
        ),
        body: IndexedStack(
          index: _currentTabIndex,
          children: [
            HomeScreen(
              detector: widget.detector,
              diseaseRepository: widget.diseaseRepository,
              scanRepository: widget.scanRepository,
              imageStorageService: widget.imageStorageService,
              startupWarning: widget.startupWarning,
              onScanSaved: () {
                setState(() {
                  _historyRefreshToken++;
                });
              },
            ),
            HistoryScreen(
              scanRepository: widget.scanRepository,
              diseaseRepository: widget.diseaseRepository,
              imageStorageService: widget.imageStorageService,
              exportService: widget.exportService,
              refreshToken: _historyRefreshToken,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentTabIndex,
          onDestinationSelected: (index) {
            setState(() {
              _currentTabIndex = index;
              if (index == 1) {
                _historyRefreshToken++;
              }
            });
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.document_scanner_outlined),
              selectedIcon: Icon(Icons.document_scanner),
              label: 'Quét',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history),
              label: 'Lịch sử',
            ),
          ],
        ),
      ),
    );
  }
}
