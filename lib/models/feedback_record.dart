import '../core/constants.dart';
import '../core/date_utils.dart';

/// Bản ghi phản hồi khi người dùng báo dự đoán sai, tương ứng bảng `feedback`.
class FeedbackRecord {
  /// ID khóa chính trong bảng `feedback` (`null` nếu chưa lưu vào DB).
  final int? id;

  /// ID lần quét tham chiếu `scans.id`.
  final int scanId;

  /// ID bệnh mà model đã dự đoán (có thể `null` nếu model không nhận diện được).
  final int? predictedDiseaseId;

  /// ID bệnh thực tế do người dùng chọn (`null` nghĩa là "Không rõ").
  final int? userDiseaseId;

  /// Ghi chú bổ sung của người dùng.
  final String? note;

  /// Trạng thái xử lý: `'pending'` (chờ xuất) hoặc `'exported'` (đã xuất).
  final String status;

  /// Thời điểm người dùng gửi phản hồi.
  final DateTime createdAt;

  /// Đường dẫn ảnh gắn với lần quét (tùy chọn, lấy qua JOIN khi xuất dữ liệu).
  final String? imagePath;

  /// Nhãn bệnh dự đoán (tùy chọn, lấy qua JOIN khi xuất CSV).
  final String? predictedLabel;

  /// Nhãn bệnh người dùng chọn (tùy chọn, lấy qua JOIN khi xuất CSV).
  final String? userLabel;

  const FeedbackRecord({
    this.id,
    required this.scanId,
    this.predictedDiseaseId,
    this.userDiseaseId,
    this.note,
    this.status = FeedbackStatus.pending,
    required this.createdAt,
    this.imagePath,
    this.predictedLabel,
    this.userLabel,
  });

  /// Kiểm tra phản hồi đang chờ xuất dữ liệu.
  bool get isPending => status == FeedbackStatus.pending;

  /// Kiểm tra phản hồi đã được xuất và chia sẻ.
  bool get isExported => status == FeedbackStatus.exported;

  /// Tạo [FeedbackRecord] từ bản ghi SQLite của bảng `feedback`.
  factory FeedbackRecord.fromMap(Map<String, dynamic> map) {
    return FeedbackRecord(
      id: map['id'] as int?,
      scanId: map['scan_id'] as int,
      predictedDiseaseId: map['predicted_disease_id'] as int?,
      userDiseaseId: map['user_disease_id'] as int?,
      note: map['note'] as String?,
      status: (map['status'] as String?) ?? FeedbackStatus.pending,
      createdAt: parseSqliteDateTime(map['created_at'] as String?),
      imagePath: map['image_path'] as String?,
      predictedLabel: map['predicted_label'] as String?,
      userLabel: map['user_label'] as String?,
    );
  }

  /// Chuyển đổi sang Map khớp cột bảng `feedback` để lưu vào SQLite.
  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'scan_id': scanId,
      'predicted_disease_id': predictedDiseaseId,
      'user_disease_id': userDiseaseId,
      'note': note,
      'status': status,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Tạo bản sao mới với các trường được cập nhật.
  FeedbackRecord copyWith({
    int? id,
    int? scanId,
    int? predictedDiseaseId,
    int? userDiseaseId,
    String? note,
    String? status,
    DateTime? createdAt,
    String? imagePath,
    String? predictedLabel,
    String? userLabel,
  }) {
    return FeedbackRecord(
      id: id ?? this.id,
      scanId: scanId ?? this.scanId,
      predictedDiseaseId: predictedDiseaseId ?? this.predictedDiseaseId,
      userDiseaseId: userDiseaseId ?? this.userDiseaseId,
      note: note ?? this.note,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      imagePath: imagePath ?? this.imagePath,
      predictedLabel: predictedLabel ?? this.predictedLabel,
      userLabel: userLabel ?? this.userLabel,
    );
  }

  @override
  String toString() =>
      'FeedbackRecord(id: $id, scanId: $scanId, status: $status)';
}
