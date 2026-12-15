import 'dart:convert';

import 'package:dacn/core/constants.dart';
import 'package:dacn/main.dart';
import 'package:dacn/models/detection.dart';
import 'package:dacn/models/disease.dart';
import 'package:dacn/models/feedback_record.dart';
import 'package:dacn/models/scan_record.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    expect(diseases[2].isHealthy, isTrue);
    expect(diseases[2].nameVi, 'Lá khỏe mạnh');
  });

  test('Chuyển đổi toMap/fromMap cho Disease, Detection, ScanRecord, FeedbackRecord', () {
    const disease = Disease(
      id: 1,
      classIndex: 0,
      labelEn: 'Bacterial Spot',
      nameVi: 'Bệnh đốm vi khuẩn',
      plant: 'Cà chua',
      isHealthy: false,
      symptoms: 'Đốm nhỏ',
      treatment: 'Ngắt bỏ lá bệnh',
      prevention: 'Luân canh',
    );
    final parsedDisease = Disease.fromMap(disease.toMap());
    expect(parsedDisease, disease);

    const detection = Detection(
      id: 10,
      scanId: 5,
      diseaseId: 1,
      classIndex: 0,
      confidence: 0.85,
      x: 0.1,
      y: 0.2,
      w: 0.3,
      h: 0.4,
      disease: disease,
    );
    final parsedDetection = Detection.fromMap(
      detection.toMap(),
      disease: disease,
    );
    expect(parsedDetection.confidencePercent, 85);
    expect(parsedDetection.displayName, 'Bệnh đốm vi khuẩn');
    expect(parsedDetection.right, closeTo(0.4, 1e-9));
    expect(parsedDetection.bottom, closeTo(0.6, 1e-9));

    final scan = ScanRecord(
      id: 5,
      imagePath: '/tmp/leaf.jpg',
      source: ScanSource.camera,
      inferenceMs: 42,
      createdAt: DateTime(2026, 12, 15, 10, 0),
      detections: [parsedDetection],
    );
    final parsedScan = ScanRecord.fromMap(
      scan.toMap(),
      detections: [parsedDetection],
    );
    expect(parsedScan.primaryDetection?.confidence, 0.85);
    expect(parsedScan.source, ScanSource.camera);

    final feedback = FeedbackRecord(
      id: 2,
      scanId: 5,
      predictedDiseaseId: 1,
      userDiseaseId: null,
      note: 'Không rõ bệnh',
      createdAt: DateTime(2026, 12, 15, 10, 5),
    );
    final parsedFeedback = FeedbackRecord.fromMap(feedback.toMap());
    expect(parsedFeedback.isPending, isTrue);
    expect(parsedFeedback.userDiseaseId, isNull);
  });

  testWidgets('Màn hình Bước 2 hiển thị danh sách bệnh từ initialDiseases', (
    WidgetTester tester,
  ) async {
    const sampleDiseases = [
      Disease(
        id: 1,
        classIndex: 0,
        labelEn: 'Bacterial Spot',
        nameVi: 'Bệnh đốm vi khuẩn',
        plant: 'Cà chua',
        isHealthy: false,
        symptoms: 'Đốm nhỏ',
        treatment: 'Ngắt bỏ',
        prevention: 'Luân canh',
      ),
      Disease(
        id: 3,
        classIndex: 2,
        labelEn: 'Healthy',
        nameVi: 'Lá khỏe mạnh',
        plant: 'Cà chua',
        isHealthy: true,
        symptoms: 'Lá xanh đều',
        treatment: 'Không cần xử lý',
        prevention: 'Kiểm tra định kỳ',
      ),
    ];

    await tester.pumpWidget(const TomatoApp(initialDiseases: sampleDiseases));
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.appName), findsOneWidget);
    expect(find.text(AppConstants.tomatoOnlyNotice), findsOneWidget);
    expect(
      find.text('Bước 2 sẵn sàng: SQLite đã nạp 2 lớp bệnh'),
      findsOneWidget,
    );
    expect(find.text('Bệnh đốm vi khuẩn'), findsOneWidget);
    expect(find.text('Lá khỏe mạnh'), findsOneWidget);
  });
}
