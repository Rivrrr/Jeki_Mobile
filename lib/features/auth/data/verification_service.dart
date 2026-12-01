import '../../../../core/constants/api_constants.dart';
import '../../../../core/services/api_client.dart';

/// Service verifikasi & kelengkapan profil masyarakat.
///
/// Alur registrasi bertahap:
/// - **Daftar** cukup email + password (OTP email).
/// - **Lengkapi informasi pribadi** di Edit Profil sebelum membuat laporan.
///
/// Semua endpoint di sini membutuhkan token auth kecuali OTP email.
class VerificationService {
  // ─── OTP Email (registrasi tahap awal) ──────────────────────────────────────

  /// Kirim kode verifikasi 6 digit ke email pendaftar.
  ///
  /// Nilai balik: `{ success, message, expiresIn, resendCooldown, mode }`.
  /// `mode: 'log'` berarti mail driver server belum aktif dan kode hanya
  /// tertulis di log — berguna saat pengembangan tanpa SMTP.
  static Future<Map<String, dynamic>> requestEmailOtp({
    required String email,
    String purpose = 'register',
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final response = await ApiClient.post(
      ApiConstants.emailOtpRequest,
      body: {'email': cleanEmail, 'purpose': purpose},
      requiresAuth: false,
    );

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>? ?? {};
      return {
        'success': true,
        'message': response['message'] ?? 'Kode verifikasi dikirim ke email.',
        'expiresIn': data['expires_in'] ?? 600,
        'resendCooldown': data['resend_cooldown'] ?? 60,
        'mode': data['mode'] ?? 'mail',
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal mengirim kode verifikasi email.',
      'retryAfter': response['retry_after'] ?? response['data']?['retry_after'],
      'isNetworkError': response['isNetworkError'] == true,
      'statusCode': response['statusCode'],
    };
  }

  /// Verifikasi kode OTP email → dapat `verificationToken` sekali pakai.
  static Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String kode,
    String purpose = 'register',
  }) async {
    final response = await ApiClient.post(
      ApiConstants.emailOtpVerify,
      body: {
        'email': email.trim().toLowerCase(),
        'kode': kode.trim(),
        'purpose': purpose,
      },
      requiresAuth: false,
    );

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>? ?? {};
      return {
        'success': true,
        'message': response['message'] ?? 'Email berhasil diverifikasi.',
        'verificationToken': data['verification_token'] ?? response['verification_token'],
        'email': data['email'] ?? response['email'] ?? email.trim().toLowerCase(),
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Kode verifikasi salah atau kedaluwarsa.',
      'attemptsLeft': response['data']?['attempts_left'],
      'statusCode': response['statusCode'],
      'isNetworkError': response['isNetworkError'] == true,
    };
  }

  // ─── Status profil (gate sebelum buat laporan) ──────────────────────────────

  /// Ambil status kelengkapan profil.
  ///
  /// Return `{ success, profileComplete, stepsPending, profile }`.
  static Future<Map<String, dynamic>> fetchProfileStatus() async {
    final response = await ApiClient.get(ApiConstants.profileStatus);

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>? ?? {};
      return {
        'success': true,
        'profileComplete': data['profile_complete'] == true,
        'stepsPending': List<String>.from(data['steps_pending'] ?? const []),
        'profile': data['profile'] as Map<String, dynamic>? ?? {},
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal memuat status profil.',
      'statusCode': response['statusCode'],
      'isNetworkError': response['isNetworkError'] == true,
    };
  }

  /// Mengambil status kelengkapan profil masyarakat dari backend.
  static Future<ProfileStatus?> profileStatus() async {
    final response = await ApiClient.get(ApiConstants.profileStatus);
    if (response['statusCode'] == 200 && response['data'] != null) {
      final raw = response['data'];
      if (raw is Map<String, dynamic> && raw['success'] == true) {
        final payload = raw['data'] is Map<String, dynamic>
            ? raw['data'] as Map<String, dynamic>
            : raw;
        return ProfileStatus.fromJson(payload);
      }
    }
    return null;
  }
}

class ProfileStatus {
  final bool profilLengkap;
  final List<String> stepsPending;
  final String? nama;
  final String? noHp;
  final String? alamat;
  final String? jenisKelamin;

  ProfileStatus({
    required this.profilLengkap,
    this.stepsPending = const [],
    this.nama,
    this.noHp,
    this.alamat,
    this.jenisKelamin,
  });

  factory ProfileStatus.fromJson(Map<String, dynamic> json) {
    final profile = json['profile'] is Map<String, dynamic>
        ? json['profile'] as Map<String, dynamic>
        : json;
    final pendingRaw = json['steps_pending'];
    final pending = pendingRaw is List
        ? pendingRaw.map((e) => e.toString()).toList()
        : const <String>[];

    return ProfileStatus(
      profilLengkap:
          (json['profile_complete'] ?? json['profil_lengkap']) == true,
      stepsPending: pending,
      nama: profile['nama']?.toString(),
      noHp: profile['no_hp']?.toString(),
      alamat: profile['alamat']?.toString(),
      jenisKelamin: profile['jenis_kelamin']?.toString(),
    );
  }
}
