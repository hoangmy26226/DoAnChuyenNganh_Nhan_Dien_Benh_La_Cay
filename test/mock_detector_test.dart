import 'dart:io';

import 'package:dacn/core/constants.dart';
import 'package:dacn/models/disease.dart';
import 'package:dacn/services/mock_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleDiseases = <int, Disease>{
    0: const Disease(
      id: 1,
      classIndex: 0,
      labelEn: 'Bacterial Spot',
      nameVi: 'Bệnh đốm vi khuẩn',
      plant: 'Cà chua',
      isHealthy: false,
      symptoms: 'Đốm nhỏ',
      treatment: 'Ngắt lá bệnh',
      prevention: 'Luân canh',
    ),
    1: const Disease(
      id: 2,
      classIndex: 1,
      labelEn: 'Early Blight',
      nameVi: 'Bệnh đốm vòng (úa sớm)',
      plant: 'Cà chua',
      isHealthy: false,
      symptoms: 'Đốm vòng đồng tâm',
      treatment: 'Cắt bỏ lá bệnh',
      prevention: 'Tưới gốc',
    ),
    2: const Disease(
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
    3: const Disease(
      id: 4,
      classIndex: 3,
      labelEn: 'Late Blight',
      nameVi: 'Bệnh mốc sương (sương mai)',
      plant: 'Cà chua',
      isHealthy: false,
      symptoms: 'Vết úng nước',
      treatment: 'Nhổ bỏ cây bệnh nặng',
      prevention: 'Trồng thưa',
    ),
    7: const Disease(
      id: 8,
      classIndex: 7,
      labelEn: 'Septoria',
      nameVi: 'Bệnh đốm lá Septoria',
      plant: 'Cà chua',
      isHealthy: false,
      symptoms: 'Đốm tròn tâm xám',
      treatment: 'Ngắt lá bệnh',
      prevention: 'Dọn tàn dư',
    ),
  };

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mock_detector_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('MockDetector lọc ngưỡng >= 0.4, gắn Disease và chuẩn hóa bbox 0..1', () async {
    final imageFile = File('${tempDir.path}/leaf.jpg');
    await imageFile.writeAsBytes([1, 2, 3, 4]);

    final detector = MockDetector(
      preloadedDiseases: sampleDiseases,
      scenario: MockScenario.mixedDiseaseAndHealthy,
    );
    await detector.initialize();
    expect(detector.isInitialized, isTrue);

    final result = await detector.detect(imageFile);
    expect(result.inferenceMs, greaterThan(0));
    expect(result.detections.length, 2);
    expect(result.detections[0].confidence, 0.87);
    expect(result.detections[0].disease?.nameVi, 'Bệnh đốm vòng (úa sớm)');
    expect(result.detections[1].confidence, 0.64);
    expect(result.detections[1].disease?.isHealthy, isTrue);

    for (final det in result.detections) {
      expect(det.confidence, greaterThanOrEqualTo(AppConstants.confidenceThreshold));
      expect(det.x, inInclusiveRange(0.0, 1.0));
      expect(det.y, inInclusiveRange(0.0, 1.0));
      expect(det.w, inInclusiveRange(0.0, 1.0));
      expect(det.h, inInclusiveRange(0.0, 1.0));
    }

    await detector.dispose();
    expect(detector.isInitialized, isFalse);
  });

  test('MockDetector trả về rỗng khi không có box đạt ngưỡng 0.4', () async {
    final imageFile = File('${tempDir.path}/empty_pred.jpg');
    await imageFile.writeAsBytes([10, 20, 30]);

    final detector = MockDetector(
      preloadedDiseases: sampleDiseases,
      scenario: MockScenario.empty,
    );
    final result = await detector.detect(imageFile);
    expect(result.detections, isEmpty);
  });

  test('MockDetector báo lỗi khi file ảnh không tồn tại hoặc rỗng', () async {
    final detector = MockDetector(preloadedDiseases: sampleDiseases);
    final missingFile = File('${tempDir.path}/missing.jpg');
    await expectLater(
      () => detector.detect(missingFile),
      throwsA(isA<FileSystemException>()),
    );

    final emptyFile = File('${tempDir.path}/empty.jpg');
    await emptyFile.writeAsBytes(const []);
    await expectLater(
      () => detector.detect(emptyFile),
      throwsA(isA<FormatException>()),
    );
  });
}
