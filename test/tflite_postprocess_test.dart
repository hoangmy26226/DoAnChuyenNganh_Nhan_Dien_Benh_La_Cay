import 'dart:typed_data';

import 'package:dacn/core/constants.dart';
import 'package:dacn/services/tflite_detector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Ghi một ô dự đoán vào tensor phẳng `[14, 8400]` tại chỉ số [anchorIndex].
void _putAnchor(
  Float32List tensor,
  int anchorIndex, {
  required double cx,
  required double cy,
  required double w,
  required double h,
  required int classIndex,
  required double score,
  int anchors = TfliteDetector.numAnchors,
}) {
  tensor[0 * anchors + anchorIndex] = cx;
  tensor[1 * anchors + anchorIndex] = cy;
  tensor[2 * anchors + anchorIndex] = w;
  tensor[3 * anchors + anchorIndex] = h;
  tensor[(4 + classIndex) * anchors + anchorIndex] = score;
}

void main() {
  test('Tiền xử lý letterbox 640x640 đệm 114 và xếp NCHW [1, 3, 640, 640] đúng kênh RGB', () {
    // Ảnh ngang 800x400 màu thuần (R=255, G=128, B=0) -> scale=0.8 -> 640x320, padTop=160, padLeft=0.
    final source = img.Image(width: 800, height: 400);
    img.fill(source, color: img.ColorRgb8(255, 128, 0));

    final pre = TfliteDetector.preprocessImage(source);
    expect(pre.meta.originalWidth, 800);
    expect(pre.meta.originalHeight, 400);
    expect(pre.meta.scale, closeTo(0.8, 1e-6));
    expect(pre.meta.padLeft, 0);
    expect(pre.meta.padTop, 160);
    expect(pre.tensor.length, 3 * 640 * 640);

    const plane = 640 * 640;
    const expectedPad = AppConstants.letterboxPadValue / 255.0;

    // Vùng đệm trên (y=10, x=10) phải mang màu đệm 114/255 ở cả 3 kênh.
    const padIdx = 10 * 640 + 10;
    expect(pre.tensor[0 * plane + padIdx], closeTo(expectedPad, 1e-5));
    expect(pre.tensor[1 * plane + padIdx], closeTo(expectedPad, 1e-5));
    expect(pre.tensor[2 * plane + padIdx], closeTo(expectedPad, 1e-5));

    // Vùng giữa ảnh (y=320, x=320) phải giữ đúng R=1.0, G≈128/255, B=0.0 theo thứ tự NCHW.
    const midIdx = 320 * 640 + 320;
    expect(pre.tensor[0 * plane + midIdx], closeTo(1.0, 1e-4));
    expect(pre.tensor[1 * plane + midIdx], closeTo(128.0 / 255.0, 1e-2));
    expect(pre.tensor[2 * plane + midIdx], closeTo(0.0, 1e-4));
  });

  test('Giải mã [1, 14, 8400] + NMS từng lớp (0.45) + NMS không phân biệt lớp (0.5)', () {
    final output = Float32List(14 * TfliteDetector.numAnchors);

    // 2 hộp chồng nhau mạnh (IoU > 0.45) cùng lớp 1 (Early Blight) -> giữ hộp 0.91.
    _putAnchor(
      output,
      10,
      cx: 320 / 640,
      cy: 320 / 640,
      w: 200 / 640,
      h: 200 / 640,
      classIndex: 1,
      score: 0.72,
    );
    _putAnchor(
      output,
      25,
      cx: 330 / 640,
      cy: 325 / 640,
      w: 200 / 640,
      h: 200 / 640,
      classIndex: 1,
      score: 0.91,
    );

    // 1 hộp chồng nhau mạnh (IoU >= 0.5) NHƯNG KHÁC lớp (class 2 - Healthy) -> bị NMS không phân biệt lớp loại.
    _putAnchor(
      output,
      40,
      cx: 325 / 640,
      cy: 320 / 640,
      w: 200 / 640,
      h: 200 / 640,
      classIndex: 2,
      score: 0.65,
    );

    // 1 hộp xa hẳn KHÁC lớp (class 7 - Septoria) -> vẫn được giữ cùng hộp class 1.
    _putAnchor(
      output,
      100,
      cx: 80 / 640,
      cy: 220 / 640,
      w: 80 / 640,
      h: 80 / 640,
      classIndex: 7,
      score: 0.55,
    );

    // 1 hộp dưới ngưỡng 0.4 -> bị loại.
    _putAnchor(
      output,
      200,
      cx: 500 / 640,
      cy: 320 / 640,
      w: 100 / 640,
      h: 100 / 640,
      classIndex: 3,
      score: 0.39,
    );

    // Ảnh gốc 800x400 -> scale 0.8, padLeft=0, padTop=160.
    const meta = LetterboxMeta(
      originalWidth: 800,
      originalHeight: 400,
      inputSize: 640,
      scale: 0.8,
      padLeft: 0,
      padTop: 160,
    );

    final decoded = TfliteDetector.decodeOutputTensor(output, meta: meta);
    expect(decoded.stats.hasOutOfRangeCoords, isFalse);

    // Hai hộp chồng nhau khác lớp chỉ giữ 1 (class 1, 0.91); hai hộp xa nhau khác lớp giữ cả hai (class 1 & class 7).
    expect(decoded.detections.length, 2);
    expect(decoded.detections[0].classIndex, 1);
    expect(decoded.detections[0].confidence, closeTo(0.91, 1e-5));
    expect(decoded.detections[1].classIndex, 7);
    expect(decoded.detections[1].confidence, closeTo(0.55, 1e-5));

    // Kiểm tra quy đổi tọa độ hộp 1 (cx=330, cy=325, w=200, h=200):
    // x1=230, y1=225, x2=430, y2=425 -> trừ padTop=160, chia 0.8 ->
    // origX1=287.5, origY1=81.25, origX2=537.5, origY2=331.25 -> chuẩn hóa /800, /400.
    final top = decoded.detections.first;
    expect(top.x, closeTo(287.5 / 800.0, 1e-4));
    expect(top.y, closeTo(81.25 / 400.0, 1e-4));
    expect(top.w, closeTo(250.0 / 800.0, 1e-4));
    expect(top.h, closeTo(250.0 / 400.0, 1e-4));
  });

  test('Cảnh báo hasOutOfRangeCoords khi tọa độ nằm ngoài khoảng 0..1.2 và vẫn kẹp bbox hợp lệ', () {
    final output = Float32List(14 * TfliteDetector.numAnchors);

    _putAnchor(
      output,
      5,
      cx: 1.25,
      cy: 0.5,
      w: 0.6,
      h: 0.5,
      classIndex: 3,
      score: 0.88,
    );

    const meta = LetterboxMeta(
      originalWidth: 640,
      originalHeight: 640,
      inputSize: 640,
      scale: 1.0,
      padLeft: 0,
      padTop: 0,
    );

    final decoded = TfliteDetector.decodeOutputTensor(output, meta: meta);
    expect(decoded.stats.hasOutOfRangeCoords, isTrue);
    expect(decoded.detections.length, 1);
    final box = decoded.detections.first;
    expect(box.x, inInclusiveRange(0.0, 1.0));
    expect(box.y, inInclusiveRange(0.0, 1.0));
    expect(box.w, inInclusiveRange(0.0, 1.0));
    expect(box.h, inInclusiveRange(0.0, 1.0));
  });

  test('Tiền xử lý YUV420: chuyển RGB, xoay sensorOrientation 90 độ và letterbox đệm 114', () {
    // Khung cảm biến gốc ngang 4x2 (width=4, height=2):
    // - Cột x=0..1, hàng y=0..1 (nửa trái): sáng trắng (Y=255, U=128, V=128 -> RGB 255,255,255)
    // - Cột x=2..3, hàng y=0..1 (nửa phải): tối đen   (Y=0,   U=128, V=128 -> RGB 0,0,0)
    // Khi xoay 90 độ theo chiều kim đồng hồ:
    // - Kích thước hiển thị thành 2x4 (portrait): nửa TRÊN (oy=0..1) là trắng, nửa DƯỚI (oy=2..3) là đen.
    const rawW = 4;
    const rawH = 2;
    final yBytes = Uint8List.fromList([
      255, 255, 0, 0,
      255, 255, 0, 0,
    ]);
    final uBytes = Uint8List.fromList([128, 128]);
    final vBytes = Uint8List.fromList([128, 128]);

    final pre = TfliteDetector.preprocessYuv420(
      yBytes: yBytes,
      uBytes: uBytes,
      vBytes: vBytes,
      width: rawW,
      height: rawH,
      yRowStride: rawW,
      uRowStride: rawW ~/ 2,
      vRowStride: rawW ~/ 2,
      sensorOrientation: 90,
      inputSize: 8,
    );

    // Sau xoay 90 độ: 2x4 -> scale = min(8/2, 8/4) = 2.0 -> newW=4, newH=8, padLeft=2, padTop=0.
    expect(pre.meta.originalWidth, 2);
    expect(pre.meta.originalHeight, 4);
    expect(pre.meta.scale, closeTo(2.0, 1e-6));
    expect(pre.meta.padLeft, 2);
    expect(pre.meta.padTop, 0);

    const plane = 8 * 8;
    const expectedPad = AppConstants.letterboxPadValue / 255.0;

    // Viền trái (x=0, y=2) phải là màu đệm 114/255.
    const padIdx = 2 * 8 + 0;
    expect(pre.tensor[0 * plane + padIdx], closeTo(expectedPad, 1e-5));
    expect(pre.tensor[1 * plane + padIdx], closeTo(expectedPad, 1e-5));
    expect(pre.tensor[2 * plane + padIdx], closeTo(expectedPad, 1e-5));

    // Nửa trên vùng ảnh (x=3, y=1) phải là màu trắng (1.0).
    const topIdx = 1 * 8 + 3;
    expect(pre.tensor[0 * plane + topIdx], closeTo(1.0, 1e-4));
    expect(pre.tensor[1 * plane + topIdx], closeTo(1.0, 1e-4));
    expect(pre.tensor[2 * plane + topIdx], closeTo(1.0, 1e-4));

    // Nửa dưới vùng ảnh (x=3, y=6) phải là màu đen (0.0).
    const bottomIdx = 6 * 8 + 3;
    expect(pre.tensor[0 * plane + bottomIdx], closeTo(0.0, 1e-4));
    expect(pre.tensor[1 * plane + bottomIdx], closeTo(0.0, 1e-4));
    expect(pre.tensor[2 * plane + bottomIdx], closeTo(0.0, 1e-4));
  });
}
