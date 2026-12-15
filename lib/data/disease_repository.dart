import '../models/disease.dart';
import 'database_helper.dart';

/// Lớp truy xuất dữ liệu danh mục bệnh từ bảng `diseases`.
class DiseaseRepository {
  final DatabaseHelper _dbHelper;

  DiseaseRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  /// Lấy toàn bộ 10 lớp bệnh theo thứ tự `class_index` tăng dần.
  Future<List<Disease>> getAllDiseases() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'diseases',
      orderBy: 'class_index ASC',
    );
    return rows.map(Disease.fromMap).toList();
  }

  /// Tìm thông tin bệnh theo `class_index` đầu ra của model AI.
  Future<Disease?> getByClassIndex(int classIndex) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'diseases',
      where: 'class_index = ?',
      whereArgs: [classIndex],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Disease.fromMap(rows.first);
  }

  /// Tìm thông tin bệnh theo khóa chính `id`.
  Future<Disease?> getById(int id) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'diseases',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Disease.fromMap(rows.first);
  }

  /// Trả về bảng ánh xạ `class_index -> Disease` để tra cứu nhanh khi suy luận.
  Future<Map<int, Disease>> getMapByClassIndex() async {
    final diseases = await getAllDiseases();
    return {for (final d in diseases) d.classIndex: d};
  }

  /// Trả về bảng ánh xạ `id -> Disease` để ghép thông tin bệnh cho lịch sử quét.
  Future<Map<int, Disease>> getMapById() async {
    final diseases = await getAllDiseases();
    return {for (final d in diseases) d.id: d};
  }
}
