import 'package:image_picker/image_picker.dart';
import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/core/services/offline_sync_service.dart';

/// Service untuk operasi laporan masyarakat via REST API.
class LaporanService {
  LaporanService._();

  static Map<String, dynamic>? _kategoriCache;
  static Map<String, dynamic>? _kecamatanCache;

  // ─── Referensi ────────────────────────────────────────────────────────────

  /// Ambil daftar kategori laporan (cached di memori selama sesi jika tidak kosong).
  static Future<Map<String, dynamic>> fetchKategori({bool forceRefresh = false}) async {
    if (!forceRefresh && _kategoriCache != null) {
      return _kategoriCache!;
    }
    final res = await ApiClient.get('/kategori', requiresAuth: false);
    if (res['success'] == true) {
      final raw = res['data']?['data'] ?? res['data'];
      if (raw is List && raw.isNotEmpty) {
        _kategoriCache = res;
      }
    }
    return res;
  }

  /// Ambil daftar kecamatan (cached di memori selama sesi jika tidak kosong).
  static Future<Map<String, dynamic>> fetchKecamatan({bool forceRefresh = false}) async {
    if (!forceRefresh && _kecamatanCache != null) {
      return _kecamatanCache!;
    }
    final res = await ApiClient.get('/kecamatan', requiresAuth: false);
    if (res['success'] == true) {
      final raw = res['data']?['data'] ?? res['data'];
      if (raw is List && raw.isNotEmpty) {
        _kecamatanCache = res;
      }
    }
    return res;
  }

  // ─── Laporan CRUD ─────────────────────────────────────────────────────────

  /// Ambil semua laporan milik user yang login.
  static Future<Map<String, dynamic>> fetchMyLaporan() =>
      ApiClient.get('/laporan');

  /// Ambil semua laporan berkoordinat untuk ditampilkan di peta.
  static Future<Map<String, dynamic>> fetchAllLaporan() =>
      ApiClient.get('/laporan/peta');

  /// Ambil detail satu laporan.
  static Future<Map<String, dynamic>> fetchLaporanDetail(int id) =>
      ApiClient.get('/laporan/$id');

  /// Buat laporan baru, opsional dengan foto.
  static Future<Map<String, dynamic>> createLaporan({
    required String judul,
    required int kategoriId,
    required int kecamatanId,
    String? deskripsi,
    String? lokasi,
    double? latitude,
    double? longitude,
    List<XFile>? foto,
  }) async {
    final fields = <String, String>{
      'judul': judul,
      'kategori_id': kategoriId.toString(),
      'kecamatan_id': kecamatanId.toString(),
      if (deskripsi != null && deskripsi.isNotEmpty) 'deskripsi': deskripsi,
      if (lokasi != null && lokasi.isNotEmpty) 'lokasi': lokasi,
      if (latitude != null) 'latitude': latitude.toString(),
      if (longitude != null) 'longitude': longitude.toString(),
    };

    final files = foto != null
        ? await Future.wait(
            foto.asMap().entries.map(
              (e) async => (
                fieldName: 'foto[]',
                bytes: await e.value.readAsBytes(),
                fileName: 'foto_${e.key + 1}.jpg',
              ),
            ),
          )
        : null;

    return ApiClient.postMultipart('/laporan', fields: fields, files: files);
  }

  /// Konfirmasi penyelesaian pengerjaan oleh warga pelapor.
  static Future<Map<String, dynamic>> konfirmasiSelesai(
    int id, {
    String status = 'setuju',
    String? catatan,
  }) async {
    final body = {
      'status_konfirmasi': status,
      if (catatan != null && catatan.isNotEmpty) 'catatan': catatan,
    };
    final result = await ApiClient.post(
      '/laporan/$id/konfirmasi-selesai',
      body: body,
    );
    if (result['success'] != true && result['isNetworkError'] == true) {
      await OfflineSyncService.enqueue(
        endpoint: '/laporan/$id/konfirmasi-selesai',
        body: body,
        kategori: 'masyarakat',
        dataRef: 'konfirmasi:$id',
      );
      return {
        ...result,
        'queued': true,
        'message':
            'Jaringan bermasalah. Konfirmasi tersimpan dan akan '
            'dikirim otomatis saat koneksi stabil.',
      };
    }
    return result;
  }
}
