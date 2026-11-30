import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:infrast/core/database/local_db_helper.dart';
import 'package:infrast/core/services/api_client.dart';

/// Pengirim antrean offline (outbox).
///
/// Aksi yang gagal karena jaringan buruk disimpan ke tabel `outbox` di SQLite,
/// lalu dikirim ulang otomatis begitu jaringan kembali stabil. Dipakai oleh
/// masyarakat (buat laporan, komentar, batal) dan petugas (mulai, progress,
/// selesai). Aksi dikirim berurutan supaya ketergantungan antar aksi aman
/// (mis. `mulai` harus sukses sebelum `selesai`).
class OfflineSyncService {
  OfflineSyncService._();

  static Timer? _timer;
  static bool _running = false;
  static bool _unsupportedPlatform = false;
  static bool _unsupportedPlatformLogged = false;

  /// Berapa kali satu entri dicoba sebelum dibuang (mis. ditolak server).
  static const int maxAttempts = 5;

  static bool get isRunning => _running;

  /// Mulai pemantauan jaringan berkala. Aman dipanggil berulang.
  static void start({Duration interval = const Duration(seconds: 20)}) {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => syncNow());
    // Coba sekali di awal supaya sisa antrean sesi sebelumnya langsung terkirim.
    syncNow();
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Kirim seluruh antrean. Mengembalikan jumlah entri yang berhasil.
  static Future<int> syncNow() async {
    // SQLite's sqflite implementation is only available on native platforms.
    // Offline outbox synchronization is currently disabled on web.
    if (kIsWeb) {
      if (!_unsupportedPlatformLogged) {
        _unsupportedPlatformLogged = true;
        debugPrint(
          'Sinkronisasi offline dinonaktifkan: SQLite sqflite tidak tersedia di Web.',
        );
      }
      return 0;
    }
    if (_unsupportedPlatform) return 0;
    if (_running) return 0;
    _running = true;
    var sent = 0;
    try {
      final pending = await LocalDbHelper.instance.getOutbox(limit: 50);
      if (pending.isEmpty) return 0;

      for (final item in pending) {
        final ok = await _sendOne(item);
        if (ok == null) {
          // Jaringan masih buruk: hentikan putaran, sisa antrean tetap utuh.
          break;
        }
        if (ok) sent++;
      }
    } catch (e) {
      if (e.toString().contains('databaseFactory not initialized')) {
        _unsupportedPlatform = true;
        debugPrint(
          'Sinkronisasi offline dinonaktifkan: SQLite tidak tersedia di platform ini.',
        );
        return 0;
      }
      debugPrint('Sinkronisasi offline terhenti: $e');
    } finally {
      _running = false;
    }
    if (sent > 0) {
      debugPrint('Sinkronisasi offline: $sent aksi terkirim.');
    }
    return sent;
  }

  /// Kirim satu entri.
  /// true = terkirim & dihapus, false = permanen gagal (sudah dibuang),
  /// null = jaringan bermasalah (coba lagi nanti).
  static Future<bool?> _sendOne(Map<String, dynamic> item) async {
    final id = item['id'] as int;
    final method = (item['method'] as String? ?? 'POST').toUpperCase();
    final endpoint = item['endpoint'] as String;
    final bodyRaw = item['body'] as String?;
    Map<String, dynamic>? body;
    if (bodyRaw != null && bodyRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(bodyRaw);
        body = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
      } catch (_) {
        body = null;
      }
    }

    try {
      final Map<String, dynamic> result;
      switch (method) {
        case 'PUT':
          result = await ApiClient.put(endpoint, body: body);
          break;
        case 'DELETE':
          result = await ApiClient.delete(endpoint);
          break;
        case 'POST':
        default:
          result = await ApiClient.post(endpoint, body: body);
          break;
      }

      // Jaringan gagal: pertahankan entri, coba lagi pada putaran berikutnya.
      if (result['isNetworkError'] == true) {
        await LocalDbHelper.instance
            .markOutboxAttempt(id, result['message'] as String?);
        return null;
      }

      if (result['success'] == true) {
        await LocalDbHelper.instance.deleteOutbox(id);
        // Muat ulang file foto lokal setelah laporan terkirim, supaya storage
        // perangkat tidak penuh oleh bukti yang sudah terunggah.
        await _cleanupFiles(item);
        return true;
      }

      // Ditolak server (mis. validasi gagal) → tidak akan pernah sukses.
      // Simpan error lalu buang agar antrean tidak macet selamanya.
      await LocalDbHelper.instance
          .markOutboxAttempt(id, result['message'] as String?);
      await LocalDbHelper.instance.deleteOutbox(id);
      return false;
    } catch (e) {
      await LocalDbHelper.instance.markOutboxAttempt(id, e.toString());
      return null;
    }
  }

  static Future<void> _cleanupFiles(Map<String, dynamic> item) async {
    if (kIsWeb) return;
    final ref = item['data_ref'] as String?;
    if (ref == null || ref.isEmpty) return;
    for (final path in ref.split(',')) {
      final clean = path.trim();
      if (clean.isEmpty) continue;
      try {
        final file = File(clean);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Abaikan: berkas mungkin sudah tidak ada.
      }
    }
  }

  /// Simpan aksi ke antrean untuk dikirim saat jaringan pulih.
  static Future<void> enqueue({
    required String endpoint,
    String method = 'POST',
    Map<String, dynamic>? body,
    String? kategori,
    String? dataRef,
  }) async {
    await LocalDbHelper.instance.enqueue(
      method: method,
      endpoint: endpoint,
      body: body,
      kategori: kategori,
      dataRef: dataRef,
    );
  }

  /// Jumlah aksi yang masih menunggu terkirim (untuk indikator UI).
  static Future<int> pendingCount() async {
    try {
      return await LocalDbHelper.instance.outboxCount();
    } catch (_) {
      return 0;
    }
  }
}
