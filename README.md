# Nhận diện bệnh lá cà chua (Tomato Leaf Disease Detection)

Ứng dụng di động Android viết bằng **Flutter** giúp phát hiện và khoanh vùng bệnh trên **lá cà chua** hoàn toàn **offline** bằng mô hình học sâu **YOLO26n** (TFLite / LiteRT).

## 1. Giới thiệu tính năng

- **Nhận diện ảnh tĩnh**: Chụp ảnh trực tiếp hoặc chọn ảnh từ thư viện; mô hình vẽ khung phát hiện (bbox), tên bệnh tiếng Việt, độ tin cậy (%) và hiển thị **triệu chứng, cách xử lý, phòng ngừa** cho từng bệnh.
- **Quét thời gian thực (Realtime)**: Mở luồng camera trực tiếp (`YUV420`), chạy tiền xử lý + suy luận TFLite trên **worker isolate** (giữ sống suốt phiên quét, tự bỏ khung khi bận để không đơ UI), làm mượt chống nhấp nháy (`>= 2` khung liên tiếp, giữ hộp cũ `~300ms`), hiển thị `FPS | ms` ở góc và nút **Chụp và lưu** để lưu vào lịch sử.
- **10 lớp nhận diện** (theo đúng thứ tự `assets/labels.txt` và `assets/diseases.json`):
  0. `Bacterial Spot` — Bệnh đốm vi khuẩn
  1. `Early Blight` — Bệnh đốm vòng (úa sớm)
  2. `Healthy` — Lá khỏe mạnh
  3. `Late Blight` — Bệnh mốc sương (sương mai)
  4. `Leaf Miner` — Sâu vẽ bùa
  5. `Leaf Mold` — Bệnh mốc lá
  6. `Mosaic Virus` — Bệnh khảm lá do virus
  7. `Septoria` — Bệnh đốm lá Septoria
  8. `Spider Mites` — Nhện đỏ hại lá
  9. `Yellow Leaf Curl Virus` — Bệnh xoăn vàng lá do virus
- **Lịch sử & Báo dự đoán sai**: Lưu tự động lịch sử quét và phát hiện vào SQLite (`sqflite`), vuốt để xóa (xóa cả file ảnh), gửi phản hồi **Dự đoán sai** (chọn 10 bệnh hoặc "Không rõ" + ghi chú) và **Xuất dữ liệu phản hồi** thành file `.zip` (`feedback.csv` + ảnh) để chia sẻ và huấn luyện lại mô hình.

## 2. Ảnh chụp màn hình

> *(Chèn ảnh chụp màn hình thực tế từ điện thoại vào thư mục `docs/screenshots/` rồi cập nhật đường dẫn bên dưới)*

| Trang chủ | Kết quả nhận diện | Quét thời gian thực |
| :---: | :---: | :---: |
| *(Chỗ trống: `docs/screenshots/home.png`)* | *(Chỗ trống: `docs/screenshots/result.png`)* | *(Chỗ trống: `docs/screenshots/realtime.png`)* |

| Báo dự đoán sai | Lịch sử quét & Xuất ZIP |
| :---: | :---: |
| *(Chỗ trống: `docs/screenshots/feedback.png`)* | *(Chỗ trống: `docs/screenshots/history.png`)* |

## 3. Yêu cầu & Cài đặt môi trường

- **Flutter SDK**: `>= 3.50.0` (Dart SDK `^3.14.0`).
- **Android Studio / Android SDK**: `compileSdk = 37`, JDK `17` trở lên.
- **Thiết bị chạy thử**: Điện thoại Android thật (bật USB Debugging) hoặc Android Emulator (API 24+).
- **Lưu ý dung lượng ổ đĩa (Windows)**: Nếu ổ `C:` ít dung lượng trống, nên cấu hình biến môi trường `GRADLE_USER_HOME`, `PUB_CACHE`, `TEMP`, `TMP` sang ổ `D:` và/hoặc tạo directory junction `C:\DACN\build -> D:\dacn_build`.

Cài đặt thư viện phụ thuộc:

```bash
flutter pub get
```

## 4. Cách chạy và đóng gói

### Kiểm tra mã nguồn & chạy unit/widget test

```bash
flutter analyze
flutter test
```

### Chạy ứng dụng trên thiết bị / emulator

```bash
flutter devices
flutter run -d <device_id>
```

> **Ghi chú phát triển**: Cờ chọn bộ nhận diện nằm duy nhất tại `kUseMockDetector` trong `lib/main.dart` (mặc định `false` để dùng `TfliteDetector` với `assets/models/best.tflite`). Nếu nạp model lỗi ở chế độ debug, app sẽ hiển thị cảnh báo tiếng Việt và tạm chuyển về `MockDetector`.

### Build file APK release

```bash
flutter build apk --release
```

*(Nếu máy tính ít RAM trống khi chạy song song Android Studio + Emulator, có thể chạy trực tiếp Gradle với giới hạn bộ nhớ:)*

```powershell
.\android\gradlew.bat -p .\android assembleRelease --max-workers=1 `
  -Pkotlin.compiler.execution.strategy=in-process `
  -Pkotlin.incremental=false `
  -Ptarget-platform=android-arm,android-arm64,android-x64 `
  "-Dorg.gradle.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=768m -XX:ReservedCodeCacheSize=256m" `
  --no-daemon
```

File APK đầu ra nằm tại: `build/app/outputs/flutter-apk/app-release.apk`.

## 5. Cấu trúc thư mục

```text
C:\DACN
├── assets/
│   ├── diseases.json            # Danh mục 10 bệnh (tiếng Việt: triệu chứng, xử lý, phòng ngừa)
│   ├── labels.txt               # 10 nhãn tiếng Anh khớp class_index 0..9
│   ├── icon/                    # Icon ứng dụng Android (foreground + full icon)
│   └── models/
│       └── best.tflite          # Mô hình YOLO26n đã export sang TFLite (chạy offline)
├── docs/
│   └── tomato-yolov8n-yolo11n-yolo26n.ipynb  # Notebook huấn luyện tham khảo
├── integration_test/
│   └── tflite_test_images_test.dart          # Integration test chạy TfliteDetector trên test_images/
├── lib/
│   ├── main.dart                # Điểm khởi chạy: mở SQLite, nạp TfliteDetector/MockDetector
│   ├── app.dart                 # Theme xanh lá Material 3, Bottom Navigation (Quét | Lịch sử)
│   ├── core/
│   │   ├── constants.dart       # Ngưỡng confidence 0.4, NMS, màu sắc, hằng số dùng chung
│   │   └── date_utils.dart      # Định dạng ngày giờ tiếng Việt
│   ├── models/                  # Disease, Detection, ScanRecord, FeedbackRecord
│   ├── data/
│   │   ├── database_helper.dart # SQLite 4 bảng + seed diseases.json (PRAGMA foreign_keys = ON)
│   │   ├── disease_repository.dart
│   │   └── scan_repository.dart # Lưu/đọc/xóa scan, detections, feedback
│   ├── services/
│   │   ├── detector_service.dart      # Interface detect(File) và detectFrame(CameraImage)
│   │   ├── tflite_detector.dart       # Suy luận TFLite trong worker isolate + tiền/hậu xử lý
│   │   ├── mock_detector.dart         # Bộ nhận diện giả lập dùng cho test/debug
│   │   ├── image_storage_service.dart # Lưu/xóa ảnh quét trong bộ nhớ ứng dụng
│   │   └── export_service.dart        # Đóng gói ZIP (ảnh + feedback.csv) và chia sẻ
│   ├── screens/
│   │   ├── home_screen.dart     # Trang chủ (Chụp ảnh, Thư viện, Quét thời gian thực)
│   │   ├── result_screen.dart   # Kết quả nhận diện + BboxPainter + khuyến nghị xử lý
│   │   ├── realtime_screen.dart # Quét camera trực tiếp YUV420 + làm mượt + Chụp và lưu
│   │   ├── feedback_screen.dart # Báo dự đoán sai (10 bệnh + "Không rõ" + ghi chú)
│   │   └── history_screen.dart  # Lịch sử quét, vuốt xóa, xuất ZIP phản hồi
│   └── widgets/
│       ├── bbox_painter.dart    # CustomPainter vẽ khung bbox chuẩn hóa 0..1 + nhãn
│       ├── disease_card.dart    # Thẻ hiển thị bệnh và phần trăm tin cậy
│       └── empty_state.dart     # Giao diện trạng thái trống
├── models/
│   └── best.pt                  # Trọng số PyTorch gốc sau huấn luyện
├── test/                        # Unit test & widget test (17 test cases)
├── test_images/                 # Ảnh lá cà chua mẫu để kiểm thử (không đóng gói vào APK)
├── pubspec.yaml
└── SPEC.md                      # Đặc tả chi tiết dự án
```

## 6. Cách export model từ `best.pt` sang `best.tflite`

Nên export trên **Kaggle** hoặc **Google Colab** (môi trường Linux có sẵn Python/PyTorch/LiteRT):

```python
!pip install -q ultralytics
from ultralytics import YOLO

model = YOLO("best.pt")
model.export(format="tflite", imgsz=640)
```

Sau khi export, lấy file `best_float32.tflite` trong thư mục `best_saved_model/`, đổi tên thành `best.tflite` và chép vào `assets/models/best.tflite`.

### Thông số tensor đã đo thực tế trên `assets/models/best.tflite`

Đo trực tiếp khi nạp qua `tflite_flutter 0.12.1` (LiteRT 1.4.0) trên Android:

| Tensor | Shape | Kiểu dữ liệu | Ghi chú định dạng |
|---|---|---|---|
| **Đầu vào (Input)** | `[1, 3, 640, 640]` | `float32` | **NCHW** (`[batch, channel(RGB), y, x]`), letterbox giữ tỉ lệ về 640×640 với màu đệm `114`, chuẩn hóa `/ 255.0`. |
| **Đầu ra (Output)** | `[1, 14, 8400]` | `float32` | `14 = 4 (cx, cy, w, h) + 10 điểm lớp`; không có objectness, không có NMS sẵn. Tọa độ `(cx, cy, w, h)` ở dạng **chuẩn hóa `0..1`** theo khung 640×640. |

**Pipeline hậu xử lý trong `lib/services/tflite_detector.dart`**:
1. Với mỗi ô `i` trong `8400`, truy cập kênh `c` tại chỉ số `c * 8400 + i`, chọn lớp có điểm cao nhất trong kênh `4..13` và giữ nếu `confidence >= 0.4`.
2. Chạy **NMS theo từng lớp** (`IoU > 0.45`), sau đó chạy thêm **NMS không phân biệt lớp** (`IoU >= 0.5`) để chỉ giữ hộp điểm cao hơn khi hai lớp khác nhau chồng lấp cùng một vùng lá.
3. Trừ đệm letterbox, chia tỉ lệ `scale`, kẹp vào khung ảnh gốc (sau xoay EXIF / `sensorOrientation`) và chuẩn hóa bbox `0..1`.

## 7. Hạn chế đã biết

- **Phạm vi cây trồng**: Ứng dụng chỉ hỗ trợ **lá cà chua** (10 lớp trong `assets/labels.txt`). Khi đưa ảnh lá cây khác hoặc vật thể ngoài phạm vi, kết quả không đáng tin cậy.
- **Điều kiện chụp ảnh**: Ảnh bị mờ rung, thiếu sáng, ngược sáng, lá quá xa/nhỏ hoặc nhiều lá chồng chéo có thể làm giảm độ tin cậy xuống dưới ngưỡng `0.4`.
- **Quét thời gian thực & phần cứng**: Suy luận chạy trên CPU bằng TFLite (~2 FPS trên Android Emulator; nhanh hơn trên điện thoại thật tùy SoC). Vì việc kiểm thử tự động thực hiện trên camera ảo của emulator, cần kiểm tra thêm độ khớp bbox trực tiếp trên **điện thoại Android thật** khi hướng camera vào lá cà chua ngoài đời thực.
- **Nền tảng hỗ trợ**: Hiện chỉ cấu hình và kiểm thử cho **Android** (chưa cấu hình build iOS).
- **Khuyến nghị xử lý bệnh**: Thông tin triệu chứng, cách xử lý và phòng ngừa trong `assets/diseases.json` mang tính tham khảo nông nghiệp cơ bản, không thay thế tư vấn kỹ sư nông nghiệp tại thực địa.
