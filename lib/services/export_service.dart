import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/constants.dart';
import '../data/scan_repository.dart';

/// Kết quả đóng gói và chia sẻ dữ liệu phản hồi.
class ExportResult {
  /// File zip vừa tạo chứa ảnh và `feedback.csv`.
  final File zipFile;

  /// Số bản ghi phản hồi ở trạng thái `pending` được đưa vào gói.
  final int exportedCount;

  /// Số file ảnh thực tế được đóng gói vào zip.
  final int imageCount;

  /// `true` nếu người dùng không hủy hộp thoại chia sẻ và trạng thái đã chuyển sang `exported`.
  final bool markedAsExported;

  const ExportResult({
    required this.zipFile,
    required this.exportedCount,
    required this.imageCount,
    required this.markedAsExported,
  });
}

/// Dịch vụ gom phản hồi `pending`, nén zip (ảnh + `feedback.csv`) và chia sẻ qua `share_plus`.
class ExportService {
  final ScanRepository _scanRepository;
  final Future<Directory> Function() _getTempDir;
  final Future<ShareResult> Function(ShareParams params) _shareFn;

  ExportService({
    ScanRepository? scanRepository,
    Future<Directory> Function()? getTempDir,
    Future<ShareResult> Function(ShareParams params)? shareFn,
  })  : _scanRepository = scanRepository ?? ScanRepository(),
        _getTempDir = getTempDir ?? getTemporaryDirectory,
        _shareFn = shareFn ?? SharePlus.instance.share;

  /// Đóng gói ảnh + `feedback.csv` cho các phản hồi `pending`, chia sẻ rồi cập nhật trạng thái `exported`.
  ///
  /// Trả về `null` nếu hiện không có phản hồi nào ở trạng thái `pending`.
  Future<ExportResult?> exportAndSharePendingFeedbacks() async {
    final pending = await _scanRepository.getPendingFeedbacks();
    if (pending.isEmpty) return null;

    final archive = Archive();
    final csvBuffer = StringBuffer()
      ..writeln('image_name,predicted_label,user_label,note');

    final addedImageNames = <String>{};
    var imageCount = 0;

    for (final item in pending) {
      final rawPath = item.imagePath ?? '';
      final baseName = rawPath.isNotEmpty
          ? p.basename(rawPath)
          : 'scan_${item.scanId}.jpg';
      final archiveImagePath = 'images/$baseName';

      if (rawPath.isNotEmpty && !addedImageNames.contains(archiveImagePath)) {
        final imageFile = File(rawPath);
        if (await imageFile.exists()) {
          final bytes = await imageFile.readAsBytes();
          archive.add(ArchiveFile.bytes(archiveImagePath, bytes));
          addedImageNames.add(archiveImagePath);
          imageCount++;
        }
      }

      final predicted = item.predictedLabel ?? '';
      final userLabel = item.userLabel ?? AppConstants.unknownDiseaseLabel;
      final note = item.note ?? '';

      csvBuffer.writeln(
        [
          _escapeCsv(baseName),
          _escapeCsv(predicted),
          _escapeCsv(userLabel),
          _escapeCsv(note),
        ].join(','),
      );
    }

    // Thêm UTF-8 BOM để mở trực tiếp trên Excel giữ đúng tiếng Việt có dấu.
    final csvBytes = <int>[
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(csvBuffer.toString()),
    ];
    archive.add(ArchiveFile.bytes('feedback.csv', csvBytes));

    final encodedZip = ZipEncoder().encode(archive);
    final tempDir = await _getTempDir();
    final zipPath = p.join(
      tempDir.path,
      'tomato_feedback_${DateTime.now().millisecondsSinceEpoch}.zip',
    );
    final zipFile = File(zipPath);
    await zipFile.writeAsBytes(encodedZip, flush: true);

    final shareResult = await _shareFn(
      ShareParams(
        files: [XFile(zipFile.path)],
        subject: 'Dữ liệu phản hồi nhận diện bệnh lá cà chua',
        text: 'Gói dữ liệu gồm ${pending.length} phản hồi và $imageCount ảnh.',
      ),
    );

    final shouldMarkExported =
        shareResult.status != ShareResultStatus.dismissed;
    if (shouldMarkExported) {
      final ids = pending
          .map((e) => e.id)
          .whereType<int>()
          .toList();
      await _scanRepository.markFeedbacksExported(ids);
    }

    return ExportResult(
      zipFile: zipFile,
      exportedCount: pending.length,
      imageCount: imageCount,
      markedAsExported: shouldMarkExported,
    );
  }

  /// Chuẩn hóa ô CSV theo RFC 4180 (bọc ngoặc kép nếu có dấu phẩy, ngoặc kép, xuống dòng).
  static String _escapeCsv(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }
}
