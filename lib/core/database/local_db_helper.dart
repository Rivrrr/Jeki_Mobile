import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class LocalDbHelper {
  static final LocalDbHelper instance = LocalDbHelper._init();
  static Database? _database;

  LocalDbHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('laporan_offline.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 3,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future _upgradeDB(Database db, int oldVersion, int newVersion) async {
    // v2: pastikan tabel pending_reports selalu ada. Database lama dibuat
    // dengan onCreate yang gagal diam-diam sehingga tabelnya tidak pernah
    // tercipta dan syncPendingReports melempar "no such table".
    // v3: tambah tabel outbox (antrean aksi offline) dan response_cache
    // (data baca terakhir supaya layar tetap terisi saat offline).
    await _createDB(db, newVersion);
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_reports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        judul TEXT,
        kategori_id INTEGER,
        kecamatan_id INTEGER,
        deskripsi TEXT,
        lokasi TEXT,
        latitude REAL,
        longitude REAL,
        foto_paths TEXT,
        created_at TEXT
      )
    ''');

    // Outbox generik: semua aksi yang perlu dikirim ulang saat jaringan pulih
    // (masyarakat: laporan/komentar/batal; petugas: mulai, progress, selesai).
    // Dikirim berurutan (created_at ASC) supaya ketergantungan antar aksi aman.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS outbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        method TEXT NOT NULL,
        endpoint TEXT NOT NULL,
        body TEXT,
        kategori TEXT,
        data_ref TEXT,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS response_cache (
        cache_key TEXT PRIMARY KEY,
        payload TEXT NOT NULL,
        user_scope TEXT,
        updated_at TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_outbox_created ON outbox(created_at ASC)',
    );
  }

  Future<int> savePendingReport(Map<String, dynamic> report) async {
    final db = await instance.database;
    return await db.insert('pending_reports', report, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getPendingReports() async {
    final db = await instance.database;
    return await db.query('pending_reports', orderBy: 'created_at ASC');
  }

  Future<int> deletePendingReport(int id) async {
    final db = await instance.database;
    return await db.delete('pending_reports', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Outbox (antrean aksi offline) ────────────────────────────────────────

  Future<int> enqueue({
    required String method,
    required String endpoint,
    Map<String, dynamic>? body,
    String? kategori,
    String? dataRef,
  }) async {
    final db = await instance.database;
    return await db.insert('outbox', {
      'method': method.toUpperCase(),
      'endpoint': endpoint,
      'body': body != null ? jsonEncode(body) : null,
      'kategori': kategori,
      'data_ref': dataRef,
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getOutbox({int limit = 50}) async {
    final db = await instance.database;
    return await db.query('outbox', orderBy: 'created_at ASC', limit: limit);
  }

  Future<List<Map<String, dynamic>>> getOutboxByCategory(String kategori) async {
    final db = await instance.database;
    return await db.query(
      'outbox',
      where: 'kategori = ?',
      whereArgs: [kategori],
      orderBy: 'created_at ASC',
    );
  }

  Future<int> outboxCount() async {
    final db = await instance.database;
    final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM outbox');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<int> deleteOutbox(int id) async {
    final db = await instance.database;
    return await db.delete('outbox', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> markOutboxAttempt(int id, String? error) async {
    final db = await instance.database;
    return await db.rawUpdate(
      'UPDATE outbox SET attempts = attempts + 1, last_error = ? WHERE id = ?',
      [error, id],
    );
  }

  // ─── Cache respons baca (agar layar terisi saat offline) ──────────────────

  Future<void> saveCache(
    String key,
    String payload, {
    String? userScope,
  }) async {
    final db = await instance.database;
    await db.insert(
      'response_cache',
      {
        'cache_key': key,
        'payload': payload,
        'user_scope': userScope,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> readCache(String key) async {
    final db = await instance.database;
    final rows = await db.query(
      'response_cache',
      columns: ['payload'],
      where: 'cache_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['payload'] as String?;
  }

  Future<int> clearCacheForUser(String userScope) async {
    final db = await instance.database;
    return await db.delete(
      'response_cache',
      where: 'user_scope = ?',
      whereArgs: [userScope],
    );
  }
}
