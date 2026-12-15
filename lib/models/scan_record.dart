import '../core/constants.dart';
import '../core/date_utils.dart';
import 'detection.dart';

/// Bản ghi một lần quét ảnh lá cà chua, tương ứng bảng `scans`.
class ScanRecord {
  /// ID khóa chính trong bảng `scans` (`null` nếu chưa lưu vào DB).
  final int? id;

  /// Đường dẫn tuyệt đối tới file ảnh lưu trong thư mục của ứng dụng.
  final String imagePath;

  /// Nguồn ảnh (`'camera'`, `'gallery'`, hoặc `'realtime'`).
  final String source;

  /// Thời gian chạy suy luận AI tính bằng mili-giây.
  final int? inferenceMs;

  /// Thời điểm tạo bản ghi quét.
  final DateTime createdAt;

  /// Danh sách khung phát hiện bệnh thuộc lần quét này.
  final List<Detection> detections;

  const ScanRecord({
    this.id,
    required this.imagePath,
    required this.source,
    this.inferenceMs,
    required this.createdAt,
    this.detections = const [],
  });

  /// Phát hiện có độ tin cậy cao nhất trong lần quét (hoặc `null` nếu rỗng).
  Detection? get primaryDetection {
    if (detections.isEmpty) return null;
    var best = detections.first;
    for (final item in detections.skip(1)) {
      if (item.confidence > best.confidence) {
        best = item;
      }
    }
    return best;
  }

  /// Tạo [ScanRecord] từ bản ghi SQLite của bảng `scans`.
  factory ScanRecord.fromMap(
    Map<String, dynamic> map, {
    List<Detection> detections = const [],
  }) {
    return ScanRecord(
      id: map['id'] as int?,
      imagePath: (map['image_path'] as String?) ?? '',
      source: (map['source'] as String?) ?? ScanSource.camera,
      inferenceMs: map['inference_ms'] as int?,
      createdAt: parseSqliteDateTime(map['created_at'] as String?),
      detections: detections,
    );
  }

  /// Chuyển đổi sang Map khớp cột bảng `scans` để lưu vào SQLite.
  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'image_path': imagePath,
      'source': source,
      'inference_ms': inferenceMs,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Tạo bản sao mới với các trường được cập nhật.
  ScanRecord copyWith({
    int? id,
    String? imagePath,
    String? source,
    int? inferenceMs,
    DateTime? createdAt,
    List<Detection>? detections,
  }) {
    return ScanRecord(
      id: id ?? this.id,
      imagePath: imagePath ?? this.imagePath,
      source: source ?? this.source,
      inferenceMs: inferenceMs ?? this.inferenceMs,
      createdAt: createdAt ?? this.createdAt,
      detections: detections ?? this.detections,
    );
  }

  @override
  String toString() =>
      'ScanRecord(id: $id, source: $source, detections: ${detections.length})';
}
