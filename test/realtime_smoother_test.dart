import 'package:dacn/models/detection.dart';
import 'package:dacn/screens/realtime_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Detection box({
    required int classIndex,
    required double x,
    required double y,
    double w = 0.3,
    double h = 0.3,
    double confidence = 0.85,
  }) {
    return Detection(
      classIndex: classIndex,
      confidence: confidence,
      x: x,
      y: y,
      w: w,
      h: h,
    );
  }

  test('RealtimeDetectionSmoother chỉ hiển thị sau >= 2 khung liên tiếp và giữ tối đa 300ms', () {
    final smoother = RealtimeDetectionSmoother(
      minConsecutiveFrames: 2,
      holdDuration: const Duration(milliseconds: 300),
    );
    final t0 = DateTime(2026, 12, 15, 12, 0, 0);

    // Khung 1: mới thấy lần đầu -> chưa hiển thị để chống nhiễu 1 khung.
    final frame1 = smoother.update([box(classIndex: 1, x: 0.2, y: 0.2)], now: t0);
    expect(frame1, isEmpty);

    // Khung 2 (sau 120ms): cùng lớp và chồng lấp cao -> xác nhận và hiển thị.
    final frame2 = smoother.update(
      [box(classIndex: 1, x: 0.22, y: 0.21, confidence: 0.9)],
      now: t0.add(const Duration(milliseconds: 120)),
    );
    expect(frame2.length, 1);
    expect(frame2.first.classIndex, 1);
    expect(frame2.first.confidence, closeTo(0.9, 1e-6));

    // Khung 3 (sau 320ms, cách khung 2 đúng 200ms <= 300ms): khung hụt -> vẫn giữ hộp cũ.
    final frame3 = smoother.update(
      const [],
      now: t0.add(const Duration(milliseconds: 320)),
    );
    expect(frame3.length, 1);
    expect(frame3.first.classIndex, 1);

    // Khung 4 (sau 450ms, cách khung 2 là 330ms > 300ms): hết thời gian giữ -> xóa hộp.
    final frame4 = smoother.update(
      const [],
      now: t0.add(const Duration(milliseconds: 450)),
    );
    expect(frame4, isEmpty);
  });

  test('RealtimeDetectionSmoother bỏ qua nhiễu 1 khung khác lớp và xóa sạch khi reset()', () {
    final smoother = RealtimeDetectionSmoother();
    final t0 = DateTime(2026, 12, 15, 12, 0, 0);

    smoother.update([box(classIndex: 2, x: 0.1, y: 0.1)], now: t0);
    final confirmed = smoother.update(
      [box(classIndex: 2, x: 0.11, y: 0.11)],
      now: t0.add(const Duration(milliseconds: 100)),
    );
    expect(confirmed.length, 1);
    expect(confirmed.first.classIndex, 2);

    // Nhiễu 1 khung ở lớp khác (class 5) trong khoảng < 300ms không được chen ngang hộp đã xác nhận.
    final withNoise = smoother.update(
      [box(classIndex: 5, x: 0.6, y: 0.6)],
      now: t0.add(const Duration(milliseconds: 250)),
    );
    expect(withNoise.length, 1);
    expect(withNoise.first.classIndex, 2);

    // Khi reset, trạng thái cũ bị xóa hoàn toàn.
    smoother.reset();
    final afterReset = smoother.update(
      const [],
      now: t0.add(const Duration(milliseconds: 260)),
    );
    expect(afterReset, isEmpty);
  });
}
