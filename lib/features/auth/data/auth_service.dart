import 'dart:typed_data';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:infrast/core/constants/api_constants.dart';
import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/core/services/storage_service.dart';

/// Service autentikasi yang terhubung ke backend **Laravel** via REST API.
///
/// Semua endpoint menggunakan [ApiClient] yang secara otomatis:
/// - Menyertakan header JSON
/// - Menyertakan header Authorization Bearer (jika diperlukan)
///
/// Token disimpan secara lokal menggunakan [StorageService] (SharedPreferences).
///
/// ## Alur Login (Multi-Role)
/// ```
/// Flutter → POST /api/login → Laravel Sanctum → token + role → SharedPreferences
///   role = 'masyarakat' → MainNavigation
///   role = 'pelaksana'  → PelaksanaHomePage
/// ```
class AuthService {
  AuthService._(); // prevent instantiation

  // ─── Session ────────────────────────────────────────────────────────────────

  /// Periksa apakah user sudah login (ada token tersimpan secara lokal).
  /// Bersifat **async** karena membaca SharedPreferences.
  static Future<bool> get isLoggedIn => StorageService.hasToken();

  /// Ambil token yang tersimpan. Gunakan ini untuk request ke API terproteksi.
  static Future<String?> getToken() => StorageService.getToken();

  /// Ambil data user yang tersimpan secara lokal.
  static Future<Map<String, dynamic>?> getUser() => StorageService.getUser();

  /// Ambil role user yang tersimpan secara lokal.
  static Future<String?> getRole() => StorageService.getRole();

  // ─── Login ─────────────────────────────────────────────────────────────────

  /// Login multi-role: menerima akun **masyarakat** maupun **pelaksana**.
  ///
  /// Backend menentukan role yang valid. Hasilnya disimpan ke storage
  /// sehingga splash screen bisa melakukan routing yang benar.
  static Future<Map<String, dynamic>> login(
    String email,
    String password,
  ) async {
    var response = await ApiClient.post(
      '/login',
      body: {'email': email.trim().toLowerCase(), 'password': password.trim()},
      requiresAuth: false,
    );

    if (response['isNetworkError'] == true) {
      ApiConstants.resetCache();
      response = await ApiClient.post(
        '/login',
        body: {
          'email': email.trim().toLowerCase(),
          'password': password.trim(),
        },
        requiresAuth: false,
      );
    }

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>;
      final role = (data['role'] ?? 'masyarakat') as String;

      // Hanya izinkan role masyarakat dan pelaksana di app mobile
      if (role != 'masyarakat' && role != 'pelaksana') {
        return {
          'success': false,
          'role_mismatch': true,
          'user_role': role,
          'message': 'Akun ini tidak dapat digunakan di aplikasi HP. Silakan masuk melalui situs resmi JEKI.',
        };
      }

      // Simpan token, role, & data user ke SharedPreferences
      await StorageService.saveToken(data['access_token'] as String);
      await StorageService.saveRole(role);

      if (data['user'] != null) {
        final user = Map<String, dynamic>.from(data['user'] as Map);
        user['role'] = role;
        if (data['role_data'] != null) {
          user['role_data'] = data['role_data'];
        }
        await StorageService.saveUser(user);
      }

      return {'success': true, 'role': role, 'message': 'Berhasil masuk'};
    }

    return {
      'success': false,
      'message':
          response['message'] ??
          'Gagal masuk. Periksa email dan kata sandi Anda.',
      'role_mismatch': response['role_mismatch'] == true,
      'user_role': response['user_role'],
      'expected_role': response['expected_role'],
      'isNetworkError': response['isNetworkError'] == true,
      'statusCode': response['statusCode'],
      'url': response['url'],
    };
  }

  /// Login / daftar masyarakat memakai akun Google (SSO).
  ///
  /// Alur:
  /// 1. Buka pemilih akun Google lewat `google_sign_in`.
  /// 2. Ambil `idToken` hasil login.
  /// 3. Kirim ke `POST /api/auth/google` di backend Laravel.
  /// 4. Simpan token & role seperti login biasa.
  ///
  /// Bila akun Google belum punya data masyarakat, kirim [phone] +
  /// [verificationToken] (hasil `verifyOtp()`), supaya akun baru langsung
  /// punya nomor WhatsApp terverifikasi. Tanpa itu backend membuat akun
  /// dengan `no_hp` kosong dan mengembalikan `needs_phone_verification: true`.
  ///
  /// Catatan konfigurasi: dibutuhkan OAuth Client ID Android di
  /// `android/app/google-services.json` / Google Cloud Console, dan
  /// `GOOGLE_CLIENT_ID` (tipe Web application) di `.env` backend agar
  /// klaim `aud` token dapat diverifikasi.
  static Future<Map<String, dynamic>> loginWithGoogle({
    String? phone,
    String? verificationToken,
    String mode = 'login',
  }) async {
    try {
      // Gunakan DEFAULT_SIGN_IN dengan serverClientId saja (tanpa scope tambahan)
      // agar tidak memicu layar consent OAuth tambahan dari Google.
      final googleSignIn = GoogleSignIn(
        serverClientId: ApiConstants.googleServerClientId,
      );

      // Paksa pemilih akun agar pengguna bisa berganti akun.
      await googleSignIn.signOut();

      final account = await googleSignIn.signIn();
      if (account == null) {
        return {
          'success': false,
          'cancelled': true,
          'message': 'Login dibatalkan.',
        };
      }

      final auth = await account.authentication;
      final idToken = auth.idToken;
      final accessToken = auth.accessToken;

      if (idToken == null || idToken.isEmpty) {
        return {
          'success': false,
          'message':
              'Gagal memperoleh ID token dari Google. '
              'Periksa konfigurasi OAuth Client ID Android.',
        };
      }

      final body = <String, dynamic>{
        'id_token': idToken,
        'mode': mode,
      };
      if (accessToken != null && accessToken.isNotEmpty) {
        body['access_token'] = accessToken;
      }
      if (phone != null && phone.trim().isNotEmpty) {
        body['no_hp'] = phone.trim();
      }
      if (verificationToken != null && verificationToken.trim().isNotEmpty) {
        body['verification_token'] = verificationToken.trim();
      }

      var response = await ApiClient.post(
        '/auth/google',
        body: body,
        requiresAuth: false,
      );

      if (response['isNetworkError'] == true) {
        ApiConstants.resetCache();
        response = await ApiClient.post(
          '/auth/google',
          body: body,
          requiresAuth: false,
        );
      }

      // HTTP 200 tidak berarti sudah login: backend membalas 200 dengan
      // `needs_email_verification: true` saat email belum terbukti dimiliki.
      // Flag verifikasi harus diperiksa lebih dulu sebelum menerima token.
      final raw = (response['raw_body'] as Map<String, dynamic>?) ?? const {};
      final needsEmailVerification =
          raw['needs_email_verification'] == true ||
          response['needs_email_verification'] == true;

      if (!needsEmailVerification && response['success'] == true) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final role = (data['role'] ?? 'masyarakat') as String;
        final dataToken = (data['access_token'] ?? data['token']) as String?;

        // Payload verifikasi memuat `data` sebagai objek bersarang; token di
        // root berarti belum ada sesi sah untuk diterima.
        if (role == 'masyarakat' &&
            (dataToken == null || dataToken.isEmpty) &&
            (data['user'] == null)) {
          return {
            'success': false,
            'needs_email_verification': true,
            'email': raw['email'],
            'message':
                raw['message'] ??
                'Kode verifikasi telah dikirim ke email Anda. Silakan periksa kotak masuk.',
            'expires_in': raw['expires_in'],
            'resend_cooldown': raw['resend_cooldown'],
          };
        }

        if (role != 'masyarakat') {
          await googleSignIn.signOut();
          return {
            'success': false,
            'role_mismatch': true,
            'user_role': role,
            'message': 'Akun Google ini bukan akun masyarakat JEKI.',
          };
        }

        final token = (data['access_token'] ?? data['token']) as String?;
        final needsInitialPassword =
            raw['needs_initial_password'] == true ||
            data['needs_initial_password'] == true ||
            response['needs_initial_password'] == true;

        Map<String, dynamic>? userMap;
        if (data['user'] != null) {
          userMap = Map<String, dynamic>.from(data['user'] as Map);
          userMap['role'] = role;
        }

        if (needsInitialPassword) {
          return {
            'success': true,
            'needs_initial_password': true,
            'access_token': token,
            'role': role,
            'user': userMap,
            'message': 'Silakan buat kata sandi terlebih dahulu.',
          };
        }

        if (token != null && token.isNotEmpty) {
          await StorageService.saveToken(token);
        }
        await StorageService.saveRole(role);

        if (userMap != null) {
          await StorageService.saveUser(userMap);
        }

        return {'success': true, 'role': role, 'message': 'Berhasil masuk'};
      }

      // Akun Google baru / belum verifikasi email: kirim OTP ke email
      if (needsEmailVerification || raw['needs_email_verification'] == true) {
        return {
          'success': false,
          'needs_email_verification': true,
          'email': raw['email'] ?? response['email'],
          'message':
              raw['message'] ??
              response['message'] ??
              'Masukkan kode verifikasi yang dikirim ke email Anda.',
          'expires_in': raw['expires_in'] ?? response['expires_in'],
          'resend_cooldown': raw['resend_cooldown'] ?? response['resend_cooldown'],
          'debug_kode': raw['debug_kode'] ?? response['debug_kode'],
          'isNetworkError': response['isNetworkError'] == true,
        };
      }

      // Akun belum terdaftar (khusus mode login)
      if (raw['is_registered'] == false ||
          response['is_registered'] == false ||
          response['statusCode'] == 404) {
        return {
          'success': false,
          'is_registered': false,
          'message':
              response['message'] ??
              'Akun Google ini belum terdaftar di JEKI. Silakan lakukan registrasi terlebih dahulu.',
        };
      }

      // Akun sudah terdaftar (khusus mode register)
      if (raw['already_registered'] == true || response['already_registered'] == true) {
        return {
          'success': false,
          'already_registered': true,
          'message':
              response['message'] ??
              'Akun Google ini sudah terdaftar di JEKI. Silakan langsung masuk.',
        };
      }

      // Role mismatch (pelaksana/admin)
      if (raw['role_mismatch'] == true ||
          response['role_mismatch'] == true ||
          response['statusCode'] == 403) {
        return {
          'success': false,
          'role_mismatch': true,
          'message':
              response['message'] ??
              'Akun ini bukan akun warga masyarakat.',
        };
      }

      return {
        'success': false,
        'message':
            response['message'] ??
            'Gagal masuk dengan Google. Silakan coba lagi.',
        'isNetworkError': response['isNetworkError'] == true,
        'statusCode': response['statusCode'],
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Autentikasi Google gagal: ${e.toString()}',
      };
    }
  }

  /// Pendaftaran masyarakat memakai akun Google (SSO).
  static Future<Map<String, dynamic>> registerWithGoogle({
    String? phone,
    String? verificationToken,
  }) {
    return loginWithGoogle(
      phone: phone,
      verificationToken: verificationToken,
      mode: 'register',
    );
  }

  /// Menyelesaikan pendaftaran akun Google dengan kode OTP email.
  ///
  /// Dipanggil hanya ketika [loginWithGoogle] membalas
  /// `needs_email_verification: true`. Setelah kode benar, backend menerbitkan
  /// token dan metode ini menyimpannya seperti login biasa.
  static Future<Map<String, dynamic>> verifyGoogleEmail({
    required String email,
    required String kode,
    bool persistSession = true,
  }) async {
    try {
      final response = await ApiClient.post(
        ApiConstants.googleVerifyEmail,
        body: {'email': email, 'kode': kode},
        requiresAuth: false,
      );

      if (response['success'] == true) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final role = (data['role'] ?? (data['user'] is Map ? (data['user'] as Map)['role'] : null) ?? 'masyarakat') as String;
        final token = (data['access_token'] ?? data['token'] ?? response['access_token'] ?? response['token']) as String?;

        if (token == null || token.isEmpty) {
          return {
            'success': false,
            'message': 'Server tidak mengirim token akses.',
          };
        }

        Map<String, dynamic>? userMap;
        if (data['user'] != null) {
          userMap = Map<String, dynamic>.from(data['user'] as Map);
          userMap['role'] = role;
        }

        if (persistSession) {
          await StorageService.saveToken(token);
          await StorageService.saveRole(role);
          if (userMap != null) {
            await StorageService.saveUser(userMap);
          }
        }

        return {
          'success': true,
          'role': role,
          'access_token': token,
          'user': userMap,
          'message': 'Berhasil masuk',
        };
      }

      return {
        'success': false,
        'message': response['message'] ?? 'Kode verifikasi tidak valid.',
        'attempts_left': response['attempts_left'],
        'statusCode': response['statusCode'],
        'isNetworkError': response['isNetworkError'] == true,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Verifikasi email gagal: ${e.toString()}',
      };
    }
  }

  /// Cek kesehatan / status koneksi server Laravel.
  static Future<Map<String, dynamic>> checkHealth([String? customUrl]) async {
    final base = customUrl?.trim();
    final canConnect = await ApiConstants.canConnect(base);

    if (canConnect) {
      return {
        'success': true,
        'message': 'Server terjangkau dari perangkat ini.',
      };
    }

    final targetUrl = base != null && base.isNotEmpty
        ? ApiConstants.endpoint('/health', base)
        : '/health';
    return await ApiClient.get(targetUrl, requiresAuth: false);
  }

  // ─── Verifikasi OTP WhatsApp ────────────────────────────────────────────────

  /// Normalisasi nomor HP Indonesia ke format `08xxxxxxxxxx`.
  ///
  /// `+62812…`, `62812…`, `0812…` → `0812…`. Backend melakukan normalisasi
  /// yang sama, jadi nomor harus konsisten saat request & verify.
  static String normalizePhone(String value) {
    var n = value.replaceAll(RegExp(r'[\s\-()]'), '');
    if (n.startsWith('+62')) {
      n = '0${n.substring(3)}';
    } else if (n.startsWith('62')) {
      n = '0${n.substring(2)}';
    }
    return n;
  }

  /// Minta kode OTP dikirim ke WhatsApp nomor HP.
  ///
  /// Endpoint: `POST /api/otp/request`
  /// Body: `{ no_hp, purpose }` — [purpose]: `register` (default) | `login`.
  ///
  /// Response sukses: `{ success, expires_in, resend_cooldown, mode }`.
  /// `mode: 'log'` berarti gateway WA sedang non-aktif dan kode hanya ditulis
  /// ke log server (untuk pengembangan).
  static Future<Map<String, dynamic>> requestOtp({
    required String phone,
    String purpose = 'register',
  }) async {
    final noHp = normalizePhone(phone);

    var response = await ApiClient.post(
      ApiConstants.otpRequest,
      body: {'no_hp': noHp, 'purpose': purpose},
      requiresAuth: false,
    );

    if (response['isNetworkError'] == true) {
      ApiConstants.resetCache();
      response = await ApiClient.post(
        ApiConstants.otpRequest,
        body: {'no_hp': noHp, 'purpose': purpose},
        requiresAuth: false,
      );
    }

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>? ?? {};
      return {
        'success': true,
        'message':
            response['message'] ?? 'Kode verifikasi sudah dikirim ke WhatsApp.',
        'expiresIn': data['expires_in'] ?? 300,
        'resendCooldown': data['resend_cooldown'] ?? 60,
        'mode': data['mode'] ?? 'wa',
      };
    }

    return {
      'success': false,
      'message':
          response['message'] ?? 'Gagal mengirim kode verifikasi WhatsApp.',
      'retryAfter': response['retry_after'] ?? response['data']?['retry_after'],
      'isNetworkError': response['isNetworkError'] == true,
      'statusCode': response['statusCode'],
    };
  }

  /// Verifikasi kode OTP dan dapatkan `verification_token` sekali pakai.
  ///
  /// Endpoint: `POST /api/otp/verify`
  /// Body: `{ no_hp, kode, purpose }`
  ///
  /// Token yang dikembalikan hanya bisa dipakai sekali, lalu diteruskan ke
  /// `register(verificationToken: …)` atau `loginWithGoogle(verificationToken: …)`.
  static Future<Map<String, dynamic>> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'register',
  }) async {
    final noHp = normalizePhone(phone);

    var response = await ApiClient.post(
      ApiConstants.otpVerify,
      body: {'no_hp': noHp, 'kode': code.trim(), 'purpose': purpose},
      requiresAuth: false,
    );

    if (response['isNetworkError'] == true) {
      ApiConstants.resetCache();
      response = await ApiClient.post(
        ApiConstants.otpVerify,
        body: {'no_hp': noHp, 'kode': code.trim(), 'purpose': purpose},
        requiresAuth: false,
      );
    }

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>? ?? {};
      final token = data['verification_token'] as String?;
      if (token == null || token.isEmpty) {
        return {
          'success': false,
          'message': 'Server tidak mengirim token verifikasi. Coba lagi.',
        };
      }
      return {
        'success': true,
        'message': response['message'] ?? 'Nomor WhatsApp berhasil diverifikasi.',
        'verificationToken': token,
        'expiresIn': data['expires_in'] ?? 900,
        'noHp': data['no_hp'] ?? noHp,
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Kode verifikasi salah atau kedaluwarsa.',
      'attemptsLeft': response['attempts_left'] ?? response['data']?['attempts_left'],
      'isNetworkError': response['isNetworkError'] == true,
      'statusCode': response['statusCode'],
    };
  }

  // ─── Register ──────────────────────────────────────────────────────────────

  /// Mendaftarkan user baru sebagai **Masyarakat**.
  ///
  /// Registrasi bertahap: tahap ini cukup email + password. Email wajib sudah
  /// lolos OTP ([VerificationService.verifyEmailOtp]) sehingga alamat email
  /// benar-benar milik pendaftar. Nomor HP dan NIK sengaja ditunda ke gate
  /// "Lengkapi Data" sebelum laporan pertama, agar pendaftaran ringan tapi data
  /// laporan tetap bisa dipertanggungjawabkan.
  ///
  /// Endpoint: `POST /api/register`
  /// Body: `{ name, email, password, email_verified_token }`
  /// Response sukses: `{ message, access_token, token_type, user, role }`
  static Future<Map<String, dynamic>> register({
    String? name,
    required String email,
    required String password,
    String? phone,
    String? emailVerificationToken,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'password': password,
    };
    if (name != null && name.trim().isNotEmpty) {
      body['name'] = name.trim();
    }
    if (phone != null && phone.trim().isNotEmpty) {
      body['no_hp'] = phone.trim();
    }
    if (emailVerificationToken != null && emailVerificationToken.isNotEmpty) {
      body['email_verified_token'] = emailVerificationToken;
    }

    var response = await ApiClient.post(
      ApiConstants.register,
      body: body,
      requiresAuth: false,
    );

    if (response['isNetworkError'] == true) {
      ApiConstants.resetCache();
      response = await ApiClient.post(
        ApiConstants.register,
        body: body,
        requiresAuth: false,
      );
    }

    if (response['success'] == true) {
      final data = response['data'] as Map<String, dynamic>;
      final role = (data['role'] ?? 'masyarakat') as String;

      // Simpan token, role & data user ke SharedPreferences
      await StorageService.saveToken(data['access_token'] as String);
      await StorageService.saveRole(role);
      if (data['user'] != null) {
        final user = Map<String, dynamic>.from(data['user'] as Map);
        user['role'] = role;
        await StorageService.saveUser(user);
      }

      return {
        'success': true,
        'message': 'Pendaftaran berhasil!',
        'autoLogin': true, // Laravel selalu langsung login setelah register
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Pendaftaran gagal. Silakan coba lagi.',
      'autoLogin': false,
      'isNetworkError': response['isNetworkError'] == true,
    };
  }

  // ─── Logout ────────────────────────────────────────────────────────────────

  /// Logout: batalkan token di server (Laravel) lalu hapus data lokal.
  ///
  /// Endpoint: `POST /api/logout`
  /// Header: `Authorization: Bearer <token>`
  static Future<void> logout() async {
    // Coba revoke token di server (abaikan error jaringan)
    try {
      await ApiClient.post(ApiConstants.logout, requiresAuth: true);
    } catch (_) {
      // Tetap lanjutkan hapus data lokal meski request gagal
    }

    // Hapus token, role & data user dari SharedPreferences
    await StorageService.clearAll();
  }

  // ─── Get Profile ───────────────────────────────────────────────────────────

  /// Ambil data profil user dari server (data terkini).
  ///
  /// Endpoint: `GET /api/user`
  /// Header: `Authorization: Bearer <token>`
  static Future<Map<String, dynamic>?> fetchProfile() async {
    final response = await ApiClient.get(ApiConstants.me);
    if (response['success'] == true && response['data'] != null) {
      final data = response['data'] as Map<String, dynamic>;
      return data['user'] as Map<String, dynamic>?;
    }
    return null;
  }

  /// Sinkronisasi profil user dari server ke SharedPreferences.
  /// Memastikan data user (seperti nama yang diubah di database) selalu up-to-date.
  static Future<Map<String, dynamic>?> syncUser() async {
    try {
      final hasToken = await StorageService.hasToken();
      if (!hasToken) return null;

      final response = await ApiClient.get(ApiConstants.me);
      if (response['success'] == true && response['data'] != null) {
        // ApiClient menaruh body JSON di 'data'. Backend /api/user mengirim
        // { success, user, role, role_data } sehingga `user` berada di level
        // body, bukan di dalam kunci 'data' lagi.
        final body = response['data'];
        final Map<String, dynamic> data =
            body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
        // Dukung dua bentuk: {user: {...}} dan {data: {user: {...}}}.
        final Map<String, dynamic> payload = (data['user'] is Map)
            ? data
            : (data['data'] is Map
                ? Map<String, dynamic>.from(data['data'] as Map)
                : data);

        final userData = payload['user'];
        if (userData is Map) {
          final currentUser = await StorageService.getUser() ?? {};
          final updatedUser = Map<String, dynamic>.from(currentUser);

          updatedUser['id'] = userData['id'];
          updatedUser['name'] = userData['name'];
          updatedUser['email'] = userData['email'];
          final role = payload['role'] ?? userData['role'];
          if (role != null) {
            updatedUser['role'] = role;
            await StorageService.saveRole(role as String);
          }

          // Field profil dari backend /api/user (userPayload) sudah diratakan
          // ke level `user`; role_data dipakai sebagai cadangan.
          for (final key in const [
            'no_hp',
            'alamat',
            'address',
            'gender',
            'birth_date',
            'foto_profil',
            'foto_profil_url',
          ]) {
            if (userData[key] != null) updatedUser[key] = userData[key];
          }

          if (payload['role_data'] != null) {
            updatedUser['role_data'] = payload['role_data'];
            final roleData = payload['role_data'];
            if (roleData is Map) {
              for (final key in const [
                'no_hp',
                'alamat',
                'gender',
                'birth_date',
                'foto_profil',
                'foto_profil_url',
              ]) {
                if (roleData[key] != null) {
                  updatedUser[key] = roleData[key];
                }
              }
            }
          }

          // Foto profil harus mengikuti server: bila server mengirim null
          // (foto dihapus / belum ada), hapus nilai lama di lokal.
          if ((userData['foto_profil_url'] ?? payload['role_data']?['foto_profil_url']) == null) {
            updatedUser.remove('foto_profil_url');
          }

          await StorageService.saveUser(updatedUser);
          return updatedUser;
        }
      }
    } catch (_) {}
    return await StorageService.getUser();
  }

  /// Mengubah kata sandi user.
  /// Endpoint: `POST /api/change-password`
  static Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final response = await ApiClient.post(
      ApiConstants.changePassword,
      body: {'current_password': currentPassword, 'new_password': newPassword},
      requiresAuth: true,
    );

    if (response['success'] == true) {
      return {
        'success': true,
        'message': response['message'] ?? 'Kata sandi berhasil diperbarui',
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal mengubah kata sandi',
    };
  }

  /// Mengatur kata sandi awal bagi akun yang baru mendaftar lewat Google SSO
  /// setelah verifikasi OTP email selesai.
  /// Endpoint: `POST /api/set-initial-password`
  ///
  /// Bila [pendingToken] diberikan, sesi baru disimpan ke [StorageService]
  /// setelah password berhasil diatur (mencegah auto-login saat user menutup app).
  static Future<Map<String, dynamic>> setInitialPassword({
    required String password,
    required String passwordConfirmation,
    String? pendingToken,
    String? pendingRole,
    Map<String, dynamic>? pendingUser,
  }) async {
    final bool hasPending = pendingToken != null && pendingToken.isNotEmpty;
    if (hasPending) {
      await StorageService.saveToken(pendingToken);
    }

    final response = await ApiClient.post(
      ApiConstants.setInitialPassword,
      body: {
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
      requiresAuth: true,
    );

    if (response['success'] == true) {
      if (hasPending) {
        await StorageService.saveRole(pendingRole ?? 'masyarakat');
        if (pendingUser != null) {
          await StorageService.saveUser(pendingUser);
        }
      }
      return {
        'success': true,
        'message': response['message'] ?? 'Kata sandi berhasil diatur.',
      };
    }

    if (hasPending) {
      await StorageService.clearAll();
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal mengatur kata sandi.',
      'isNetworkError': response['isNetworkError'] == true,
      'statusCode': response['statusCode'],
    };
  }

  /// Update profil ke server Laravel lalu sinkronkan ke lokal
  static Future<Map<String, dynamic>> updateProfile({
    required String name,
    String? phone,
    String? address,
    String? birthDate,
    String? gender,
  }) async {
    final response = await ApiClient.put(
      ApiConstants.me,
      body: {
        'name': name,
        if (phone != null && phone.isNotEmpty) 'no_hp': phone,
        if (address != null && address.isNotEmpty) 'address': address,
        if (birthDate != null && birthDate.isNotEmpty) 'birth_date': birthDate,
        if (gender != null && gender.isNotEmpty) 'gender': gender,
      },
    );

    if (response['success'] == true) {
      final body = response['data'];
      if (body is Map && body['user'] is Map) {
        final currentUser = await StorageService.getUser() ?? {};
        final updatedUser = Map<String, dynamic>.from(currentUser);
        final serverUser = Map<String, dynamic>.from(body['user'] as Map);
        updatedUser.addAll(serverUser);
        if (body['role'] != null) updatedUser['role'] = body['role'];
        if (body['role_data'] != null) {
          updatedUser['role_data'] = body['role_data'];
        }
        await StorageService.saveUser(updatedUser);
      }
      final synced = await syncUser();
      return {
        'success': true,
        'message': response['message'] ?? 'Profil berhasil diperbarui',
        'user': synced,
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal memperbarui profil',
    };
  }

  /// Unggah foto profil masyarakat ke server.
  ///
  /// Endpoint: `POST /api/user/foto-profil` (multipart/form-data, field `foto`)
  static Future<Map<String, dynamic>> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileName,
    String fieldName = 'foto',
  }) async {
    final response = await ApiClient.postMultipart(
      ApiConstants.uploadFotoProfil,
      fields: const {},
      files: [(fieldName: fieldName, bytes: bytes, fileName: fileName)],
    );

    if (response['success'] == true) {
      await syncUser();
      return {
        'success': true,
        'message': response['message'] ?? 'Foto profil berhasil diperbarui',
      };
    }

    return {
      'success': false,
      'message': response['message'] ?? 'Gagal mengunggah foto profil',
    };
  }

  /// Hapus foto profil masyarakat (kembali ke avatar inisial).
  ///
  /// Endpoint: `DELETE /api/user/foto-profil`
  static Future<Map<String, dynamic>> deleteProfilePhoto() async {
    final response = await ApiClient.delete(ApiConstants.uploadFotoProfil);
    if (response['success'] == true) {
      await syncUser();
      return {
        'success': true,
        'message': response['message'] ?? 'Foto profil berhasil dihapus',
      };
    }
    return {
      'success': false,
      'message': response['message'] ?? 'Gagal menghapus foto profil',
    };
  }
}
