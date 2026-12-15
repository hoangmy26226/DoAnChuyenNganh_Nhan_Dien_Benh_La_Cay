import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../models/detection.dart';

/// CustomPainter vẽ các khung phát hiện (bbox chuẩn hóa 0..1) và nhãn tiếng Việt lên ảnh.
class BboxPainter extends CustomPainter {
  /// Danh sách các khung phát hiện cần vẽ.
  final List<Detection> detections;

  /// Chỉ số khung đang được người dùng chọn để làm nổi bật (tùy chọn).
  final int? selectedIndex;

  const BboxPainter({
    required this.detections,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || detections.isEmpty) return;

    for (var i = 0; i < detections.length; i++) {
      final det = detections[i];
      final isSelected = selectedIndex == i;
      final isHealthy = det.disease?.isHealthy ?? false;
      final boxColor = isHealthy
          ? AppConstants.healthyBoxColor
          : AppConstants.diseaseBoxColor;

      final left = (det.x * size.width).clamp(0.0, size.width);
      final top = (det.y * size.height).clamp(0.0, size.height);
      final right = ((det.x + det.w) * size.width).clamp(0.0, size.width);
      final bottom = ((det.y + det.h) * size.height).clamp(0.0, size.height);

      final rect = Rect.fromLTRB(left, top, right, bottom);
      if (rect.width <= 1 || rect.height <= 1) continue;

      if (isSelected) {
        final fillPaint = Paint()
          ..color = boxColor.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill;
        canvas.drawRect(rect, fillPaint);
      }

      final strokePaint = Paint()
        ..color = boxColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 3.5 : 2.2;
      canvas.drawRect(rect, strokePaint);

      _drawLabel(canvas, size, rect, det, boxColor);
    }
  }

  /// Vẽ nhãn tên bệnh và phần trăm độ tin cậy gọn gàng, không tràn ra ngoài khung ảnh.
  void _drawLabel(
    Canvas canvas,
    Size canvasSize,
    Rect boxRect,
    Detection det,
    Color color,
  ) {
    final labelText = '${det.displayName} ${det.confidencePercent}%';
    final textPainter = TextPainter(
      text: TextSpan(
        text: labelText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: (canvasSize.width - 8).clamp(40.0, canvasSize.width));

    const paddingH = 6.0;
    const paddingV = 3.0;
    final tagWidth = textPainter.width + paddingH * 2;
    final tagHeight = textPainter.height + paddingV * 2;

    // Ưu tiên đặt nhãn ngay phía trên khung; nếu sát mép trên thì đẩy xuống trong khung.
    final preferredTop = boxRect.top - tagHeight - 2;
    final tagTop = preferredTop >= 0
        ? preferredTop
        : boxRect.top.clamp(0.0, (canvasSize.height - tagHeight).clamp(0.0, canvasSize.height));

    final tagLeft = boxRect.left.clamp(
      0.0,
      (canvasSize.width - tagWidth).clamp(0.0, canvasSize.width),
    );

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(tagLeft, tagTop, tagWidth, tagHeight),
      const Radius.circular(4),
    );
    final bgPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawRRect(bgRect, bgPaint);

    textPainter.paint(
      canvas,
      Offset(tagLeft + paddingH, tagTop + paddingV),
    );
  }

  @override
  bool shouldRepaint(covariant BboxPainter oldDelegate) {
    return oldDelegate.detections != detections ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}
