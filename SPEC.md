# ĐẶC TẢ APP: NHẬN DIỆN BỆNH LÁ CÀ CHUA (Flutter, Android)

> Agent đọc file này TRƯỚC TIÊN. Làm theo từng bước ở mục 9, mỗi bước phải chạy được
> (`flutter run`) rồi mới sang bước sau, và dừng báo cáo sau mỗi bước.

## 1. Mục tiêu
Người dùng chụp / chọn ảnh / mở camera quét lá cà chua. App phát hiện bệnh bằng object
detection (YOLO26n, 10 lớp), vẽ khung (bbox), hiển thị tên bệnh tiếng Việt, độ tin cậy,
khuyến nghị xử lý. Có nút "Dự đoán sai" để thu dữ liệu huấn luyện lại. Chạy offline.

## 2. Quy tắc chung
- Toàn bộ giao diện và nội dung dữ liệu bằng TIẾNG VIỆT (có dấu).
- Tên bảng, tên cột, tên biến trong code: tiếng Anh không dấu (snake_case / camelCase),
  kèm COMMENT tiếng Việt giải thích.
- State: dùng setState. KHÔNG dùng Provider / Bloc / Riverpod / GetX.
- Package: sqflite, path_provider, path, image_picker, camera, archive, share_plus,
  permission_handler, image. Suy luận: ưu tiên plugin `ultralytics_yolo` nếu hỗ trợ model
  này; nếu không thì dùng `tflite_flutter` và tự viết tiền/hậu xử lý.
- Ảnh lưu thành file trong thư mục app; DB chỉ lưu đường dẫn.
- Bbox luôn dạng chuẩn hóa 0..1 (left, top, width, height) trong ảnh gốc.
- Ngưỡng confidence hiển thị: 0.4 (hằng số trong `core/constants.dart`).
- Chỉ hỗ trợ lá cà chua: màn kết quả có dòng "Ứng dụng chỉ hỗ trợ lá cà chua".

## 3. Các file được cung cấp (đã có sẵn trong project)
| File | Vai trò |
|---|---|
| `SPEC.md` | File này: đặc tả toàn bộ. |
| `assets/diseases.json` | 10 bệnh, tiếng Việt: tên, triệu chứng, cách xử lý, phòng ngừa. Dùng để seed bảng `diseases`. `class_index` khớp đầu ra model, KHÔNG đổi thứ tự. |
| `assets/labels.txt` | 10 nhãn tiếng Anh theo đúng thứ tự index 0..9 của model. |
| `models/best.pt` | Model YOLO26n gốc (PyTorch). KHÔNG chạy được trên điện thoại. Dùng để export. |
| `assets/models/best.tflite` | Model chạy trên điện thoại (nếu chưa có thì làm bước 0). |
| `docs/tomato-yolov8n-yolo11n-yolo26n.ipynb` | Notebook train. Chỉ để tham khảo: imgsz=640, 10 lớp, thứ tự lớp. |
| `test_images/` | Vài ảnh lá cà chua để thử. |

## 4. Mô hình AI
- Kiến trúc YOLO26n, đầu vào 640x640 RGB, 10 lớp (xem `assets/labels.txt`).
- App KHÔNG tự "tiền xử lý" nếu chưa viết: agent phải viết hoặc dùng plugin để:
  1. Letterbox: resize giữ tỉ lệ về 640x640, đệm viền (màu 114).
  2. Chuyển sang RGB, chia 255.0 (float32), layout theo yêu cầu của file tflite.
  3. Hậu xử lý: đổi tọa độ về ảnh gốc, bỏ box có confidence < 0.4.
- Định dạng đầu ra phải KIỂM TRA THỰC TẾ trên file tflite (in shape của output tensor):
  - Nếu dạng end-to-end (khoảng [1, N, 6]: x1,y1,x2,y2,conf,class): không cần NMS.
  - Nếu dạng cổ điển (khoảng [1, 14, 8400]): phải tự giải mã và chạy NMS (IoU 0.45).
  Ghi shape thật vào comment trong `tflite_detector.dart`.

## 5. Cấu trúc thư mục lib/
```
lib/
├── main.dart                 # khởi tạo DB, chạy app
├── app.dart                  # theme (xanh lá), bottom navigation: Quét | Lịch sử
├── core/constants.dart       # ngưỡng 0.4, tên app, màu
├── models/                   # disease, detection, scan_record, feedback_record
├── data/
│   ├── database_helper.dart  # 4 bảng + seed diseases.json (lần mở đầu)
│   ├── disease_repository.dart
│   └── scan_repository.dart  # lưu scan, detections, feedback; truy vấn lịch sử
├── services/
│   ├── detector_service.dart # abstract: detect(File) và detectFrame(...)
│   ├── tflite_detector.dart  # bản thật (tiền xử lý, suy luận, hậu xử lý)
│   ├── mock_detector.dart    # dữ liệu giả, dùng khi chưa có model
│   ├── image_storage_service.dart
│   └── export_service.dart   # zip ảnh + CSV feedback pending, chia sẻ
├── screens/
│   ├── home_screen.dart
│   ├── result_screen.dart
│   ├── feedback_screen.dart
│   ├── history_screen.dart
│   └── realtime_screen.dart
└── widgets/
    ├── bbox_painter.dart     # CustomPainter vẽ khung + nhãn
    ├── disease_card.dart
    └── empty_state.dart
```

## 6. Cơ sở dữ liệu SQLite (nội dung tiếng Việt)
```sql
-- Danh mục bệnh + khuyến nghị (seed từ assets/diseases.json)
CREATE TABLE diseases (
  id INTEGER PRIMARY KEY,
  class_index INTEGER UNIQUE NOT NULL,   -- trùng index đầu ra model
  label_en TEXT NOT NULL,                -- nhãn tiếng Anh của model
  name_vi TEXT NOT NULL,                 -- tên bệnh tiếng Việt
  plant TEXT,                            -- loại cây
  is_healthy INTEGER DEFAULT 0,          -- 1 = lá khỏe
  symptoms TEXT,                         -- triệu chứng
  treatment TEXT,                        -- cách xử lý
  prevention TEXT                        -- phòng ngừa
);
-- Mỗi lần quét ảnh
CREATE TABLE scans (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  image_path TEXT NOT NULL,              -- đường dẫn ảnh trong thư mục app
  source TEXT,                           -- 'camera' | 'gallery' | 'realtime'
  inference_ms INTEGER,                  -- thời gian suy luận (ms)
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);
-- Các khung phát hiện của mỗi lần quét
CREATE TABLE detections (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
  disease_id INTEGER NOT NULL REFERENCES diseases(id),
  confidence REAL NOT NULL,              -- độ tin cậy 0..1
  x REAL, y REAL, w REAL, h REAL         -- bbox chuẩn hóa 0..1
);
-- Người dùng báo dự đoán sai
CREATE TABLE feedback (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
  predicted_disease_id INTEGER REFERENCES diseases(id),
  user_disease_id INTEGER REFERENCES diseases(id),  -- NULL = "Không rõ"
  note TEXT,                             -- ghi chú của người dùng
  status TEXT DEFAULT 'pending',         -- 'pending' | 'exported'
  created_at TEXT DEFAULT CURRENT_TIMESTAMP
);
```
Bật `PRAGMA foreign_keys = ON` khi mở DB.

## 7. Màn hình và chức năng
- **Trang chủ**: 3 nút "Chụp ảnh", "Chọn từ thư viện", "Quét thời gian thực". Dòng chú thích chỉ hỗ trợ lá cà chua.
- **Kết quả**: ảnh + bbox (đỏ/cam cho bệnh, xanh lá cho "Lá khỏe mạnh"), danh sách phát hiện (tên Việt, %). Chạm vào một phát hiện để xem triệu chứng, cách xử lý, phòng ngừa. Nếu không có phát hiện nào đạt ngưỡng: "Không nhận diện được, hãy chụp lại gần và rõ hơn". Nút "Dự đoán sai". Tự lưu scan + detections vào DB.
- **Báo sai**: dropdown 10 bệnh + "Không rõ", ô ghi chú, nút "Gửi". Ghi `feedback` status `pending`, báo "Đã ghi nhận, cảm ơn bạn".
- **Lịch sử**: danh sách scan (ảnh nhỏ, bệnh chính, thời gian), chạm để mở lại Kết quả, vuốt để xóa (xóa cả file ảnh). Nút "Xuất dữ liệu phản hồi": zip (ảnh + `feedback.csv` gồm tên ảnh, nhãn dự đoán, nhãn người dùng, ghi chú), chia sẻ bằng `share_plus`, sau đó đổi status thành `exported`.
- **Thời gian thực**: camera preview toàn màn hình, vẽ bbox + nhãn + % lên từng khung. Chạy suy luận trên khung hình mới nhất; BỎ khung khi suy luận trước chưa xong (không dồn hàng đợi); mục tiêu vài khung/giây là đủ. Hiển thị FPS/ms nhỏ ở góc. Nút "Chụp và lưu" để lưu khung hiện tại vào lịch sử. Xử lý đúng xoay ảnh (sensor orientation) để bbox khớp hình. Dùng chạy trên ĐIỆN THOẠI THẬT (emulator không có camera thật).

## 8. Xử lý lỗi
Từ chối quyền camera/ảnh → hướng dẫn mở Cài đặt. Ảnh lỗi/không đọc được → thông báo tiếng Việt. Model không nạp được → thông báo rõ và tự dùng `MockDetector` khi đang debug.

## 9. Các bước thực hiện (dừng báo cáo sau mỗi bước)
0. Kiểm tra môi trường: `flutter doctor`; project rỗng thì `flutter create .` ở thư mục gốc. Nếu `assets/models/best.tflite` chưa có: kiểm tra Python + ultralytics; nếu export TFLite lỗi trên Windows thì DỪNG và báo người dùng export trên Kaggle/Colab (`YOLO('best.pt').export(format='tflite', imgsz=640)`), không tự bịa model.
1. Thêm package, khai báo assets, tạo `core/` và `models/`.
2. `database_helper` + seed `diseases.json` + repositories. Viết thử vài dòng log kiểm tra có 10 bệnh.
3. `DetectorService` + `MockDetector`.
4. Trang chủ → Kết quả (có `BboxPainter`) → lưu scan.
5. Báo sai → Lịch sử → Xuất zip.
6. `TfliteDetector` với ảnh tĩnh: thử bằng ảnh trong `test_images/`, in shape output, đối chiếu kết quả hợp lý.
7. Màn Thời gian thực.
8. Hoàn thiện giao diện, xử lý lỗi, `flutter build apk`.
