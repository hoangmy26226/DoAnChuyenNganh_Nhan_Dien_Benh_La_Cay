import 'package:material_ui/material_ui.dart';

import 'core/constants.dart';
import 'data/scan_repository.dart';
import 'screens/home_screen.dart';
import 'services/detector_service.dart';
import 'services/image_storage_service.dart';
import 'widgets/empty_state.dart';

/// Widget gốc của ứng dụng với theme xanh lá và Bottom Navigation (Quét | Lịch sử).
class TomatoApp extends StatefulWidget {
  final DetectorService detector;
  final ScanRepository scanRepository;
  final ImageStorageService imageStorageService;

  const TomatoApp({
    super.key,
    required this.detector,
    required this.scanRepository,
    required this.imageStorageService,
  });

  @override
  State<TomatoApp> createState() => _TomatoAppState();
}

class _TomatoAppState extends State<TomatoApp> {
  int _currentTabIndex = 0;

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
        body: _currentTabIndex == 0
            ? HomeScreen(
                detector: widget.detector,
                scanRepository: widget.scanRepository,
                imageStorageService: widget.imageStorageService,
              )
            : const EmptyState(
                icon: Icons.history,
                title: 'Màn Lịch sử đang được dựng ở Bước 5',
                subtitle: 'Các lần quét ở Bước 4 đã được lưu tự động vào SQLite.',
              ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentTabIndex,
          onDestinationSelected: (index) {
            setState(() {
              _currentTabIndex = index;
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
