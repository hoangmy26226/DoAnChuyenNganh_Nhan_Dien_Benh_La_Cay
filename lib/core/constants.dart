import 'dart:ui';

/// Hằng số cấu hình dùng chung toàn ứng dụng.
class AppConstants {
  AppConstants._();

  /// Tên hiển thị của ứng dụng.
  static const String appName = 'Nhận diện bệnh lá cà chua';

  /// Thông báo phạm vi hỗ trợ hiển thị ở Trang chủ và Kết quả.
  static const String tomatoOnlyNotice = 'Ứng dụng chỉ hỗ trợ lá cà chua';

  /// Thông báo khi không có khung phát hiện nào đạt ngưỡng tin cậy.
  static const String noDetectionMessage =
      'Không nhận diện được, hãy chụp lại gần và rõ hơn';

  /// Thông báo sau khi người dùng gửi phản hồi dự đoán sai.
  static const String feedbackSuccessMessage = 'Đã ghi nhận, cảm ơn bạn';

  /// Nhãn lựa chọn khi người dùng không biết bệnh thực tế.
  static const String unknownDiseaseLabel = 'Không rõ';

  /// Ngưỡng độ tin cậy tối thiểu để hiển thị khung phát hiện (SPEC mục 2).
  static const double confidenceThreshold = 0.4;

  /// Ngưỡng IoU cho Non-Maximum Suppression từng lớp.
  static const double nmsIouThreshold = 0.45;

  /// Ngưỡng IoU cho lượt NMS không phân biệt lớp sau NMS từng lớp.
  static const double classAgnosticNmsIouThreshold = 0.5;

  /// Kích thước ảnh đầu vào vuông (640x640) của model YOLO26n.
  static const int modelInputSize = 640;

  /// Giá trị màu xám dùng để đệm viền letterbox (RGB: 114, 114, 114).
  static const int letterboxPadValue = 114;

  /// Tổng số lớp của model nhận diện bệnh lá cà chua.
  static const int numClasses = 10;

  /// Đường dẫn file JSON danh mục bệnh dùng để seed SQLite.
  static const String diseasesAssetPath = 'assets/diseases.json';

  /// Đường dẫn file nhãn tiếng Anh tương ứng với class_index 0..9.
  static const String labelsAssetPath = 'assets/labels.txt';

  /// Đường dẫn file model TFLite dùng để suy luận offline trên thiết bị.
  static const String modelAssetPath = 'assets/models/best.tflite';

  /// Tên file cơ sở dữ liệu SQLite cục bộ.
  static const String databaseName = 'tomato_leaf_disease.db';

  /// Phiên bản schema cơ sở dữ liệu SQLite.
  static const int databaseVersion = 1;

  /// Tên thư mục con lưu ảnh chụp/quét trong bộ nhớ riêng của app.
  static const String scanImagesDirName = 'scan_images';

  /// Màu xanh lá chủ đạo cho theme của ứng dụng.
  static const Color primaryGreen = Color(0xFF2E7D32);

  /// Màu xanh lá phụ trợ cho các thành phần nhấn.
  static const Color secondaryGreen = Color(0xFF43A047);

  /// Màu nền xanh nhạt dịu mắt.
  static const Color lightGreenSurface = Color(0xFFF1F8E9);

  /// Màu khung bbox khi phát hiện "Lá khỏe mạnh".
  static const Color healthyBoxColor = Color(0xFF2E7D32);

  /// Màu khung bbox khi phát hiện lá bị bệnh.
  static const Color diseaseBoxColor = Color(0xFFE65100);

  /// Màu cảnh báo / lỗi.
  static const Color errorColor = Color(0xFFC62828);
}

/// Nguồn ảnh của mỗi lần quét lưu trong cột `scans.source`.
class ScanSource {
  ScanSource._();

  /// Ảnh chụp từ camera bằng image_picker.
  static const String camera = 'camera';

  /// Ảnh chọn từ thư viện thiết bị.
  static const String gallery = 'gallery';

  /// Ảnh chụp lưu từ màn hình quét thời gian thực.
  static const String realtime = 'realtime';
}

/// Trạng thái xử lý phản hồi lưu trong cột `feedback.status`.
class FeedbackStatus {
  FeedbackStatus._();

  /// Phản hồi mới ghi nhận, chưa xuất zip.
  static const String pending = 'pending';

  /// Phản hồi đã được đóng gói zip và chia sẻ.
  static const String exported = 'exported';
}
