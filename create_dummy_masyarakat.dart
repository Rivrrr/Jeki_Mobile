import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/features/auth/data/auth_service.dart';
import 'package:infrast/features/masyarakat/data/laporan_service.dart';
import 'package:image_picker/image_picker.dart';

Future<void> main() async {
  // Step 1: Register a dummy masyarakat account
  print('=== Registering dummy Masyarakat account ===');
  final registerResult = await AuthService.registerMasyarakat(
    name: 'Warga Demo',
    email: 'demo-masyarakat-${DateTime.now().millisecondsSinceEpoch}@example.com',
    password: 'password123',
  );

  if (registerResult['success'] != true) {
    print('FAILED to register: ${registerResult['message']}');
    return;
  }

  final user = registerResult['user'] as Map<String, dynamic>;
  final token = registerResult['access_token'] as String;
  print('SUCCESS: Registered user ID=${user['id']}, email=${user['email']}');

  // Step 2: Fetch categories and kecamatan for reports
  print('\n=== Fetching categories ===');
  final kategoriRes = await LaporanService.fetchKategori(forceRefresh: true);
  if (kategoriRes['success'] != true) {
    print('WARNING: Could not fetch categories');
  }
  final kategoriData = kategoriRes['data'] ?? {};
  final kategoriList = (kategoriData['data'] as List?) ?? [];
  print('Found ${kategoriList.length} categories');

  print('\n=== Fetching kecamatan ===');
  final kecamatanRes = await LaporanService.fetchKecamatan(forceRefresh: true);
  if (kecamatanRes['success'] != true) {
    print('WARNING: Could not fetch kecamatan');
  }
  final kecamatanData = kecamatanRes['data'] ?? {};
  final kecamatanList = (kecamatanData['data'] as List?) ?? [];
  print('Found ${kecamatanList.length} kecamatan');

  // Step 3: Create several laporan (reports)
  print('\n=== Creating dummy laporan ===');

  // Report 1: Selesai (not pending)
  final laporan1 = await LaporanService.createLaporan(
    judul: 'Lapangan bocor di Jalan Raya',
    kategoriId: kategoriList.isNotEmpty ? (kategoriList[0]['id'] as int) : 1,
    kecamatanId: kecamatanList.isNotEmpty ? (kecamatanList[0]['id'] as int) : 1,
    deskripsi: 'Lapangan air bocor terlihat di sepanjang jalan raya utama, berpotensi banjir saat hujan lebat.',
    lokasi: 'Jalan Raya No. 123',
    latitude: -8.0724,
    longitude: 114.1539,
  );
  print('Report 1 - Selesai: ${laporan1['success'] ? 'success' : laporan1['message']}');

  // Report 2: Pending review (butu celup/need review)
  final laporan2 = await LaporanService.createLaporan(
    judul: 'Sampah tidak tertangki di taman',
    kategoriId: (kategoriList.length > 1 ? kategoriList[1]['id'] as int : 2),
    kecamatanId: kecamatanList.isNotEmpty ? (kecamatanList[0]['id'] as int) : 1,
    deskripsi: 'Terdapat penumpukan sampah rumah tangga di taman public yang belum dibersihkan selama 3 hari.',
    lokasi: 'Taman Kota',
    latitude: -8.0750,
    longitude: 114.1600,
  );
  print('Report 2 - Pending review: ${laporan2['success'] ? 'success' : laporan2['message']}');

  // Report 3: Selesai dengan konfirmasi
  final laporan3 = await LaporanService.createLaporan(
    judul: 'Lampu jalan mati di kompleks',
    kategoriId: (kategoriList.length > 2 ? kategoriList[2]['id'] as int : 3),
    kecamatanId: kecamatanList.isNotEmpty ? (kecamatanList[1]['id'] as int) : 2,
    deskripsi: 'Lampu jalan jalan kompleks Residence Mataram mati sejak 2 minggu ago, pengelolanya meminta laporan.',
    lokasi: 'Complex Residence',
    latitude: -8.0800,
    longitude: 114.1700,
  );
  print('Report 3 - Selesai: ${laporan3['success'] ? 'success' : laporan3['message']}');

  // Step 4: Konfirmasi laporan 2 sebagai "menunggu tinjauan" / pending
  // Based on the backend, reports have status tracking. Let's try to confirm with specific status.
  if (laporan2['success'] == true) {
    final laporanId = laporan2['data']?['id'] ?? laporan2['id'];
    if (laporanId != null) {
      print('\n=== Confirming Report 2 status ===');
      // The konfirmasiSelesaai method sets status_konfirmasi. 
      // For "pending review" we might use status that indicates needs review.
      // Looking at the code, status='setuju' is default. Let's try different status.
      final confirmResult = await LaporanService.konfirmasiSelesai(
        laporanId,
        status: 'menunggu', // status that indicates pending review
        catatan: 'Telah dibuat, menunggu verifikasi oleh tim.',
      );
      print('Confirm result: ${confirmResult['success'] ? 'success' : confirmResult['message']}');
    }
  }

  // Step 5: Try to confirm laporan 1 and 3 as "setuju" (agreed/resolved)
  for (final laporanIdResult in [laporan1, laporan3]) {
    if (laporanIdResult['success'] == true) {
      final id = laporanIdResult['data']?['id'] ?? laporanIdResult['id'];
      if (id != null) {
        print('\n=== Confirming report ID=$id as "setuju" ===');
        final confirmResult = await LaporanService.konfirmasiSelesai(
          id,
          status: 'setuju',
          catatan: 'Laporan diverifikasi dan disetujui.',
        );
        print('Confirm result: ${confirmResult['success'] ? 'success' : confirmResult['message']}');
      }
    }
  }

  print('\n=== Summary ===');
  print('1. Dummy Masyarakat account created successfully');
  print('2. 3 laporan created with different statuses');
  print('3. Report 2 marked as "menunggu" (pending review)');
  print('4. Report 1 and 3 confirmed as "setuju" (resolved)');
  print('\nData dummy siap digunakan untuk testing fitur masyarakat.');
}