import 'disease.dart';

/// Một khung phát hiện bệnh trên ảnh, tương ứng bảng `detections`.
///
/// Tọa độ khung giới hạn (`x`, `y`, `w`, `h`) luôn ở dạng chuẩn hóa `0..1`
/// theo tỉ lệ (`left`, `top`, `width`, `height`) trong ảnh gốc.
class Detection {
  /// ID khóa chính trong bảng `detections` (`null` nếu chưa lưu vào DB).
  final int? id;

  /// ID lần quét tham chiếu `scans.id` (`null` nếu chưa lưu vào DB).
  final int? scanId;

  /// ID bệnh tham chiếu `diseases.id` (`null` khi mới suy luận thô trước lúc ánh xạ DB).
  final int? diseaseId;

  /// Chỉ số lớp từ đầu ra model (0..9), dùng để đối chiếu với bảng `diseases`.
  final int classIndex;

  /// Độ tin cậy dự đoán trong khoảng `0..1`.
  final double confidence;

  /// Tọa độ cạnh trái của khung (chuẩn hóa `0..1`).
  final double x;

  /// Tọa độ cạnh trên của khung (chuẩn hóa `0..1`).
  final double y;

  /// Chiều rộng của khung (chuẩn hóa `0..1`).
  final double w;

  /// Chiều cao của khung (chuẩn hóa `0..1`).
  final double h;

  /// Thông tin bệnh tiếng Việt đi kèm (nạp từ bảng `diseases` để hiển thị UI).
  final Disease? disease;

  const Detection({
    this.id,
    this.scanId,
    this.diseaseId,
    required this.classIndex,
    required this.confidence,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.disease,
  });

  /// Tọa độ cạnh trái chuẩn hóa (`0..1`).
  double get left => x;

  /// Tọa độ cạnh trên chuẩn hóa (`0..1`).
  double get top => y;

  /// Chiều rộng chuẩn hóa (`0..1`).
  double get width => w;

  /// Chiều cao chuẩn hóa (`0..1`).
  double get height => h;

  /// Tọa độ cạnh phải chuẩn hóa (`0..1`).
  double get right => (x + w).clamp(0.0, 1.0);

  /// Tọa độ cạnh dưới chuẩn hóa (`0..1`).
  double get bottom => (y + h).clamp(0.0, 1.0);

  /// Phần trăm độ tin cậy làm tròn (0..100).
  int get confidencePercent => (confidence * 100).round();

  /// Tên hiển thị tiếng Việt (ưu tiên từ [disease], fallback theo [classIndex]).
  String get displayName => disease?.nameVi ?? 'Lớp #$classIndex';

  /// Tạo [Detection] từ bản ghi SQLite của bảng `detections`.
  factory Detection.fromMap(
    Map<String, dynamic> map, {
    Disease? disease,
  }) {
    final rawClassIndex = map['class_index'] as int?;
    return Detection(
      id: map['id'] as int?,
      scanId: map['scan_id'] as int?,
      diseaseId: map['disease_id'] as int?,
      classIndex: disease?.classIndex ?? rawClassIndex ?? 0,
      confidence: (map['confidence'] as num).toDouble(),
      x: ((map['x'] as num?) ?? 0).toDouble(),
      y: ((map['y'] as num?) ?? 0).toDouble(),
      w: ((map['w'] as num?) ?? 0).toDouble(),
      h: ((map['h'] as num?) ?? 0).toDouble(),
      disease: disease,
    );
  }

  /// Chuyển đổi sang Map khớp cột bảng `detections` để lưu vào SQLite.
  Map<String, dynamic> toMap() {
    final resolvedDiseaseId = diseaseId ?? disease?.id;
    return {
      if (id != null) 'id': id,
      if (scanId != null) 'scan_id': scanId,
      'disease_id': ?resolvedDiseaseId,
      'confidence': confidence,
      'x': x,
      'y': y,
      'w': w,
      'h': h,
    };
  }

  /// Tạo bản sao mới với các trường được cập nhật.
  Detection copyWith({
    int? id,
    int? scanId,
    int? diseaseId,
    int? classIndex,
    double? confidence,
    double? x,
    double? y,
    double? w,
    double? h,
    Disease? disease,
  }) {
    return Detection(
      id: id ?? this.id,
      scanId: scanId ?? this.scanId,
      diseaseId: diseaseId ?? this.diseaseId,
      classIndex: classIndex ?? this.classIndex,
      confidence: confidence ?? this.confidence,
      x: x ?? this.x,
      y: y ?? this.y,
      w: w ?? this.w,
      h: h ?? this.h,
      disease: disease ?? this.disease,
    );
  }

  @override
  String toString() =>
      'Detection(classIndex: $classIndex, confidence: ${confidence.toStringAsFixed(2)}, '
      'bbox: [$x, $y, $w, $h])';
}
