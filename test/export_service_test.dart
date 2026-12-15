import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dacn/core/constants.dart';
import 'package:dacn/data/scan_repository.dart';
import 'package:dacn/models/feedback_record.dart';
import 'package:dacn/services/export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

class _MockExportScanRepository extends ScanRepository {
  List<FeedbackRecord> pendingItems;
  List<int> exportedIds = [];

  _MockExportScanRepository(this.pendingItems);

  @override
  Future<List<FeedbackRecord>> getPendingFeedbacks() async => pendingItems;

  @override
  Future<void> markFeedbacksExported(List<int> feedbackIds) async {
    exportedIds.addAll(feedbackIds);
    pendingItems = pendingItems
        .where((item) => !feedbackIds.contains(item.id))
        .toList();
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('export_service_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('ExportService trả về null khi không có phản hồi pending', () async {
    final repo = _MockExportScanRepository(const []);
    final service = ExportService(
      scanRepository: repo,
      getTempDir: () async => tempDir,
      shareFn: (_) async => const ShareResult('', ShareResultStatus.success),
    );

    final result = await service.exportAndSharePendingFeedbacks();
    expect(result, isNull);
  });

  test('ExportService tạo zip gồm ảnh + feedback.csv và đánh dấu exported khi share xong', () async {
    final img1 = File('${tempDir.path}/scan_001.jpg');
    final img2 = File('${tempDir.path}/scan_002.jpg');
    await img1.writeAsBytes([1, 2, 3, 4, 5]);
    await img2.writeAsBytes([6, 7, 8, 9]);

    final repo = _MockExportScanRepository([
      FeedbackRecord(
        id: 11,
        scanId: 1,
        predictedDiseaseId: 2,
        userDiseaseId: 4,
        note: 'Đốm ướt, lan nhanh',
        createdAt: DateTime(2026, 12, 15, 11, 30),
        imagePath: img1.path,
        predictedLabel: 'Early Blight',
        userLabel: 'Late Blight',
      ),
      FeedbackRecord(
        id: 12,
        scanId: 2,
        predictedDiseaseId: 1,
        userDiseaseId: null,
        note: 'Có dấu "vệt trắng"',
        createdAt: DateTime(2026, 12, 15, 11, 31),
        imagePath: img2.path,
        predictedLabel: 'Bacterial Spot',
        userLabel: null,
      ),
    ]);

    ShareParams? capturedShare;
    final service = ExportService(
      scanRepository: repo,
      getTempDir: () async => tempDir,
      shareFn: (params) async {
        capturedShare = params;
        return const ShareResult('shared', ShareResultStatus.success);
      },
    );

    final result = await service.exportAndSharePendingFeedbacks();
    expect(result, isNotNull);
    expect(result!.exportedCount, 2);
    expect(result.imageCount, 2);
    expect(result.markedAsExported, isTrue);
    expect(repo.exportedIds, [11, 12]);
    expect(capturedShare?.files?.single.path, result.zipFile.path);

    // Giải nén zip để xác minh nội dung thực tế.
    final decodedArchive = ZipDecoder().decodeBytes(
      await result.zipFile.readAsBytes(),
    );
    final fileNames = decodedArchive.files.map((f) => f.name).toSet();
    expect(fileNames, contains('feedback.csv'));
    expect(fileNames, contains('images/scan_001.jpg'));
    expect(fileNames, contains('images/scan_002.jpg'));

    final csvEntry = decodedArchive.findFile('feedback.csv')!;
    final csvBytes = csvEntry.content as List<int>;
    // Bỏ 3 byte UTF-8 BOM trước khi decode.
    final csvText = utf8.decode(csvBytes.sublist(3));
    expect(csvText, contains('image_name,predicted_label,user_label,note'));
    expect(
      csvText,
      contains('scan_001.jpg,Early Blight,Late Blight,"Đốm ướt, lan nhanh"'),
    );
    expect(
      csvText,
      contains(
        'scan_002.jpg,Bacterial Spot,${AppConstants.unknownDiseaseLabel},"Có dấu ""vệt trắng"""',
      ),
    );
  });

  test('ExportService giữ status pending nếu người dùng hủy share sheet', () async {
    final img1 = File('${tempDir.path}/scan_003.jpg');
    await img1.writeAsBytes([10, 20, 30]);

    final repo = _MockExportScanRepository([
      FeedbackRecord(
        id: 21,
        scanId: 3,
        predictedDiseaseId: 2,
        userDiseaseId: 3,
        createdAt: DateTime(2026, 12, 15, 11, 35),
        imagePath: img1.path,
        predictedLabel: 'Early Blight',
        userLabel: 'Healthy',
      ),
    ]);

    final service = ExportService(
      scanRepository: repo,
      getTempDir: () async => tempDir,
      shareFn: (_) async => const ShareResult('', ShareResultStatus.dismissed),
    );

    final result = await service.exportAndSharePendingFeedbacks();
    expect(result, isNotNull);
    expect(result!.markedAsExported, isFalse);
    expect(repo.exportedIds, isEmpty);
  });
}
