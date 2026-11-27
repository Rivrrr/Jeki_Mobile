import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:infrast/core/constants/api_constants.dart';
import 'package:infrast/core/services/api_client.dart';
import 'package:infrast/core/services/firebase_bootstrap.dart';
import 'package:infrast/core/services/notification_settings_service.dart';
import 'package:infrast/core/services/storage_service.dart';
import 'package:infrast/routes/app_routes.dart';

/// Service untuk menangani Notifikasi Push menggunakan Firebase Cloud Messaging (FCM).
/// Mengelola pendaftaran token, pendengaran pesan masuk, dan integrasi notifikasi.
class NotificationService {
  NotificationService._();

  // Global Key untuk navigasi tanpa Context (dibutuhkan untuk notifikasi background)
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static final FirebaseMessaging _fcm = FirebaseMessaging.instance;

  /// Nama channel Android. HARUS sama dengan `android.notification.channel_id`
  /// yang dikirim backend (`FCMService`), jika tidak suara/prioritas hilang.
  static const String androidChannelId = 'jeki_notifications';
  static const String androidChannelName = 'Notifikasi JEKI';
  static const String androidChannelDescription =
      'Pemberitahuan status laporan dan tugas pekerjaan';

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  /// `true` bila Firebase berhasil diinisialisasi di platform ini.
  static bool _ready = false;
  static bool get isReady => _ready;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    androidChannelId,
    androidChannelName,
    description: androidChannelDescription,
    importance: Importance.max,
    playSound: true,
  );

  static String _channelIdFor({required bool sound, required bool vibration}) {
    if (sound && vibration) return 'jeki_notif_sv';
    if (sound && !vibration) return 'jeki_notif_s';
    if (!sound && vibration) return 'jeki_notif_v';
    return 'jeki_notif_silent';
  }

  static List<AndroidNotificationChannel> get _preferenceChannels => [
    _channel,
    const AndroidNotificationChannel(
      'jeki_notif_sv',
      'Notifikasi JEKI (Suara & Getar)',
      description: androidChannelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    ),
    const AndroidNotificationChannel(
      'jeki_notif_s',
      'Notifikasi JEKI (Suara)',
      description: androidChannelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: false,
    ),
    const AndroidNotificationChannel(
      'jeki_notif_v',
      'Notifikasi JEKI (Getar)',
      description: androidChannelDescription,
      importance: Importance.max,
      playSound: false,
      enableVibration: true,
    ),
    const AndroidNotificationChannel(
      'jeki_notif_silent',
      'Notifikasi JEKI (Hening)',
      description: androidChannelDescription,
      importance: Importance.high,
      playSound: false,
      enableVibration: false,
    ),
  ];

  /// Inisialisasi Firebase, channel Android, dan setup listener notifikasi.
  static Future<void> initialize() async {
    try {
      final ok = await FirebaseBootstrap.initialize();
      if (!ok) {
        debugPrint('Notifikasi push nonaktif: Firebase belum siap.');
        return;
      }
      _ready = true;

      // Channel harus dibuat lebih dulu, kalau tidak notifikasi Android 8+
      // tetap tampil tetapi tanpa suara dan tanpa heads-up.
      await _initLocalNotifications();

      final settings = await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional) {
        debugPrint('User granted permission for notifications');
      }

      // Listener tetap dipasang walau izin belum diberikan: bila pengguna
      // mengizinkan belakangan (halaman Pengaturan), push langsung tertangani.
      _setupListeners();
      syncPreferencesWithBackend();
    } catch (e) {
      debugPrint('Firebase Initialization Error: $e');
    }
  }

  /// Buat channel Android + daftarkan handler foreground.
  static Future<void> _initLocalNotifications() async {
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    try {
      await _local.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) return;
          final id = int.tryParse(payload);
          if (id != null) {
            navigatorKey.currentState?.pushNamed(
              AppRoutes.laporanDetail,
              arguments: id,
            );
          }
        },
      );
      final androidImpl = _local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        for (final ch in _preferenceChannels) {
          await androidImpl.createNotificationChannel(ch);
        }
      }
    } catch (e) {
      debugPrint('Gagal menyiapkan channel notifikasi lokal: $e');
    }
  }

  /// Tampilkan notifikasi sebagai heads-up banner di Android saat app aktif.
  static Future<void> _showForegroundNotification(
    RemoteMessage message, {
    bool sound = true,
    bool vibration = true,
  }) async {
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'Notifikasi JEKI';
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        '';
    final laporanId = message.data['laporan_id']?.toString();
    final channelId = _channelIdFor(sound: sound, vibration: vibration);

    try {
      await _local.show(
        message.hashCode,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            androidChannelName,
            channelDescription: androidChannelDescription,
            importance: Importance.max,
            priority: Priority.high,
            playSound: sound,
            enableVibration: vibration,
            icon: '@mipmap/ic_launcher',
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
        payload: laporanId,
      );
    } catch (e) {
      debugPrint('Gagal menampilkan notifikasi foreground: $e');
    }
  }

  /// ScaffoldMessenger global supaya pesan foreground bisa ditampilkan dari
  /// mana pun tanpa BuildContext (listener FCM hidup di luar widget tree).
  static final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static void _setupListeners() {
    // Foreground Messages — push tidak dirender OS saat app aktif, jadi
    // banner heads-up ditampilkan lewat notification channel sesuai preferensi
    // pengguna (aktif/nonaktif, bunyi, getar, serta filter jenis notifikasi).
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      debugPrint('Foreground Message: ${message.notification?.title}');

      final title = message.notification?.title ?? message.data['title'];
      final body = message.notification?.body ?? message.data['body'];
      if (title == null && body == null) return;

      final prefs = await NotificationSettingsService.getAll();
      final enabled = prefs[NotificationSettingsService.keyEnabled] ?? true;
      final sound = prefs[NotificationSettingsService.keySound] ?? true;
      final vibration = prefs[NotificationSettingsService.keyVibration] ?? true;
      final allowLaporan =
          prefs[NotificationSettingsService.keyLaporanUpdate] ?? true;
      final allowPengumuman =
          prefs[NotificationSettingsService.keyPengumuman] ?? true;

      final type =
          (message.data['type'] ?? message.data['kategori'] ?? '')
              .toString()
              .toLowerCase();
      final isSecurity = type == 'security' || type == 'keamanan';

      // Notifikasi keamanan tetap tampil walau notifikasi dimatikan.
      if (!enabled && !isSecurity) return;
      if (!isSecurity) {
        final isPengumuman =
            type == 'pengumuman' || type == 'announcement' || type == 'info';
        final isLaporan =
            message.data.containsKey('laporan_id') || type.contains('laporan');
        if (isPengumuman && !allowPengumuman) return;
        if (isLaporan && !allowLaporan) return;
      }

      await _showForegroundNotification(
        message,
        sound: sound,
        vibration: vibration,
      );

        // Snackbar tetap dipakai sebagai umpan balik in-app (mis. saat izin
        // notifikasi belum diberikan sehingga banner tidak muncul).
        final messenger = messengerKey.currentState;
        if (messenger == null) return;

        messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1F2937),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null)
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                if (body != null)
                  Text(
                    body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
              ],
            ),
            action: SnackBarAction(
              label: 'Lihat',
              textColor: Colors.white,
              onPressed: () => _handleNavigation(message),
            ),
          ),
        );
    });

    // 2. Background/Terminated Messages (User klik notifikasi)
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleNavigation(message);
    });

    // 3. Handle if app is opened from terminated state via notification
    _handleInitialMessage();
  }

  static Future<void> _handleInitialMessage() async {
    RemoteMessage? initialMessage = await _fcm.getInitialMessage();
    if (initialMessage != null) {
      _handleNavigation(initialMessage);
    }
  }

  static void _handleNavigation(RemoteMessage message) {
    final data = message.data;
    if (data.containsKey('laporan_id')) {
      final laporanId = int.tryParse(data['laporan_id'].toString());
      if (laporanId != null) {
        debugPrint('Navigating to Laporan Detail: $laporanId');
        navigatorKey.currentState?.pushNamed(
          AppRoutes.laporanDetail, 
          arguments: laporanId,
        );
      }
    }
  }

  static Future<String?> getToken() async {
    try {
      return await _fcm.getToken();
    } catch (e) {
      debugPrint('Error fetching FCM token: $e');
      return null;
    }
  }

  /// Periksa apakah izin notifikasi sudah diberikan pengguna.
  ///
  /// Mengembalikan `false` bila Firebase belum siap atau terjadi error, agar
  /// halaman pengaturan menampilkan tombol "Izinkan Akses".
  static Future<bool> getPermissionStatus() async {
    try {
      final settings = await _fcm.getNotificationSettings();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint('Error reading notification permission: $e');
      return false;
    }
  }

  /// Minta izin notifikasi ke pengguna. Mengembalikan `true` bila diizinkan.
  static Future<bool> requestPermission() async {
    try {
      final settings = await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (granted) _setupListeners();
      return granted;
    } catch (e) {
      debugPrint('Error requesting notification permission: $e');
      return false;
    }
  }

  static Future<void> unsubscribeFromTopic(String topic) async {
    await _fcm.unsubscribeFromTopic(topic);
  }

  static Future<void> subscribeToTopic(String topic) async {
    await _fcm.subscribeToTopic(topic);
  }

  /// Terapkan preferensi notifikasi ke FCM (token backend & subscription topic).
  /// Dipanggil saat inisialisasi maupun saat pengguna mengubah sakelar di halaman
  /// Pengaturan Notifikasi.
  static Future<void> syncPreferencesWithBackend() async {
    try {
      final prefs = await NotificationSettingsService.getAll();
      final enabled = prefs[NotificationSettingsService.keyEnabled] ?? true;
      final allowLaporan =
          prefs[NotificationSettingsService.keyLaporanUpdate] ?? true;
      final allowPengumuman =
          prefs[NotificationSettingsService.keyPengumuman] ?? true;

      if (_ready) {
        if (enabled && allowPengumuman) {
          await _fcm.subscribeToTopic('pengumuman').catchError((_) {});
        } else {
          await _fcm.unsubscribeFromTopic('pengumuman').catchError((_) {});
        }
        if (enabled && allowLaporan) {
          await _fcm.subscribeToTopic('laporan_update').catchError((_) {});
        } else {
          await _fcm.unsubscribeFromTopic('laporan_update').catchError((_) {});
        }
      }

      final hasToken = await StorageService.hasToken();
      if (!hasToken) return;

      if (enabled) {
        if (!_ready) return;
        final token = await getToken();
        if (token != null && token.isNotEmpty) {
          final platform = kIsWeb
              ? 'web'
              : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');
          await ApiClient.post(
            ApiConstants.updateFcmToken,
            body: {'fcm_token': token, 'platform': platform},
          );
        }
      } else {
        await ApiClient.delete(ApiConstants.deleteFcmToken);
      }
    } catch (e) {
      debugPrint('Gagal menyinkronkan preferensi notifikasi: $e');
    }
  }
}
