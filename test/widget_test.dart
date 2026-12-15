import 'dart:convert';
import 'dart:io';

import 'package:dacn/app.dart';
import 'package:dacn/core/constants.dart';
import 'package:dacn/data/disease_repository.dart';
import 'package:dacn/data/scan_repository.dart';
import 'package:dacn/models/detection.dart';
import 'package:dacn/models/disease.dart';
import 'package:dacn/models/feedback_record.dart';
import 'package:dacn/models/scan_record.dart';
import 'package:dacn/screens/feedback_screen.dart';
import 'package:dacn/screens/history_screen.dart';
import 'package:dacn/screens/result_screen.dart';
import 'package:dacn/services/export_service.dart';
import 'package:dacn/services/image_storage_service.dart';
import 'package:dacn/services/mock_detector.dart';
import 'package:dacn/widgets/bbox_painter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

class _FakeDiseaseRepository extends DiseaseRepository {
  final List<Disease> items;

  _FakeDiseaseRepository(this.items);

  @override
  Future<List<Disease>> getAllDiseases() async => items;
}

class _FakeScanRepository extends ScanRepository {
  final List<ScanRecord> savedScans = [];
  final List<FeedbackRecord> savedFeedbacks = [];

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
  Future<void> deleteScan(int scanId) async {
    savedScans.removeWhere((item) => item.id == scanId);
    savedFeedbacks.removeWhere((item) => item.scanId == scanId);
  }

  @override
  Future<FeedbackRecord> saveFeedback({
    required int scanId,
    int? predictedDiseaseId,
    int? userDiseaseId,
    String? note,
  }) async {
    final record = FeedbackRecord(
      id: savedFeedbacks.length + 1,
      scanId: scanId,
      predictedDiseaseId: predictedDiseaseId,
      userDiseaseId: userDiseaseId,
      note: (note == null || note.trim().isEmpty) ? null : note.trim(),
      status: FeedbackStatus.pending,
      createdAt: DateTime(2026, 12, 15, 11, 30),
      imagePath: savedScans
          .where((s) => s.id == scanId)
          .map((s) => s.imagePath)
          .firstOrNull,
      predictedLabel: 'Early Blight',
      userLabel: userDiseaseId == null ? null : 'Healthy',
    );
    savedFeedbacks.add(record);
    return record;
  }

  @override
  Future<int> countPendingFeedbacks() async =>
      savedFeedbacks.where((f) => f.isPending).length;

  @override
  Future<List<FeedbackRecord>> getPendingFeedbacks() async =>
      savedFeedbacks.where((f) => f.isPending).toList();

  @override
  Future<void> markFeedbacksExported(List<int> feedbackIds) async {
    for (var i = 0; i < savedFeedbacks.length; i++) {
      if (feedbackIds.contains(savedFeedbacks[i].id)) {
        savedFeedbacks[i] = savedFeedbacks[i].copyWith(
          status: FeedbackStatus.exported,
        );
      }
    }
  }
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

  testWidgets('Trang chủ hiển thị 3 nút hành động, thông báo cà chua và chuyển tab Lịch sử', (
    WidgetTester tester,
  ) async {
    final detector = MockDetector(
      preloadedDiseases: {1: earlyBlight, 2: healthy},
    );
    await detector.initialize();
    final scanRepo = _FakeScanRepository();
    final diseaseRepo = _FakeDiseaseRepository(const [earlyBlight, healthy]);

    await tester.pumpWidget(
      TomatoApp(
        detector: detector,
        diseaseRepository: diseaseRepo,
        scanRepository: scanRepo,
        imageStorageService: ImageStorageService(),
        exportService: ExportService(scanRepository: scanRepo),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chụp ảnh'), findsOneWidget);
    expect(find.text('Chọn từ thư viện'), findsOneWidget);
    expect(find.text('Quét thời gian thực'), findsOneWidget);
    expect(find.text(AppConstants.tomatoOnlyNotice), findsOneWidget);
    expect(find.text('Quét'), findsOneWidget);
    expect(find.text('Lịch sử'), findsOneWidget);

    await tester.tap(find.text('Lịch sử'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có lịch sử quét'), findsOneWidget);
  });

  testWidgets(
    'ResultScreen hiển thị bbox, chọn phát hiện để xem khuyến nghị và xử lý rỗng',
    timeout: const Timeout(Duration(seconds: 20)),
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

  testWidgets('FeedbackScreen lưu phản hồi và hiện thông báo cảm ơn', (
    WidgetTester tester,
  ) async {
    final diseaseRepo = _FakeDiseaseRepository(const [earlyBlight, healthy]);
    final scanRepo = _FakeScanRepository();
    final validScan = ScanRecord(
      id: 9,
      imagePath: '/tmp/leaf.jpg',
      source: ScanSource.camera,
      createdAt: DateTime(2026, 12, 15, 11, 30),
      detections: const [
        Detection(
          diseaseId: 2,
          classIndex: 1,
          confidence: 0.85,
          x: 0.1,
          y: 0.1,
          w: 0.4,
          h: 0.4,
          disease: earlyBlight,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FeedbackScreen(
                      scanRecord: validScan,
                      diseaseRepository: diseaseRepo,
                      scanRepository: scanRepo,
                    ),
                  ),
                );
              },
              child: const Text('Mở báo sai'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở báo sai'));
    await tester.pumpAndSettle();

    expect(find.text('Báo dự đoán sai'), findsOneWidget);
    expect(find.text('Bệnh đốm vòng (úa sớm) (85%)'), findsOneWidget);
    expect(find.text(AppConstants.unknownDiseaseLabel), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<int?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lá khỏe mạnh').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Lá bình thường');
    await tester.tap(find.text('Gửi'));
    await tester.pumpAndSettle();

    expect(scanRepo.savedFeedbacks.length, 1);
    expect(scanRepo.savedFeedbacks.first.scanId, 9);
    expect(scanRepo.savedFeedbacks.first.predictedDiseaseId, 2);
    expect(scanRepo.savedFeedbacks.first.userDiseaseId, 3);
    expect(scanRepo.savedFeedbacks.first.note, 'Lá bình thường');
    expect(scanRepo.savedFeedbacks.first.isPending, isTrue);
    expect(find.text(AppConstants.feedbackSuccessMessage), findsOneWidget);
  });

  testWidgets(
    'HistoryScreen hiển thị danh sách, xuất zip và vuốt xóa cả file ảnh',
    timeout: const Timeout(Duration(seconds: 20)),
    (WidgetTester tester) async {
      late Directory tempDir;
      late File imgFile;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('history_test_');
        imgFile = File('${tempDir.path}/scan_history.png');
        final sampleImg = img.Image(width: 8, height: 8);
        await imgFile.writeAsBytes(img.encodePng(sampleImg));
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
      });

      final scanRepo = _FakeScanRepository();
      final saved = await scanRepo.saveScan(
        imagePath: imgFile.path,
        source: ScanSource.gallery,
        inferenceMs: 40,
        detections: const [
          Detection(
            diseaseId: 2,
            classIndex: 1,
            confidence: 0.87,
            x: 0.1,
            y: 0.1,
            w: 0.5,
            h: 0.5,
            disease: earlyBlight,
          ),
        ],
      );
      await scanRepo.saveFeedback(
        scanId: saved.id!,
        predictedDiseaseId: 2,
        userDiseaseId: 3,
        note: 'Thử nghiệm xuất zip',
      );

      final exportService = ExportService(
        scanRepository: scanRepo,
        getTempDir: () async => tempDir,
        shareFn: (_) async => const ShareResult('ok', ShareResultStatus.success),
      );

      Future<void> pumpWithRealIo() async {
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HistoryScreen(
              scanRepository: scanRepo,
              diseaseRepository: _FakeDiseaseRepository(const [earlyBlight, healthy]),
              imageStorageService: ImageStorageService(),
              exportService: exportService,
            ),
          ),
        ),
      );
      await pumpWithRealIo();

      expect(find.text('Xuất dữ liệu phản hồi (1)'), findsOneWidget);
      expect(find.text('Bệnh đốm vòng (úa sớm)'), findsOneWidget);
      expect(find.text('87%'), findsOneWidget);

      await tester.tap(find.text('Xuất dữ liệu phản hồi (1)'));
      await pumpWithRealIo();
      expect(find.text('Xuất dữ liệu phản hồi (0)'), findsOneWidget);

      // Vuốt sang trái để xóa lịch sử và file ảnh.
      await tester.drag(
        find.byKey(ValueKey('scan_${saved.id}_${imgFile.path}')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Xóa lần quét này?'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Xóa'),
        ),
      );
      // Chờ Dismissible hoàn tất animation đóng để kích hoạt onDismissed, rồi chờ I/O xóa file.
      await tester.pumpAndSettle();
      await pumpWithRealIo();

      expect(scanRepo.savedScans, isEmpty);
      expect(find.text('Chưa có lịch sử quét'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await imgFile.exists(), isFalse);
      });
    },
  );
}
