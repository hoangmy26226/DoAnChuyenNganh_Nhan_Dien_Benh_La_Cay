import 'dart:io';

import 'package:camera/camera.dart';

import '../core/constants.dart';
import '../data/disease_repository.dart';
import '../models/detection.dart';
import '../models/disease.dart';
import 'detector_service.dart';

/// Kịch bản dữ liệu giả cho [MockDetector] phục vụ kiểm thử từng tình huống.
enum MockScenario {
  /// Xoay vòng qua nhiều tình huống thực tế (bệnh + lá khỏe, không phát hiện...).
  auto,

  /// Trả về cả lá bệnh (cam/đỏ) và lá khỏe mạnh (xanh lá).
  mixedDiseaseAndHealthy,

  /// Chỉ trả về bệnh lá cà chua.
  diseaseOnly,

  /// Chỉ trả về lá khỏe mạnh.
  healthyOnly,

  /// Không có phát hiện nào vượt ngưỡng 0.4.
  empty,
}

/// Bộ nhận diện giả lập dùng trong giai đoạn chưa có model TFLite (Bước 3–5)
/// hoặc làm phương án dự phòng khi nạp model thật thất bại ở chế độ debug.
class MockDetector implements DetectorService {
  final DiseaseRepository _diseaseRepository;
  final MockScenario scenario;

  Map<int, Disease> _diseaseMap = const {};
  bool _initialized = false;
  int _callCount = 0;

  MockDetector({
    DiseaseRepository? diseaseRepository,
    Map<int, Disease>? preloadedDiseases,
    this.scenario = MockScenario.auto,
  }) : _diseaseRepository = diseaseRepository ?? DiseaseRepository() {
    if (preloadedDiseases != null) {
      _diseaseMap = preloadedDiseases;
    }
  }

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    if (_diseaseMap.isEmpty) {
      _diseaseMap = await _diseaseRepository.getMapByClassIndex();
    }
    _initialized = true;
  }

  @override
  Future<DetectionResult> detect(File imageFile) async {
    if (!_initialized) {
      await initialize();
    }

    if (!await imageFile.exists()) {
      throw FileSystemException(
        'Không tìm thấy file ảnh để nhận diện',
        imageFile.path,
      );
    }
    final byteLength = await imageFile.length();
    if (byteLength <= 0) {
      throw const FormatException('File ảnh rỗng hoặc không hợp lệ');
    }

    final stopwatch = Stopwatch()..start();
    // Giả lập độ trễ ngắn giống thời gian suy luận thực tế trên thiết bị.
    await Future<void>.delayed(const Duration(milliseconds: 45));

    final rawCandidates = _buildMockDetections();
    final filtered = _filterAndEnrich(rawCandidates);
    stopwatch.stop();

    return DetectionResult(
      detections: filtered,
      inferenceMs: stopwatch.elapsedMilliseconds.clamp(25, 120),
    );
  }

  @override
  Future<DetectionResult> detectFrame(
    CameraImage image, {
    int sensorOrientation = 0,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final rawCandidates = _buildRawCandidatesForScenario(
      MockScenario.mixedDiseaseAndHealthy,
    );
    return DetectionResult(
      detections: _filterAndEnrich(rawCandidates),
      inferenceMs: 38,
    );
  }

  @override
  Future<void> dispose() async {
    _initialized = false;
  }

  /// Chọn danh sách khung giả lập theo kịch bản hiện tại.
  List<Detection> _buildMockDetections() {
    final activeScenario = switch (scenario) {
      MockScenario.auto => _nextAutoScenario(),
      _ => scenario,
    };
    return _buildRawCandidatesForScenario(activeScenario);
  }

  MockScenario _nextAutoScenario() {
    final index = _callCount % 4;
    _callCount++;
    return switch (index) {
      0 => MockScenario.mixedDiseaseAndHealthy,
      1 => MockScenario.diseaseOnly,
      2 => MockScenario.healthyOnly,
      _ => MockScenario.empty,
    };
  }

  List<Detection> _buildRawCandidatesForScenario(MockScenario target) {
    return switch (target) {
      MockScenario.auto || MockScenario.mixedDiseaseAndHealthy => const [
        // Bệnh đốm vòng (úa sớm) - class_index = 1
        Detection(
          classIndex: 1,
          confidence: 0.87,
          x: 0.12,
          y: 0.16,
          w: 0.56,
          h: 0.54,
        ),
        // Lá khỏe mạnh - class_index = 2 (để kiểm tra màu xanh lá khi hiển thị)
        Detection(
          classIndex: 2,
          confidence: 0.64,
          x: 0.52,
          y: 0.48,
          w: 0.36,
          h: 0.36,
        ),
        // Dự đoán dưới ngưỡng 0.4 để kiểm chứng bộ lọc ngưỡng tin cậy
        Detection(
          classIndex: 7,
          confidence: 0.29,
          x: 0.05,
          y: 0.65,
          w: 0.22,
          h: 0.22,
        ),
      ],
      MockScenario.diseaseOnly => const [
        // Bệnh mốc sương (sương mai) - class_index = 3
        Detection(
          classIndex: 3,
          confidence: 0.91,
          x: 0.18,
          y: 0.14,
          w: 0.62,
          h: 0.64,
        ),
        // Bệnh đốm lá Septoria - class_index = 7
        Detection(
          classIndex: 7,
          confidence: 0.54,
          x: 0.28,
          y: 0.44,
          w: 0.40,
          h: 0.35,
        ),
      ],
      MockScenario.healthyOnly => const [
        // Lá khỏe mạnh - class_index = 2
        Detection(
          classIndex: 2,
          confidence: 0.93,
          x: 0.15,
          y: 0.18,
          w: 0.68,
          h: 0.64,
        ),
      ],
      MockScenario.empty => const [
        // Toàn bộ ứng viên dưới ngưỡng 0.4 -> kích hoạt thông báo chụp lại
        Detection(
          classIndex: 0,
          confidence: 0.31,
          x: 0.25,
          y: 0.25,
          w: 0.40,
          h: 0.40,
        ),
      ],
    };
  }

  /// Lọc theo ngưỡng confidence >= 0.4, gắn thông tin [Disease] và sắp xếp giảm dần.
  List<Detection> _filterAndEnrich(List<Detection> raw) {
    final valid = raw
        .where((item) => item.confidence >= AppConstants.confidenceThreshold)
        .map((item) {
          final disease = _diseaseMap[item.classIndex];
          return item.copyWith(
            diseaseId: disease?.id,
            disease: disease,
          );
        })
        .toList();
    valid.sort((a, b) => b.confidence.compareTo(a.confidence));
    return valid;
  }
}
