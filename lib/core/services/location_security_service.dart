import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

/// Layanan deteksi & pemblokiran Fake GPS / Lokasi Tiruan (Mock Location)
/// untuk menjaga keaslian data laporan masyarakat dan kehadiran petugas pelaksana.
class LocationSecurityService {
  LocationSecurityService._();

  /// Mengecek apakah objek [Position] terdeteksi sebagai lokasi palsu/tiruan (mocked).
  static bool isMocked(Position? position) {
    if (position == null) return false;
    return position.isMocked;
  }

  /// Memverifikasi keaslian lokasi perangkat secara aktif.
  ///
  /// Mengembalikan `true` bila lokasi perangkat asli (bukan Fake GPS).
  /// Mengembalikan `false` dan menampilkan dialog pemblokiran bila Fake GPS terdeteksi.
  static Future<bool> verifyRealLocation(
    BuildContext context, {
    bool showDialog = true,
  }) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return true; // Biarkan flow izin/layanan lokasi standar yang menangani
      }

      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return true;
      }

      // Periksa last known position terlebih dahulu
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null && lastPos.isMocked) {
        if (showDialog && context.mounted) {
          await showFakeGpsDialog(context);
        }
        return false;
      }

      // Ambil posisi presisi tinggi perangkat saat ini
      final currentPos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 5),
        ),
      );

      if (currentPos.isMocked) {
        if (showDialog && context.mounted) {
          await showFakeGpsDialog(context);
        }
        return false;
      }

      return true;
    } catch (_) {
      // Bila terjadi timeout pembacaan sensor GPS, jangan blokir (hindari false positive)
      return true;
    }
  }

  /// Menampilkan modal/dialog pemblokiran Fake GPS yang tidak dapat ditutup
  /// kecuali pengguna menonaktifkan aplikasi Fake GPS atau menutup peringatan.
  static Future<void> showFakeGpsDialog(
    BuildContext context, {
    VoidCallback? onSettingsOpened,
  }) async {
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFCA5A5), width: 2),
                ),
                child: const Icon(
                  Icons.wrong_location_rounded,
                  size: 40,
                  color: Color(0xFFDC2626),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Lokasi Tiruan Terdeteksi!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Aplikasi JEKI mendeteksi penggunaan Fake GPS atau Lokasi Tiruan (Mock Location).\n\n'
                'Untuk menjaga keaslian data laporan masyarakat dan integritas kerja tim pelaksana, tindakan ini DIBLOKIR.\n\n'
                'Silakan matikan aplikasi Fake GPS dan nonaktifkan opsi Mock Location di Pengaturan Pengembang perangkat Anda.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF475569),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    await Geolocator.openLocationSettings();
                    onSettingsOpened?.call();
                  },
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Buka Pengaturan Lokasi'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text(
                    'Mengerti & Tutup',
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
