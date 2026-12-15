import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';
import '../models/disease.dart';

/// Quản lý kết nối SQLite, khởi tạo 4 bảng và nạp dữ liệu ban đầu từ `assets/diseases.json`.
class DatabaseHelper {
  DatabaseHelper._();

  /// Thể hiện singleton dùng chung toàn ứng dụng.
  static final DatabaseHelper instance = DatabaseHelper._();

  Database? _database;
  Future<Database>? _initializing;

  /// Trả về instance [Database] đã mở và sẵn sàng sử dụng.
  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    return _initializing ??= _openAndSeed();
  }

  /// Mở cơ sở dữ liệu SQLite, bật khóa ngoại và seed bảng `diseases` nếu đang trống.
  Future<Database> _openAndSeed() async {
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, AppConstants.databaseName);

      final db = await openDatabase(
        dbPath,
        version: AppConstants.databaseVersion,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
      );

      await _seedDiseasesIfEmpty(db);
      _database = db;
      return db;
    } finally {
      _initializing = null;
    }
  }

  /// Bật kiểm tra khóa ngoại mỗi lần mở kết nối SQLite.
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// Tạo 4 bảng theo đặc tả: `diseases`, `scans`, `detections`, `feedback`.
  Future<void> _onCreate(Database db, int version) async {
    // Danh mục bệnh + khuyến nghị (seed từ assets/diseases.json)
    await db.execute('''
      CREATE TABLE diseases (
        id INTEGER PRIMARY KEY,
        class_index INTEGER UNIQUE NOT NULL,
        label_en TEXT NOT NULL,
        name_vi TEXT NOT NULL,
        plant TEXT,
        is_healthy INTEGER DEFAULT 0,
        symptoms TEXT,
        treatment TEXT,
        prevention TEXT
      )
    ''');

    // Mỗi lần quét ảnh
    await db.execute('''
      CREATE TABLE scans (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        image_path TEXT NOT NULL,
        source TEXT,
        inference_ms INTEGER,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

    // Các khung phát hiện của mỗi lần quét
    await db.execute('''
      CREATE TABLE detections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
        disease_id INTEGER NOT NULL REFERENCES diseases(id),
        confidence REAL NOT NULL,
        x REAL,
        y REAL,
        w REAL,
        h REAL
      )
    ''');

    // Người dùng báo dự đoán sai
    await db.execute('''
      CREATE TABLE feedback (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
        predicted_disease_id INTEGER REFERENCES diseases(id),
        user_disease_id INTEGER REFERENCES diseases(id),
        note TEXT,
        status TEXT DEFAULT 'pending',
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_detections_scan_id ON detections(scan_id)',
    );
    await db.execute(
      'CREATE INDEX idx_feedback_status ON feedback(status)',
    );
  }

  /// Nạp dữ liệu 10 bệnh từ `assets/diseases.json` trong lần mở đầu tiên.
  Future<void> _seedDiseasesIfEmpty(Database db) async {
    final countResult = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM diseases',
    );
    final total = Sqflite.firstIntValue(countResult) ?? 0;
    if (total > 0) return;

    final rawJson = await rootBundle.loadString(AppConstants.diseasesAssetPath);
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    final diseases = decoded
        .map((item) => Disease.fromJson(item as Map<String, dynamic>))
        .toList();

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final disease in diseases) {
        batch.insert(
          'diseases',
          disease.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Đóng kết nối cơ sở dữ liệu khi không còn sử dụng.
  Future<void> close() async {
    final db = _database;
    _database = null;
    _initializing = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
