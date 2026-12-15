import 'dart:convert';
import 'dart:io';

import 'package:dacn/app.dart';
import 'package:dacn/core/constants.dart';
import 'package:dacn/data/scan_repository.dart';
import 'package:dacn/models/detection.dart';
import 'package:dacn/models/disease.dart';
import 'package:dacn/models/feedback_record.dart';
import 'package:dacn/models/scan_record.dart';
import 'package:dacn/screens/result_screen.dart';
import 'package:dacn/services/image_storage_service.dart';
import 'package:dacn/services/mock_detector.dart';
import 'package:dacn/widgets/bbox_painter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

class _FakeScanRepository extends ScanRepository {
  final List<ScanRecord> savedScans = [];

  @override
  Future<ScanRecord> saveScan({
    required String imagePath,
    required String source,
    int? inferenceMs,
    required List<Detection> detections,
  }) async {
    final record = ScanRecord(
      id: savedScans.length + 1,
      imagePath: imagePath,
      source: source,
      inferenceMs: inferenceMs,
      createdAt: DateTime(2026, 12, 15, 11, 20),
      detections: detections,
    );
    savedScans.add(record);
    return record;
  }

  @override
  Future<List<ScanRecord>> getAllScans() async => savedScans.reversed.toList();

  @override
  Future<int> countPendingFeedbacks() async => 0;

  @override
  Future<List<FeedbackRecord>> getPendingFeedbacks() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const earlyBlight = Disease(
    id: 2,
    classIndex: 1,
    labelEn: 'Early Blight',
    nameVi: 'Bệnh đốm vòng (úa sớm)',
    plant: 'Cà chua',
    isHealthy: false,
    symptoms: 'Đốm nâu có vòng đồng tâm',
    treatment: 'Cắt bỏ lá bệnh phía dưới',
    prevention: 'Luân canh, tưới gốc',
  );

  const healthy = Disease(
    id: 3,
    classIndex: 2,
    labelEn: 'Healthy',
    nameVi: 'Lá khỏe mạnh',
    plant: 'Cà chua',
    isHealthy: true,
    symptoms: 'Lá xanh đều',
    treatment: 'Không cần xử lý',
    prevention: 'Kiểm tra định kỳ',
  );

  test('Đọc assets diseases.json và labels.txt khớp 10 lớp theo thứ tự', () async {
    final rawJson = await rootBundle.loadString(AppConstants.diseasesAssetPath);
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    final diseases = decoded
        .map((e) => Disease.fromJson(e as Map<String, dynamic>))
        .toList();

    final rawLabels = await rootBundle.loadString(AppConstants.labelsAssetPath);
    final labels = rawLabels
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    expect(diseases.length, AppConstants.numClasses);
    expect(labels.length, AppConstants.numClasses);
    for (var i = 0; i < AppConstants.numClasses; i++) {
      expect(diseases[i].classIndex, i);
      expect(diseases[i].labelEn, labels[i]);
    }
  });

  testWidgets('Trang chủ hiển thị 3 nút hành động, thông báo cà chua và tab Lịch sử', (
    WidgetTester tester,
  ) async {
    final detector = MockDetector(
      preloadedDiseases: {1: earlyBlight, 2: healthy},
    );
    await detector.initialize();

    await tester.pumpWidget(
      TomatoApp(
        detector: detector,
        scanRepository: _FakeScanRepository(),
        imageStorageService: ImageStorageService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chụp ảnh'), findsOneWidget);
    expect(find.text('Chọn từ thư viện'), findsOneWidget);
    expect(find.text('Quét thời gian thực'), findsOneWidget);
    expect(find.text(AppConstants.tomatoOnlyNotice), findsOneWidget);
    expect(find.text('Quét'), findsOneWidget);
    expect(find.text('Lịch sử'), findsOneWidget);
  });

  testWidgets(
    'ResultScreen hiển thị bbox, chọn phát hiện để xem khuyến nghị và xử lý rỗng',
    timeout: const Timeout(Duration(seconds: 15)),
    (WidgetTester tester) async {
      late Directory tempDir;
      late File imgFile;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('result_test_');
        imgFile = File('${tempDir.path}/sample.png');
        final sampleImg = img.Image(width: 8, height: 6);
        await imgFile.writeAsBytes(img.encodePng(sampleImg));
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
      });

      final scanWithDetections = ScanRecord(
        id: 1,
        imagePath: imgFile.path,
        source: ScanSource.gallery,
        inferenceMs: 45,
        createdAt: DateTime(2026, 12, 15, 11, 25),
        detections: const [
          Detection(
            classIndex: 1,
            confidence: 0.87,
            x: 0.1,
            y: 0.1,
            w: 0.5,
            h: 0.5,
            disease: earlyBlight,
          ),
          Detection(
            classIndex: 2,
            confidence: 0.64,
            x: 0.5,
            y: 0.5,
            w: 0.3,
            h: 0.3,
            disease: healthy,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResultScreen(
            scanRecord: scanWithDetections,
            initialImageSize: const Size(640, 480),
          ),
        ),
      );
      await tester.pump();

      expect(find.text(AppConstants.tomatoOnlyNotice), findsOneWidget);
      expect(find.text('Phát hiện (2)'), findsOneWidget);
      expect(find.text('Bệnh đốm vòng (úa sớm)'), findsOneWidget);
      expect(find.text('Lá khỏe mạnh'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter is BboxPainter,
        ),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Đốm nâu có vòng đồng tâm'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Đốm nâu có vòng đồng tâm'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Lá khỏe mạnh'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Lá khỏe mạnh'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Lá xanh đều'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Lá xanh đều'), findsOneWidget);
      expect(find.text('Không cần xử lý'), findsOneWidget);

      final emptyScan = ScanRecord(
        id: 2,
        imagePath: imgFile.path,
        source: ScanSource.camera,
        inferenceMs: 30,
        createdAt: DateTime(2026, 12, 15, 11, 26),
        detections: const [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ResultScreen(
            scanRecord: emptyScan,
            initialImageSize: const Size(640, 480),
          ),
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text(AppConstants.noDetectionMessage),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(AppConstants.noDetectionMessage), findsOneWidget);
    },
  );
}
