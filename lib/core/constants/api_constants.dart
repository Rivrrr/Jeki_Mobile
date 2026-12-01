import 'dart:async';
import 'dart:io' show Platform, NetworkInterface, InternetAddressType;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:infrast/core/services/storage_service.dart';

enum ApiRuntime { desktop, emulator, physical }

/// URL backend Laravel dengan deteksi otomatis:
/// laptop/desktop, Android/iOS emulator, dan HP fisik.
class ApiConstants {
  ApiConstants._();

  /// Port default backend Laravel dev server.
  static const int _defaultPort = 8000;
  static const String _apiPath = '/api';

  /// OAuth 2.0 Web Client ID untuk Google Sign-In (aud klaim token).
  static const String googleServerClientId =
      '861019284438-h2db8t1cjlenqmffmopu3f5ugqdabv17.apps.googleusercontent.com';

  static String? _cachedWorkingUrl;
  static Completer<String>? _ongoingDiscovery;
  static ApiRuntime? _runtimeCache;
  static DateTime? _lastResetTime;

  /// Override eksplisit lewat `--dart-define=API_BASE_URL=...`.
  /// Nilai ini menang atas `.env`.
  static const String _envBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Membaca `API_BASE_URL` dari `.env` (di-asset lewat pubspec.yaml).
  /// `flutter_dotenv` sudah di-load di `main()`, tetapi tetap dijaga agar
  /// aman ketika unit test / pemanggilan awal belum menyiapkan `.env`.
  static String? _dotenvBaseUrl() {
    try {
      final value = dotenv.env['API_BASE_URL'];
      if (value == null) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// Prioritas: `--dart-define` → `.env` → deteksi otomatis.
  static String? _configuredBaseUrl() {
    final fromDefine = _sanitizeBaseUrl(_envBaseUrl);
    if (fromDefine != null) return fromDefine;
    return _sanitizeBaseUrl(_dotenvBaseUrl());
  }

  static const String userNetworkTitle = 'Tidak Dapat Terhubung';
  static const String userNetworkMessage =
      'Layanan JEKI sedang tidak bisa dijangkau. Periksa koneksi internet Anda, lalu coba masuk kembali.';
  static const List<String> userNetworkSteps = [
    'Pastikan HP atau perangkat Anda terhubung ke internet.',
    'Jika memakai Wi-Fi, pastikan sinyalnya stabil.',
    'Tunggu beberapa saat, lalu tekan Masuk lagi.',
  ];

  static Future<ApiRuntime> detectRuntime() async {
    if (_runtimeCache != null) return _runtimeCache!;

    if (kIsWeb) {
      _runtimeCache = ApiRuntime.desktop;
      return _runtimeCache!;
    }

    try {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        _runtimeCache = ApiRuntime.desktop;
        return _runtimeCache!;
      }

      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await plugin.androidInfo;
        _runtimeCache = info.isPhysicalDevice
            ? ApiRuntime.physical
            : ApiRuntime.emulator;
        return _runtimeCache!;
      }
      if (Platform.isIOS) {
        final info = await plugin.iosInfo;
        _runtimeCache = info.isPhysicalDevice
            ? ApiRuntime.physical
            : ApiRuntime.emulator;
        return _runtimeCache!;
      }
    } catch (_) {}

    _runtimeCache = ApiRuntime.desktop;
    return _runtimeCache!;
  }

  static String _urlForHost(String host) =>
      'http://$host:$_defaultPort$_apiPath';

  static List<String> get candidateUrls {
    final env = _configuredBaseUrl();
    if (kIsWeb) {
      return _dedupe([
        ?env,
        _urlForHost('127.0.0.1'),
        _urlForHost('localhost'),
      ]);
    }

    try {
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        return _dedupe([
          ?env,
          _urlForHost('127.0.0.1'),
          _urlForHost('localhost'),
        ]);
      }
    } catch (_) {}

    return _dedupe([?env, _urlForHost('127.0.0.1')]);
  }

  static String get defaultBaseUrl => candidateUrls.first;

  static String? _sanitizeBaseUrl(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    final noTrailingSlash = value.endsWith('/')
        ? value.substring(0, value.length - 1)
        : value;
    return noTrailingSlash.endsWith('/api')
        ? noTrailingSlash
        : '$noTrailingSlash/api';
  }

  static List<String> _dedupe(List<String> urls) {
    final seen = <String>{};
    final result = <String>[];
    for (final u in urls) {
      if (seen.add(u)) result.add(u);
    }
    return result;
  }

  static bool _isEmulatorHost(String url) {
    return url.contains('10.0.2.2') || url.contains('10.0.3.2');
  }

  static bool _isLoopbackHost(String url) {
    return url.contains('127.0.0.1') || url.contains('localhost');
  }

  static bool _isCompatibleSavedUrl(String url, ApiRuntime runtime) {
    switch (runtime) {
      case ApiRuntime.desktop:
        return _isLoopbackHost(url) || !_isEmulatorHost(url);
      case ApiRuntime.emulator:
        return _isEmulatorHost(url) || _isLoopbackHost(url);
      case ApiRuntime.physical:
        return !_isEmulatorHost(url);
    }
  }

  static Future<bool> _isReachable(
    String baseUrl, {
    int timeoutMs = 1200,
  }) async {
    try {
      final healthUri = Uri.parse(endpoint('/health', baseUrl));
      final res = await http
          .get(healthUri)
          .timeout(Duration(milliseconds: timeoutMs));
      if (res.statusCode > 0 && res.statusCode < 500) return true;
    } catch (_) {
      try {
        final secUri = Uri.parse(endpoint('/kecamatan', baseUrl));
        final res = await http
            .get(secUri)
            .timeout(Duration(milliseconds: timeoutMs));
        if (res.statusCode > 0 && res.statusCode < 500) return true;
      } catch (_) {}
    }
    return false;
  }

  static bool _isPrivateLanIp(String ip) {
    if (ip.startsWith('192.168.')) return true;
    if (ip.startsWith('10.')) {
      if (ip.startsWith('10.0.2.') || ip.startsWith('10.0.3.')) return false;
      return true;
    }
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]) ?? 0;
      return second >= 16 && second <= 31;
    }
    return false;
  }

  /// Alamat IPv4 HP fisik di jaringan lokal (Wi-Fi / hotspot).
  static Future<List<String>> _localLanIpv4s() async {
    if (kIsWeb) return const [];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final list = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (_isPrivateLanIp(ip) && !list.contains(ip)) {
            list.add(ip);
          }
        }
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  /// Bentuk alamat kandidat tanpa memindai seluruh subnet.
  static Future<List<String>> _physicalDeviceCandidates() async {
    final env = _configuredBaseUrl();
    final deviceIps = await _localLanIpv4s();
    final isEnvLoopback = env != null && _isLoopbackHost(env);

    final urls = <String>[
      // Jika env diisi IP non-loopback (misalnya IP LAN laptop), jadikan prioritas utama
      if (env != null && !isEnvLoopback && _isCompatibleSavedUrl(env, ApiRuntime.physical)) env,
      // USB debugging: adb reverse tcp:8000 tcp:8000
      _urlForHost('127.0.0.1'),
      // Jika env loopback, tetap sertakan
      if (isEnvLoopback) env,
    ];

    // Priority hosts mencakup host 1..35 berurutan (mencakup IP laptop tipikal),
    // disusul range 100..120 dan gateway umum.
    final priorityHosts = <int>{
      ...List.generate(35, (i) => i + 1), // 1 s/d 35
      ...List.generate(21, (i) => 100 + i), // 100 s/d 120
      254,
    }.toList();

    for (final deviceIp in deviceIps) {
      final parts = deviceIp.split('.');
      if (parts.length != 4) continue;
      final subnet = '${parts[0]}.${parts[1]}.${parts[2]}';
      final ownOctet = int.tryParse(parts[3]) ?? -1;

      for (final host in priorityHosts) {
        if (host == ownOctet) continue;
        urls.add(_urlForHost('$subnet.$host'));
      }
    }

    return _dedupe(urls);
  }

  static Future<List<String>> _candidatesFor(ApiRuntime runtime) async {
    final env = _configuredBaseUrl();
    switch (runtime) {
      case ApiRuntime.desktop:
        return _dedupe([
          ?env,
          _urlForHost('127.0.0.1'),
          _urlForHost('localhost'),
        ]);
      case ApiRuntime.emulator:
        // Emulator: `10.0.2.2` memetakan ke loopback host. Bila URL dari
        // `.env` menunjuk IP LAN, host itu tetap dicoba lebih dulu, disusul
        // host emulator standar, lalu IP LAN hasil deteksi (berguna untuk
        // Genymotion/emulator lain atau backend yang tidak di-bind ke
        // 127.0.0.1).
        final lanHosts = await _localLanIpv4s();
        return _dedupe([
          if (env != null && _isCompatibleSavedUrl(env, runtime)) env,
          _urlForHost('10.0.2.2'),
          _urlForHost('10.0.3.2'),
          _urlForHost('127.0.0.1'),
          if (env == null) ...lanHosts.map(_urlForHost),
        ]);
      case ApiRuntime.physical:
        return _physicalDeviceCandidates();
    }
  }

  static Future<String?> _findFirstWorkingUrl(List<String> candidates) async {
    if (candidates.isEmpty) return null;

    const batchSize =
        50; // Increased batch size for faster discovery on physical devices
    for (var i = 0; i < candidates.length; i += batchSize) {
      final end = (i + batchSize < candidates.length)
          ? i + batchSize
          : candidates.length;
      final batch = candidates.sublist(i, end);
      final found = await _probeBatch(batch);
      if (found != null) return found;
    }
    return null;
  }

  static Future<String?> _probeBatch(List<String> candidates) {
    if (candidates.isEmpty) return Future.value(null);

    final completer = Completer<String?>();
    var pending = candidates.length;

    for (final url in candidates) {
      _isReachable(url)
          .then((ok) {
            if (ok && !completer.isCompleted) {
              completer.complete(url);
            }
          })
          .catchError((_) {
            // Abaikan error per kandidat
          })
          .whenComplete(() {
            pending--;
            if (pending == 0 && !completer.isCompleted) {
              completer.complete(null);
            }
          });
    }

    return completer.future;
  }

  static Future<String> getActiveBaseUrl() async {
    if (_cachedWorkingUrl != null) return _cachedWorkingUrl!;

    if (_ongoingDiscovery != null) {
      return _ongoingDiscovery!.future;
    }

    final completer = Completer<String>();
    _ongoingDiscovery = completer;

    try {
      final runtime = await detectRuntime();

      final savedUrl = _sanitizeBaseUrl(await StorageService.getBaseUrl());
      if (savedUrl != null && _isCompatibleSavedUrl(savedUrl, runtime)) {
        final ok = await _isReachable(savedUrl, timeoutMs: 1500);
        if (ok) {
          _cachedWorkingUrl = savedUrl;
          completer.complete(savedUrl);
          _ongoingDiscovery = null;
          return savedUrl;
        }
        await StorageService.clearBaseUrl();
      } else if (savedUrl != null) {
        await StorageService.clearBaseUrl();
      }

      final candidates = await _candidatesFor(runtime);
      final working = await _findFirstWorkingUrl(candidates);
      if (working != null) {
        _cachedWorkingUrl = working;
        StorageService.saveBaseUrl(working).ignore();
        completer.complete(working);
        _ongoingDiscovery = null;
        return working;
      }

      final fallback = candidates.isNotEmpty
          ? candidates.first
          : defaultBaseUrl;
      completer.complete(fallback);
      _ongoingDiscovery = null;
      return fallback;
    } catch (_) {
      final fallback = defaultBaseUrl;
      completer.complete(fallback);
      _ongoingDiscovery = null;
      return fallback;
    }
  }

  static void warmup() {
    getActiveBaseUrl().ignore();
  }

  /// Reset cache hanya jika sudah lebih dari 30 detik sejak reset terakhir.
  /// Ini mencegah "storm" re-discovery saat banyak request gagal bersamaan.
  static void resetCache({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        _lastResetTime != null &&
        now.difference(_lastResetTime!).inSeconds < 30) {
      return; // Terlalu cepat — abaikan reset ini
    }
    _lastResetTime = now;
    _cachedWorkingUrl = null;
  }

  static Future<bool> canConnect([String? customBaseUrl]) async {
    final normalized = _sanitizeBaseUrl(customBaseUrl);
    if (normalized != null) {
      return _isReachable(normalized);
    }
    resetCache();
    final active = await getActiveBaseUrl();
    return _isReachable(active);
  }

  static String get baseUrl => _cachedWorkingUrl ?? defaultBaseUrl;

  /// Base URL server tanpa akhiran `/api` (untuk mengakses `/media/...`).
  static String get serverBaseUrl {
    final raw = baseUrl;
    return raw.endsWith('/api') ? raw.substring(0, raw.length - 4) : raw;
  }

  /// Normalisasi URL atau path media (`/media/...`) agar selalu memakai
  /// host server yang sedang aktif, termasuk bila data cache masih memakai IP lama.
  static String? resolveMediaUrl(String? rawUrlOrPath) {
    if (rawUrlOrPath == null) return null;
    final trimmed = rawUrlOrPath.trim();
    if (trimmed.isEmpty) return null;

    final server = serverBaseUrl;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final idx = trimmed.indexOf('/media/');
      if (idx != -1) {
        return '$server${trimmed.substring(idx)}';
      }
      return trimmed;
    }

    final clean = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    return clean.startsWith('media/') ? '$server/$clean' : '$server/media/$clean';
  }

  static String endpoint(String path, [String? base]) {
    final root = base ?? baseUrl;
    final cleanRoot = root.endsWith('/')
        ? root.substring(0, root.length - 1)
        : root;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return '$cleanRoot$cleanPath';
  }

  static String get health => endpoint('/health');
  static String get login => endpoint('/login');
  static String get register => endpoint('/register');

  /// Minta kode OTP WhatsApp untuk verifikasi nomor HP.
  /// Body: `{ no_hp, purpose }` — `purpose`: `register` | `login`.
  static String get otpRequest => endpoint('/otp/request');

  /// Verifikasi kode OTP, balas `verification_token` sekali pakai.
  static String get otpVerify => endpoint('/otp/verify');

  /// Minta kode OTP verifikasi email (registrasi tahap awal, cukup email).
  /// Body: `{ email, purpose }` — `purpose`: `register`.
  static String get emailOtpRequest => endpoint('/email/otp/request');

  /// Verifikasi kode OTP email, balas `verification_token` sekali pakai.
  static String get emailOtpVerify => endpoint('/email/otp/verify');

  /// Status kelengkapan profil masyarakat (gate sebelum membuat laporan).
  static String get profileStatus => endpoint('/user/profile-status');

  static String get googleLogin => endpoint('/auth/google');

  /// Langkah kedua SSO Google: tukar kode OTP email dengan token akses.
  static String get googleVerifyEmail =>
      endpoint('/auth/google/verify-email');
  static String get logout => endpoint('/logout');
  static String get me => endpoint('/user');
  static String get changePassword => endpoint('/change-password');
  static String get setInitialPassword => endpoint('/set-initial-password');
  static String get uploadFotoProfil => endpoint('/user/foto-profil');
  static String get updateFcmToken => endpoint('/user/update-fcm-token');
  static String get deleteFcmToken => endpoint('/user/fcm-token');

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);
}
