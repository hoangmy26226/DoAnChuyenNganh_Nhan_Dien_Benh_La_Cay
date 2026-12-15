/// Mô hình dữ liệu một loại bệnh (hoặc lá khỏe mạnh) tương ứng bảng `diseases`.
class Disease {
  /// ID khóa chính trong bảng `diseases`.
  final int id;

  /// Chỉ số lớp trùng với đầu ra của model (0..9).
  final int classIndex;

  /// Nhãn tiếng Anh gốc của model (khớp `assets/labels.txt`).
  final String labelEn;

  /// Tên bệnh tiếng Việt hiển thị cho người dùng.
  final String nameVi;

  /// Tên loại cây (mặc định: "Cà chua").
  final String plant;

  /// Đánh dấu lá khỏe mạnh (`true` khi `is_healthy == 1` trong SQLite).
  final bool isHealthy;

  /// Mô tả triệu chứng nhận biết trên lá.
  final String symptoms;

  /// Khuyến nghị cách xử lý khi cây bị bệnh.
  final String treatment;

  /// Biện pháp phòng ngừa tái phát.
  final String prevention;

  const Disease({
    required this.id,
    required this.classIndex,
    required this.labelEn,
    required this.nameVi,
    required this.plant,
    required this.isHealthy,
    required this.symptoms,
    required this.treatment,
    required this.prevention,
  });

  /// Tạo đối tượng [Disease] từ JSON trong `assets/diseases.json`.
  factory Disease.fromJson(Map<String, dynamic> json) {
    final classIndex = json['class_index'] as int;
    final rawHealthy = json['is_healthy'];
    final isHealthy = rawHealthy is bool
        ? rawHealthy
        : (rawHealthy is num ? rawHealthy.toInt() == 1 : false);

    return Disease(
      id: (json['id'] as int?) ?? (classIndex + 1),
      classIndex: classIndex,
      labelEn: (json['label_en'] as String?) ?? '',
      nameVi: (json['name_vi'] as String?) ?? '',
      plant: (json['plant'] as String?) ?? 'Cà chua',
      isHealthy: isHealthy,
      symptoms: (json['symptoms'] as String?) ?? '',
      treatment: (json['treatment'] as String?) ?? '',
      prevention: (json['prevention'] as String?) ?? '',
    );
  }

  /// Tạo đối tượng [Disease] từ bản ghi SQLite của bảng `diseases`.
  factory Disease.fromMap(Map<String, dynamic> map) {
    return Disease.fromJson(map);
  }

  /// Chuyển đổi sang Map khớp tên cột bảng `diseases` để lưu SQLite.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'class_index': classIndex,
      'label_en': labelEn,
      'name_vi': nameVi,
      'plant': plant,
      'is_healthy': isHealthy ? 1 : 0,
      'symptoms': symptoms,
      'treatment': treatment,
      'prevention': prevention,
    };
  }

  /// Tạo bản sao mới với các trường được cập nhật.
  Disease copyWith({
    int? id,
    int? classIndex,
    String? labelEn,
    String? nameVi,
    String? plant,
    bool? isHealthy,
    String? symptoms,
    String? treatment,
    String? prevention,
  }) {
    return Disease(
      id: id ?? this.id,
      classIndex: classIndex ?? this.classIndex,
      labelEn: labelEn ?? this.labelEn,
      nameVi: nameVi ?? this.nameVi,
      plant: plant ?? this.plant,
      isHealthy: isHealthy ?? this.isHealthy,
      symptoms: symptoms ?? this.symptoms,
      treatment: treatment ?? this.treatment,
      prevention: prevention ?? this.prevention,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Disease &&
        other.id == id &&
        other.classIndex == classIndex &&
        other.labelEn == labelEn &&
        other.nameVi == nameVi;
  }

  @override
  int get hashCode => Object.hash(id, classIndex, labelEn, nameVi);

  @override
  String toString() =>
      'Disease(id: $id, classIndex: $classIndex, nameVi: $nameVi)';
}
