import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';
import '../models/detection.dart';
import '../models/disease.dart';
import '../models/feedback_record.dart';
import '../models/scan_record.dart';
import 'database_helper.dart';

/// Lớp truy xuất và lưu trữ lịch sử quét, khung phát hiện và phản hồi người dùng.
class ScanRepository {
  final DatabaseHelper _dbHelper;

  ScanRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  /// Lưu một lần quét ảnh cùng toàn bộ danh sách khung phát hiện trong cùng transaction.
  Future<ScanRecord> saveScan({
    required String imagePath,
    required String source,
    int? inferenceMs,
    required List<Detection> detections,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    return db.transaction((txn) async {
      final scanId = await txn.insert('scans', {
        'image_path': imagePath,
        'source': source,
        'inference_ms': inferenceMs,
        'created_at': now.toIso8601String(),
      });

      final diseaseRows = await txn.query('diseases');
      final diseaseByClass = <int, Disease>{};
      final diseaseById = <int, Disease>{};
      for (final row in diseaseRows) {
        final d = Disease.fromMap(row);
        diseaseByClass[d.classIndex] = d;
        diseaseById[d.id] = d;
      }

      final savedDetections = <Detection>[];
      for (final det in detections) {
        final disease = det.disease ??
            (det.diseaseId != null
                ? diseaseById[det.diseaseId!]
                : diseaseByClass[det.classIndex]);
        if (disease == null) {
          throw StateError(
            'Không tìm thấy bệnh cho class_index=${det.classIndex}',
          );
        }

        final detectionId = await txn.insert('detections', {
          'scan_id': scanId,
          'disease_id': disease.id,
          'confidence': det.confidence,
          'x': det.x,
          'y': det.y,
          'w': det.w,
          'h': det.h,
        });

        savedDetections.add(
          det.copyWith(
            id: detectionId,
            scanId: scanId,
            diseaseId: disease.id,
            classIndex: disease.classIndex,
            disease: disease,
          ),
        );
      }

      return ScanRecord(
        id: scanId,
        imagePath: imagePath,
        source: source,
        inferenceMs: inferenceMs,
        createdAt: now,
        detections: savedDetections,
      );
    });
  }

  /// Lấy toàn bộ lịch sử quét (mới nhất trước) kèm các khung phát hiện và thông tin bệnh.
  Future<List<ScanRecord>> getAllScans() async {
    final db = await _dbHelper.database;
    final scanRows = await db.query(
      'scans',
      orderBy: 'created_at DESC, id DESC',
    );
    if (scanRows.isEmpty) return [];

    final detectionsByScan = await _loadDetectionsGroupedByScan(db);
    return scanRows.map((row) {
      final scanId = row['id'] as int;
      return ScanRecord.fromMap(
        row,
        detections: detectionsByScan[scanId] ?? const [],
      );
    }).toList();
  }

  /// Lấy chi tiết một lần quét theo `scanId` (hoặc `null` nếu không tồn tại).
  Future<ScanRecord?> getScanById(int scanId) async {
    final db = await _dbHelper.database;
    final scanRows = await db.query(
      'scans',
      where: 'id = ?',
      whereArgs: [scanId],
      limit: 1,
    );
    if (scanRows.isEmpty) return null;

    final detectionsByScan = await _loadDetectionsGroupedByScan(
      db,
      scanId: scanId,
    );
    return ScanRecord.fromMap(
      scanRows.first,
      detections: detectionsByScan[scanId] ?? const [],
    );
  }

  /// Xóa một bản ghi quét (bảng `detections` và `feedback` tự xóa theo `ON DELETE CASCADE`).
  Future<void> deleteScan(int scanId) async {
    final db = await _dbHelper.database;
    await db.delete(
      'scans',
      where: 'id = ?',
      whereArgs: [scanId],
    );
  }

  /// Lưu phản hồi dự đoán sai với trạng thái mặc định `'pending'`.
  Future<FeedbackRecord> saveFeedback({
    required int scanId,
    int? predictedDiseaseId,
    int? userDiseaseId,
    String? note,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final trimmedNote = note?.trim();

    final record = FeedbackRecord(
      scanId: scanId,
      predictedDiseaseId: predictedDiseaseId,
      userDiseaseId: userDiseaseId,
      note: (trimmedNote == null || trimmedNote.isEmpty) ? null : trimmedNote,
      status: FeedbackStatus.pending,
      createdAt: now,
    );

    final id = await db.insert('feedback', record.toMap());
    return record.copyWith(id: id);
  }

  /// Lấy danh sách phản hồi chưa xuất (`status = 'pending'`) kèm đường dẫn ảnh và nhãn.
  Future<List<FeedbackRecord>> getPendingFeedbacks() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT
        f.*,
        s.image_path AS image_path,
        pd.label_en AS predicted_label,
        ud.label_en AS user_label
      FROM feedback f
      INNER JOIN scans s ON s.id = f.scan_id
      LEFT JOIN diseases pd ON pd.id = f.predicted_disease_id
      LEFT JOIN diseases ud ON ud.id = f.user_disease_id
      WHERE f.status = ?
      ORDER BY f.created_at ASC, f.id ASC
    ''', [FeedbackStatus.pending]);

    return rows.map(FeedbackRecord.fromMap).toList();
  }

  /// Đếm số phản hồi đang chờ xuất.
  Future<int> countPendingFeedbacks() async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM feedback WHERE status = ?',
      [FeedbackStatus.pending],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Đánh dấu danh sách phản hồi đã xuất zip thành công (`status = 'exported'`).
  Future<void> markFeedbacksExported(List<int> feedbackIds) async {
    if (feedbackIds.isEmpty) return;
    final db = await _dbHelper.database;
    final placeholders = List.filled(feedbackIds.length, '?').join(', ');
    await db.rawUpdate(
      'UPDATE feedback SET status = ? WHERE id IN ($placeholders)',
      [FeedbackStatus.exported, ...feedbackIds],
    );
  }

  /// Nạp các bản ghi `detections` kèm thông tin `diseases`, gom nhóm theo `scan_id`.
  Future<Map<int, List<Detection>>> _loadDetectionsGroupedByScan(
    Database db, {
    int? scanId,
  }) async {
    final whereClause = scanId != null ? 'WHERE d.scan_id = ?' : '';
    final args = scanId != null ? [scanId] : <Object?>[];

    final rows = await db.rawQuery('''
      SELECT
        d.id AS det_id,
        d.scan_id AS det_scan_id,
        d.disease_id AS det_disease_id,
        d.confidence AS det_confidence,
        d.x AS det_x,
        d.y AS det_y,
        d.w AS det_w,
        d.h AS det_h,
        dis.id AS dis_id,
        dis.class_index AS dis_class_index,
        dis.label_en AS dis_label_en,
        dis.name_vi AS dis_name_vi,
        dis.plant AS dis_plant,
        dis.is_healthy AS dis_is_healthy,
        dis.symptoms AS dis_symptoms,
        dis.treatment AS dis_treatment,
        dis.prevention AS dis_prevention
      FROM detections d
      INNER JOIN diseases dis ON dis.id = d.disease_id
      $whereClause
      ORDER BY d.confidence DESC
    ''', args);

    final grouped = <int, List<Detection>>{};
    for (final row in rows) {
      final disease = Disease(
        id: row['dis_id'] as int,
        classIndex: row['dis_class_index'] as int,
        labelEn: (row['dis_label_en'] as String?) ?? '',
        nameVi: (row['dis_name_vi'] as String?) ?? '',
        plant: (row['dis_plant'] as String?) ?? 'Cà chua',
        isHealthy: ((row['dis_is_healthy'] as num?) ?? 0).toInt() == 1,
        symptoms: (row['dis_symptoms'] as String?) ?? '',
        treatment: (row['dis_treatment'] as String?) ?? '',
        prevention: (row['dis_prevention'] as String?) ?? '',
      );

      final detection = Detection(
        id: row['det_id'] as int?,
        scanId: row['det_scan_id'] as int?,
        diseaseId: row['det_disease_id'] as int?,
        classIndex: disease.classIndex,
        confidence: (row['det_confidence'] as num).toDouble(),
        x: ((row['det_x'] as num?) ?? 0).toDouble(),
        y: ((row['det_y'] as num?) ?? 0).toDouble(),
        w: ((row['det_w'] as num?) ?? 0).toDouble(),
        h: ((row['det_h'] as num?) ?? 0).toDouble(),
        disease: disease,
      );

      final key = row['det_scan_id'] as int;
      grouped.putIfAbsent(key, () => []).add(detection);
    }

    return grouped;
  }
}
