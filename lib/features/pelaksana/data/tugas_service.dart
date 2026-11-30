import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:infrast/core/constants/api_constants.dart';
import 'package:path_provider/path_provider.dart';
import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/core/services/offline_sync_service.dart';
import 'package:infrast/core/services/storage_service.dart';
import 'package:infrast/core/utils/foto_helper.dart';

/// Service untuk mengelola tugas pelaksana via REST API.
/// Di-adaptasi dari project pelaksana, menggunakan ApiClient infrast
/// sehingga berbagi pengaturan base URL yang sama.
class TugasService {
  // ─── Internal helpers ─────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> _get(String path) => ApiClient.get(path);

  static Future<Map<String, dynamic>> _post(
    String path, [
    Map<String, dynamic>? body,
  ]) => ApiClient.post(path, body: body ?? {});

  static Future<String> _getBaseUrl() => ApiConstants.getActiveBaseUrl();

  static Map<String, dynamic> _parseRaw(http.Response res) {
    try {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return {
        'success': ok,
        'statusCode': res.statusCode,
        'data': ok ? body : null,
        'message': body['message'] ?? (ok ? 'Berhasil' : 'Terjadi kesalahan.'),
      };
    } catch (_) {
      return {
        'success': false,
        'statusCode': res.statusCode,
        'message': 'Format respons tidak valid (${res.statusCode}).',
      };
    }
  }

  // ─── Public API ───────────────────────────────────────────────────────────

  /// Ambil daftar semua tugas milik pelaksana yang login.
  static Future<Map<String, dynamic>> fetchTugas() => _get('/pelaksana/tugas');

  /// Ambil detail satu tugas.
  static Future<Map<String, dynamic>> fetchTugasDetail(int id) =>
      _get('/pelaksana/tugas/$id');

  /// Ambil statistik tugas.
  static Future<Map<String, dynamic>> fetchStats() => _get('/pelaksana/stats');

  /// Mulai mengerjakan tugas (status: ditugaskan → dikerjakan).
  static Future<Map<String, dynamic>> mulaiTugas(int id) async {
    final result = await _post('/pelaksana/tugas/$id/mulai');
    if (result['success'] != true && result['isNetworkError'] == true) {
      await OfflineSyncService.enqueue(
        endpoint: '/pelaksana/tugas/$id/mulai',
        kategori: 'petugas',
        dataRef: 'mulai:$id',
      );
      return {
        ...result,
        'queued': true,
        'message':
            'Jaringan bermasalah. Tugas akan dimulai otomatis saat '
            'koneksi kembali stabil.',
      };
    }
    return result;
  }

  /// Kirim hasil tinjauan lapangan.
  static Future<Map<String, dynamic>> kirimTinjauan({
    required int tugasId,
    required String catatan,
    String? estimasiWaktu,
    required List<PhotoItem> fotoTinjauan,
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(
        '${await _getBaseUrl()}/pelaksana/tugas/$tugasId/kirim-tinjauan',
      ),
    );
    request.headers['Accept'] = 'application/json';
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['catatan_tinjauan'] = catatan;
    if (estimasiWaktu != null && estimasiWaktu.isNotEmpty) {
      request.fields['estimasi_waktu'] = estimasiWaktu;
    }
    for (var i = 0; i < fotoTinjauan.length; i++) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'foto[]',
          fotoTinjauan[i].bytes,
          filename: fotoTinjauan[i].name,
        ),
      );
    }
    try {
      final streamed = await request.send().timeout(
        const Duration(seconds: 30),
      );
      return _parseRaw(await http.Response.fromStream(streamed));
    } catch (_) {
      return {
        'success': false,
        'isNetworkError': true,
        'message': 'Hasil tinjauan belum dapat dikirim. Periksa koneksi internet Anda, lalu coba lagi.',
      };
    }
  }

  /// Perbarui progress tugas dengan foto opsional.
  static Future<Map<String, dynamic>> updateProgress(
    int id,
    int persentase,
    String? catatan, {
    dynamic foto, // File?
    Uint8List? fotoBytes,
    String? fotoName,
    List<Uint8List>? fotoBytesList,
    List<String>? fotoNames,
  }) async {
    final fotoList =
        fotoBytesList ?? (fotoBytes == null ? <Uint8List>[] : [fotoBytes]);
    final hasBytes = fotoList.any((bytes) => bytes.isNotEmpty);
    if (foto == null && !hasBytes) {
      final result = await _post('/pelaksana/tugas/$id/progress', {
        'persentase': persentase,
        if (catatan != null && catatan.isNotEmpty) 'catatan': catatan,
      });
      if (result['success'] != true && result['isNetworkError'] == true) {
        await OfflineSyncService.enqueue(
          endpoint: '/pelaksana/tugas/$id/progress',
          body: {
            'persentase': persentase,
            if (catatan != null && catatan.isNotEmpty) 'catatan': catatan,
          },
          kategori: 'petugas',
          dataRef: 'progress:$id',
        );
        return {
          ...result,
          'queued': true,
          'message': 'Progress tersimpan offline dan akan dikirim otomatis.',
        };
      }
      return result;
    }

    final baseUrl = await _getBaseUrl();
    final url = '$baseUrl/pelaksana/tugas/$id/progress';
    try {
      final token = await StorageService.getToken();
      final req = http.MultipartRequest('POST', Uri.parse(url));
      req.headers['Accept'] = 'application/json';
      if (token != null && token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      req.fields['persentase'] = persentase.toString();
      if (catatan != null && catatan.isNotEmpty) {
        req.fields['catatan'] = catatan;
      }
      if (hasBytes) {
        for (var i = 0; i < fotoList.length; i++) {
          final bytes = fotoList[i];
          if (bytes.isEmpty) continue;
          req.files.add(
            http.MultipartFile.fromBytes(
              'foto[]',
              bytes,
              filename: (fotoNames != null && i < fotoNames.length)
                  ? fotoNames[i]
                  : (fotoName ?? 'progress_${id}_${i + 1}.jpg'),
            ),
          );
        }
      } else {
        final file = foto as dynamic;
        req.files.add(
          await http.MultipartFile.fromPath('foto', file.path as String),
        );
      }
      final streamed = await req.send().timeout(const Duration(seconds: 20));
      final res = await http.Response.fromStream(streamed);
      return _parseRaw(res);
    } catch (_) {
      return {
        'success': false,
        'isNetworkError': true,
        'message': 'Progress belum dapat dikirim. Periksa koneksi internet Anda, lalu coba lagi.',
      };
    }
  }

  /// Selesaikan tugas dengan catatan, foto bukti, dan koordinat GPS.
  static Future<Map<String, dynamic>> selesaikanTugas(
    int id, {
    required String catatan,
    Uint8List? fotoBytes,
    String? fotoName,
    double? latitude,
    double? longitude,
  }) async {
    final baseUrl = await _getBaseUrl();
    final url = '$baseUrl/pelaksana/tugas/$id/selesai';
    // Foto bukti disimpan ke disk supaya tetap ada saat dikirim menyusul
    // ketika jaringan pulih. Path-nya dicatat di kolom data_ref outbox.
    String? fotoPath;
    if (fotoBytes != null && fotoBytes.isNotEmpty) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final outboxDir = Directory('${dir.path}/outbox_foto');
        if (!await outboxDir.exists()) await outboxDir.create(recursive: true);
        fotoPath =
            '${outboxDir.path}/selesai_${id}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(fotoPath).writeAsBytes(fotoBytes);
      } catch (_) {
        fotoPath = null;
      }
    }
    try {
      final token = await StorageService.getToken();
      final req = http.MultipartRequest('POST', Uri.parse(url));
      req.headers['Accept'] = 'application/json';
      if (token != null && token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      req.fields['catatan_selesai'] = catatan;
      if (latitude != null) req.fields['latitude'] = latitude.toString();
      if (longitude != null) req.fields['longitude'] = longitude.toString();
      if (fotoBytes != null && fotoBytes.isNotEmpty) {
        req.files.add(
          http.MultipartFile.fromBytes(
            'foto',
            fotoBytes,
            filename:
                fotoName ??
                'bukti_selesai_${DateTime.now().millisecondsSinceEpoch}.jpg',
          ),
        );
      }
      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      return _parseRaw(res);
    } catch (_) {
      // Kirim menyusul tidak mungkin untuk multipart foto (file harus dibaca
      // dari path saat pengiriman). Simpan untuk outbox hanya bila ada foto
      // yang sudah tersimpan di disk; selain itu cukup ajak coba ulang.
      if (fotoPath != null) {
        await OfflineSyncService.enqueue(
          endpoint: '/pelaksana/tugas/$id/selesai',
          body: {
            'catatan_selesai': catatan,
            'latitude': ?latitude,
            'longitude': ?longitude,
          },
          kategori: 'petugas',
          dataRef: fotoPath,
        );
        return {
          'success': false,
          'isNetworkError': true,
          'queued': true,
          'message':
              'Jaringan bermasalah. Bukti selesai tersimpan dan akan '
              'dikirim otomatis saat koneksi stabil.',
        };
      }
      return {
        'success': false,
        'isNetworkError': true,
        'message': 'Laporan penyelesaian belum dapat dikirim. Periksa koneksi internet Anda, lalu coba lagi.',
      };
    }
  }

  /// Ambil notifikasi pelaksana.
  static Future<Map<String, dynamic>> fetchNotifikasi() => _get('/notifikasi');
}
