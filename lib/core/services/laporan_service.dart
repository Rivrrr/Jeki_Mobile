import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/core/database/local_db_helper.dart';
import 'package:infrast/core/utils/foto_helper.dart';

import 'dart:io';

/// Service untuk operasi laporan masyarakat:
/// - Fetch kategori & kecamatan dari API
/// - Buat laporan baru (dengan foto PhotoItem)
/// - Ambil daftar laporan milik user
class LaporanService {
  LaporanService._();
  static bool _syncInProgress = false;
  static final Set<int> _pendingIdsInProgress = <int>{};

  /// Ambil daftar kategori dari backend.
  /// GET /api/kategori — boleh diakses tanpa login.
  static Future<Map<String, dynamic>> fetchKategori() async {
    return ApiClient.get('/kategori', requiresAuth: false);
  }

  /// Ambil daftar kecamatan dari backend.
  /// GET /api/kecamatan — boleh diakses tanpa login.
  static Future<Map<String, dynamic>> fetchKecamatan() async {
    return ApiClient.get('/kecamatan', requiresAuth: false);
  }

  /// Ambil daftar laporan milik masyarakat yang login.
  /// GET /api/laporan
  static Future<Map<String, dynamic>> fetchMyLaporan() async {
    return ApiClient.get('/laporan');
  }

  /// Ambil laporan untuk halaman peta; backend membatasi hasil per halaman.
  /// GET /api/laporan/peta?per_page=...
  static Future<Map<String, dynamic>> fetchAllLaporan({int perPage = 100}) async {
    final boundedPageSize = perPage.clamp(1, 250);
    return ApiClient.get('/laporan/peta?per_page=$boundedPageSize');
  }

  /// Ambil detail satu laporan.
  /// GET /api/laporan/{id}
  static Future<Map<String, dynamic>> fetchDetailLaporan(int id) async {
    return ApiClient.get('/laporan/$id');
  }

  /// Buat laporan baru dengan upload foto.
  /// POST /api/laporan (multipart/form-data berbasis bytes, kompatibel Web & Mobile)
  static Future<Map<String, dynamic>> createLaporan({
    required int kategoriId,
    required int kecamatanId,
    required String judul,
    String? deskripsi,
    String? lokasi,
    double? latitude,
    double? longitude,
    String? prioritas,
    List<PhotoItem> foto = const [],
  }) async {
    final fields = <String, String>{
      'kategori_id': kategoriId.toString(),
      'kecamatan_id': kecamatanId.toString(),
      'judul': judul,
      if (deskripsi != null && deskripsi.isNotEmpty) 'deskripsi': deskripsi,
      if (lokasi != null && lokasi.isNotEmpty) 'lokasi': lokasi,
      if (latitude != null) 'latitude': latitude.toString(),
      if (longitude != null) 'longitude': longitude.toString(),
      if (prioritas != null && prioritas.isNotEmpty) 'prioritas': prioritas,
    };

    final files = foto.map((item) {
      return (fieldName: 'foto[]', bytes: item.bytes, fileName: item.name);
    }).toList();

    return ApiClient.postMultipart(
      '/laporan',
      fields: fields,
      files: files.isEmpty ? null : files,
    );
  }

  static Future<void> syncPendingReports() async {
    if (_syncInProgress) return;
    _syncInProgress = true;
    try {
      await _syncPendingReports();
    } finally {
      _syncInProgress = false;
    }
  }

  static Future<void> _syncPendingReports() async {
    // Query offline bisa gagal (mis. tabel belum ada pada DB lokal lama).
    // Jangan sampai exception lokal ini merambat ke UI sebagai
    // "Koneksi database bermasalah" padahal backend sehat.
    List<Map<String, dynamic>> pending;
    try {
      pending = await LocalDbHelper.instance.getPendingReports();
    } catch (e) {
      debugPrint('Lewati sinkronisasi laporan offline: $e');
      return;
    }
    if (pending.isEmpty) return;

    for (final report in pending) {
      final reportId = report['id'] as int;
      if (!_pendingIdsInProgress.add(reportId)) continue;
      try {
        final storedPhotos = report['foto_paths'] as String? ?? '';
        final photos = <PhotoItem>[];
        for (final encodedPhoto
            in storedPhotos.split(',').where((value) => value.isNotEmpty)) {
          try {
            final bytes = base64Decode(encodedPhoto);
            photos.add(
              PhotoItem(name: 'offline_${photos.length}.jpg', bytes: bytes),
            );
          } on FormatException {
            // Legacy rows stored file paths rather than encoded image bytes.
            final file = File(encodedPhoto);
            if (await file.exists()) {
              photos.add(
                PhotoItem(
                  name: encodedPhoto.split(RegExp(r'[/\\]')).last,
                  bytes: await file.readAsBytes(),
                  path: encodedPhoto,
                ),
              );
            }
          }
        }

        final result = await createLaporan(
          kategoriId: report['kategori_id'],
          kecamatanId: report['kecamatan_id'],
          judul: report['judul'],
          deskripsi: report['deskripsi'],
          lokasi: report['lokasi'],
          latitude: report['latitude'],
          longitude: report['longitude'],
          foto: photos,
        );

        if (result['success'] == true) {
          await LocalDbHelper.instance.deletePendingReport(reportId);
        }
      } catch (e) {
        debugPrint('Gagal sinkronisasi laporan $reportId: $e');
      } finally {
        _pendingIdsInProgress.remove(reportId);
      }
    }
  }
}
