import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Service untuk menyimpan dan mengambil data autentikasi secara lokal
/// menggunakan [SharedPreferences].
///
/// Data yang disimpan:
/// - [_keyToken]    : Bearer token dari Laravel Sanctum
/// - [_keyUserData] : Data user dalam format JSON string
/// - [_keyRole]     : Role user (masyarakat / pelaksana / admin)
class StorageService {
  StorageService._(); // prevent instantiation

  static const String _keyToken = 'auth_token';
  static const String _keyUserData = 'user_data';
  static const String _keyBaseUrl = 'custom_base_url';
  static const String _keyRole = 'user_role';

  // ─── Base URL ──────────────────────────────────────────────────────────────

  /// Simpan custom base URL ke SharedPreferences.
  static Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, url);
  }

  /// Ambil custom base URL. Mengembalikan `null` jika belum ada pengaturan kustom.
  static Future<String?> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyBaseUrl);
  }

  /// Hapus kustomisasi base URL dan kembali ke bawaan sistem.
  static Future<void> clearBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyBaseUrl);
  }

  // ─── Token ─────────────────────────────────────────────────────────────────

  /// Simpan token Sanctum ke SharedPreferences.
  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyToken, token);
  }

  /// Ambil token yang tersimpan. Mengembalikan `null` jika belum login.
  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyToken);
  }

  /// Periksa apakah token tersedia (user sudah login).
  static Future<bool> hasToken() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  // ─── User Data ─────────────────────────────────────────────────────────────

  /// Simpan data user sebagai JSON.
  static Future<void> saveUser(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    final savedUser = Map<String, dynamic>.from(user);
    final roleData = savedUser['role_data'];
    final nestedUser = savedUser['user'];
    if (nestedUser is Map) {
      for (final key in ['foto_profil', 'foto_profil_url']) {
        // Gunakan nilai dari nested user hanya bila root belum ada
        savedUser[key] ??= nestedUser[key];
      }
    }
    if (roleData is Map) {
      for (final key in ['foto_profil', 'foto_profil_url']) {
        // role_data lebih diutamakan daripada nested user
        if (roleData[key] != null) savedUser[key] = roleData[key];
      }
    }
    await prefs.setString(_keyUserData, jsonEncode(savedUser));
    await saveProfilePhoto(savedUser);
  }

  /// Simpan foto profil secara terpisah agar logout tidak menghapus cache foto.
  static Future<void> saveProfilePhoto(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    final roleData = user['role_data'];
    final nestedUser = user['user'];
    final profileData = user['profile'];

    // Prioritas: data user root → nested user → role_data → profile
    // TIDAK menggunakan existingPhoto sebagai fallback agar foto lama
    // tidak menghalangi foto baru yang dikirim server.
    final photo =
        user['foto_profil'] ??
        (nestedUser is Map ? nestedUser['foto_profil'] : null) ??
        (roleData is Map ? roleData['foto_profil'] : null) ??
        (profileData is Map ? profileData['foto_profil'] : null);
    final photoUrl =
        user['foto_profil_url'] ??
        (nestedUser is Map ? nestedUser['foto_profil_url'] : null) ??
        (roleData is Map ? roleData['foto_profil_url'] : null) ??
        (profileData is Map ? profileData['foto_profil_url'] : null);

    if (photo is String && photo.isNotEmpty) {
      await prefs.setString('profile_photo', photo);
    } else if (photo == null) {
      // Server tidak mengirim foto → hapus cache lama
      await prefs.remove('profile_photo');
    }
    if (photoUrl is String && photoUrl.isNotEmpty) {
      await prefs.setString('profile_photo_url', photoUrl);
    } else if (photoUrl == null) {
      await prefs.remove('profile_photo_url');
    }
  }

  static Future<Map<String, dynamic>?> getProfilePhoto() async {
    final prefs = await SharedPreferences.getInstance();
    final photo = prefs.getString('profile_photo');
    final photoUrl = prefs.getString('profile_photo_url');
    if (photo == null && photoUrl == null) return null;
    return {'foto_profil': photo, 'foto_profil_url': photoUrl};
  }

  /// Ambil data user. Mengembalikan `null` jika belum tersimpan.
  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyUserData);
    if (raw == null) return null;
    final user = jsonDecode(raw) as Map<String, dynamic>;
    // Ambil foto dari cache terpisah — override ke user data bila ada,
    // tapi hanya bila user data sendiri tidak punya nilai.
    final savedPhoto = await getProfilePhoto();
    if (savedPhoto != null) {
      user['foto_profil'] ??= savedPhoto['foto_profil'];
      user['foto_profil_url'] ??= savedPhoto['foto_profil_url'];
      final roleData = user['role_data'];
      if (roleData is Map) {
        roleData['foto_profil'] ??= savedPhoto['foto_profil'];
        roleData['foto_profil_url'] ??= savedPhoto['foto_profil_url'];
      }
    }
    return user;
  }

  // ─── Role ──────────────────────────────────────────────────────────────────

  /// Simpan role user (masyarakat / pelaksana / admin).
  static Future<void> saveRole(String role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyRole, role);
  }

  /// Ambil role user yang tersimpan.
  /// Fallback ke field 'role' di data user jika key dedicated belum ada.
  static Future<String?> getRole() async {
    final prefs = await SharedPreferences.getInstance();
    final role = prefs.getString(_keyRole);
    if (role != null && role.isNotEmpty) return role;
    // Fallback: baca dari data user
    final user = await getUser();
    return user?['role'] as String?;
  }

  // ─── Clear ─────────────────────────────────────────────────────────────────

  /// Hapus semua data sesi (token + user + role). Dipanggil saat logout.
  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyToken);
    await prefs.remove(_keyUserData);
    await prefs.remove(_keyRole);
    // Cache foto dipertahankan lintas sesi login/logout.
  }
}
