import 'package:http/http.dart' as http;
import 'dart:convert';

/// Creates a dummy Masyarakat account via the Laravel backend API.
Future<void> createDummyMasyarakat() async {
  final baseUrl = 'http://10.0.2.2:8000'; // Laravel dev server via port forwarding

  // 1. Register new Masyarakat account
  print('=== Registering dummy Masyarakat account ===');
  final registerResp = await http.post(
    Uri.parse('$baseUrl/api/register'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      'name': 'Warga Demo',
      'email': 'demo-${DateTime.now().millisecondsSinceEpoch}@example.com',
      'password': 'password123',
    }),
  );

  final registerBody = jsonDecode(registerResp.body);
  if (registerBody['success'] != true) {
    print('FAILED to register: ${registerBody['message']}');
    return;
  }

  final user = registerBody['user'] as Map<String, dynamic>;
  final token = registerBody['access_token'] as String;
  print('SUCCESS: Registered user ID=${user['id']}, email=${user['email']}');

  // 2. Create laporan (reports) for this user
  // Add auth header for subsequent requests
  final headers = {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'};

  // Report 1: Sudah selesai/disetujui
  print('\n=== Creating Report 1 (Selesai) ===');
  final r1 = await http.post(
    Uri.parse('$baseUrl/api/laporan'),
    headers: headers,
    body: jsonEncode({
      'judul': 'Lapangan bocor di Jalan Raya',
      'kategori_id': 1,
      'kecamatan_id': 1,
      'deskripsi': 'Lapangan air bocor terlihat di sepanjang jalan raya utama, berpotensi banjir saat hujan lebat.',
      'lokasi': 'Jalan Raya No. 123',
      'latitude': -8.0724,
      'longitude': 114.1539,
    }),
  );
  final r1Body = jsonDecode(r1.body);
  print('Report 1 status: ${r1Body['success'] ? 'success' : r1Body['message']}');

  // Report 2: Masih menunggu tinjauan/review
  print('\n=== Creating Report 2 (Pending Review) ===');
  final r2 = await http.post(
    Uri.parse('$baseUrl/api/laporan'),
    headers: headers,
    body: jsonEncode({
      'judul': 'Sampah tidak tertangki di taman',
      'kategori_id': 2,
      'kecamatan_id': 1,
      'deskripsi': 'Terdapat penumpukan sampah rumah tangga di taman public yang belum dibersihkan selama 3 hari.',
      'lokasi': 'Taman Kota',
      'latitude': -8.0750,
      'longitude': 114.1600,
    }),
  );
  final r2Body = jsonDecode(r2.body);
  print('Report 2 status: ${r2Body['success'] ? 'success' : r2Body['message']}');
  final r2Id = r2Body['id'] ?? r2Body['data']?['id'];

  // Report 3: Selesai/disetujui
  print('\n=== Creating Report 3 (Selesai) ===');
  final r3 = await http.post(
    Uri.parse('$baseUrl/api/laporan'),
    headers: headers,
    body: jsonEncode({
      'judul': 'Lampu jalan mati di kompleks',
      'kategori_id': 3,
      'kecamatan_id': 2,
      'deskripsi': 'Lampu jalan jalan kompleks Residence Mataram mati sejak 2 minggu ago, pengelolanya meminta laporan.',
      'lokasi': 'Complex Residence',
      'latitude': -8.0800,
      'longitude': 114.1700,
    }),
  );
  final r3Body = jsonDecode(r3.body);
  print('Report 3 status: ${r3Body['success'] ? 'success' : r3Body['message']}');

  // 3. Konfirmasi Report 2 status "menunggu tinjauan"
  if (r2Id != null) {
    print('\n=== Setting Report 2 status to "menunggu tinjauan" ===');
    final confirmResp = await http.post(
      Uri.parse('$baseUrl/api/laporan/$r2Id/konfirmasi-selesai'),
      headers: headers,
      body: jsonEncode({
        'status_konfirmasi': 'menunggu',
        'catatan': 'Telah dibuat, menunggu verifikasi oleh tim.',
      }),
    );
    final confirmBody = jsonDecode(confirmResp.body);
    print('Confirm Report 2 result: ${confirmBody['success'] ? 'success' : confirmBody['message']}');
  }

  // 4. Konfirmasi Report 1 and 3 as "setuju"
  for (final idResult in [r1Body, r3Body]) {
    final id = idResult['id'] ?? idResult['data']?['id'];
    if (id != null) {
      print('\n=== Setting report ID=$id status to "setuju" ===');
      final confirmResp = await http.post(
        Uri.parse('$baseUrl/api/laporan/$id/konfirmasi-selesai'),
        headers: headers,
        body: jsonEncode({
          'status_konfirmasi': 'setuju',
          'catatan': 'Laporan diverifikasi dan disetujui.',
        }),
      );
      final confirmBody = jsonDecode(confirmResp.body);
      print('Confirm result: ${confirmBody['success'] ? 'success' : confirmBody['message']}');
    }
  }

  print('\n=== Dummy Data Creation Complete ===');
  print('1. Masyarakat account created: ID=${user['id']}, email=${user['email']}');
  print('2. 3 laporan created');
  print('3. Report 2 status: menunggu tinjauan (pending review)');
  print('4. Report 1 & 3 status: setuju (resolved)');
}

/// Run the function
void main() async {
  await createDummyMasyarakat();
}