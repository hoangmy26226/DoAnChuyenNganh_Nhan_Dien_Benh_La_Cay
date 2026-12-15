import 'dart:io';

import 'package:camera/camera.dart';

import '../models/detection.dart';

/// Kết quả của một lần chạy suy luận nhận diện bệnh lá cà chua.
class DetectionResult {
  /// Danh sách khung phát hiện đạt ngưỡng tin cậy, sắp xếp giảm dần theo confidence.
  final List<Detection> detections;

  /// Thời gian chạy suy luận (tính bằng mili-giây).
  final int inferenceMs;

  const DetectionResult({
    required this.detections,
    required this.inferenceMs,
  });
}

/// Giao diện trừu tượng cho bộ nhận diện bệnh lá cà chua (Mock hoặc TFLite thật).
abstract class DetectorService {
  /// Cho biết dịch vụ đã được khởi tạo và sẵn sàng suy luận hay chưa.
  bool get isInitialized;

  /// Khởi tạo model và nạp bảng ánh xạ thông tin bệnh từ SQLite.
  Future<void> initialize();

  /// Chạy suy luận trên một file ảnh tĩnh (camera hoặc thư viện).
  Future<DetectionResult> detect(File imageFile);

  /// Chạy suy luận trên một khung hình luồng camera trực tiếp.
  ///
  /// [sensorOrientation] là góc xoay cảm biến camera (0, 90, 180, 270 độ)
  /// để quy đổi bbox khớp hướng hiển thị thực tế.
  Future<DetectionResult> detectFrame(
    CameraImage image, {
    int sensorOrientation = 0,
  });

  /// Giải phóng tài nguyên model khi không còn sử dụng.
  Future<void> dispose();
}
