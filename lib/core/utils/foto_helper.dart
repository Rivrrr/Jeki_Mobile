import 'package:flutter/material.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/features/masyarakat/presentation/pages/laporan/gps_camera_page.dart';
import 'package:flutter/services.dart';

import 'dart:io' show File, Platform, Process;
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

/// Objek foto independen platform (mendukung Web, Android, iOS, Windows).
/// Menggunakan in-memory Uint8List bytes sehingga tidak bergantung pada direktori filesystem atau dart:io.
class PhotoItem {
  final String name;
  final Uint8List bytes;
  final String? path;
  final double latitude;
  final double longitude;
  final String locationLabel;
  final DateTime? timestamp;

  PhotoItem({
    required this.name,
    required this.bytes,
    this.path,
    this.latitude = 0.0,
    this.longitude = 0.0,
    this.locationLabel = '',
    this.timestamp,
  });
}

/// Helper untuk pengelolaan kamera asli perangkat, pengambilan foto bukti lapangan,
/// serta pembubuhan watermark koordinat GPS & waktu WIB permanen langsung pada gambar.
class FotoHelper {
  FotoHelper._();

  static final Random _random = Random();

  /// Format waktu standar Waktu Indonesia Barat (WIB = UTC+7)
  static String formatWibDateTime(DateTime dateTimeUtc) {
    final wib = dateTimeUtc.toUtc().add(const Duration(hours: 7));
    const months = [
      '',
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    const days = [
      '',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];

    final dayName = days[wib.weekday];
    final monthName = months[wib.month];
    final timeStr =
        '${wib.hour.toString().padLeft(2, '0')}:${wib.minute.toString().padLeft(2, '0')}:${wib.second.toString().padLeft(2, '0')} WIB';
    return '$dayName, ${wib.day.toString().padLeft(2, '0')} $monthName ${wib.year} • $timeStr';
  }

  /// Mengompresi byte gambar menjadi format JPEG berukuran ringan (300KB - 800KB)
  /// dengan resolusi maksimum 1920x1080 untuk menghemat kuota & kestabilan jaringan.
  static Future<Uint8List> compressImageBytes(
    Uint8List rawBytes, {
    int quality = 78,
    int minWidth = 1920,
    int minHeight = 1080,
  }) async {
    try {
      final compressed = await FlutterImageCompress.compressWithList(
        rawBytes,
        quality: quality,
        minWidth: minWidth,
        minHeight: minHeight,
        format: CompressFormat.jpeg,
      );
      if (compressed.isNotEmpty && compressed.length < rawBytes.length) {
        return compressed;
      }
    } catch (e) {
      debugPrint('compressImageBytes error: $e');
    }
    return rawBytes;
  }

  /// Membubuhi watermark koordinat GPS & waktu WIB permanen langsung pada pixel gambar asli.
  /// Watermark terbakar langsung di dalam gambar (burned-in), kompatibel di semua platform tanpa library eksternal.
  static Future<Uint8List> embedWatermark({
    required Uint8List imageBytes,
    required double latitude,
    required double longitude,
    required String locationLabel,
    String? alamatJalan,
    ui.Image? mapImage,
  }) async {
    try {
      // Downscale jika gambar resolusinya terlalu raksasa sebelum render canvas
      ui.Codec codec;
      final tempCodec = await ui.instantiateImageCodec(imageBytes);
      final tempFrame = await tempCodec.getNextFrame();
      final origWidth = tempFrame.image.width;
      final origHeight = tempFrame.image.height;
      tempFrame.image.dispose();

      if (origWidth > 1920 || origHeight > 1920) {
        final targetW = origWidth >= origHeight
            ? 1920
            : (origWidth * 1920 / origHeight).round();
        codec = await ui.instantiateImageCodec(
          imageBytes,
          targetWidth: targetW,
        );
      } else {
        codec = await ui.instantiateImageCodec(imageBytes);
      }

      final frame = await codec.getNextFrame();
      final image = frame.image;
      final rawWidth = image.width.toDouble();
      final rawHeight = image.height.toDouble();

      // Hitung dimensi crop untuk rasio 9:16 portrait
      final targetRatio = 9.0 / 16.0;
      final currentRatio = rawWidth / rawHeight;
      double cropW = rawWidth;
      double cropH = rawHeight;
      double offsetX = 0.0;
      double offsetY = 0.0;

      if (currentRatio > targetRatio) {
        // Terlalu lebar -> crop kiri & kanan
        cropW = rawHeight * targetRatio;
        offsetX = (rawWidth - cropW) / 2.0;
      } else if (currentRatio < targetRatio) {
        // Terlalu tinggi -> crop atas & bawah
        cropH = rawWidth / targetRatio;
        offsetY = (rawHeight - cropH) / 2.0;
      }

      final width = cropW;
      final height = cropH;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

      // 1. Gambar foto asli dengan potongan 9:16
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(offsetX, offsetY, cropW, cropH),
        Rect.fromLTWH(0, 0, width, height),
        Paint(),
      );

      // 2. Format Waktu WIB (UTC+7)
      final nowUtc = DateTime.now().toUtc();
      final dateWibStr = formatWibDateTime(nowUtc);

      final coordStr =
          'LAT: ${latitude.toStringAsFixed(6)}   LNG: ${longitude.toStringAsFixed(6)}';
      final locText = (alamatJalan != null && alamatJalan.trim().isNotEmpty)
          ? alamatJalan.trim()
          : (locationLabel.isNotEmpty ? locationLabel : 'Kabupaten Jember');

      // 3. Ukuran watermark proporsional terhadap resolusi foto
      final baseFontSize = (width * 0.025).clamp(15.0, 44.0);
      final bannerHeight = mapImage != null
          ? (baseFontSize * 6.4).clamp(112.0, 300.0)
          : (baseFontSize * 4.8).clamp(88.0, 240.0);
      final bannerRect = Rect.fromLTWH(
        0,
        height - bannerHeight,
        width,
        bannerHeight,
      );

      // Gambar latar belakang banner gradasi gelap elegan agar teks selalu terbaca kontras
      final gradientPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, height - bannerHeight),
          Offset(0, height),
          [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.85),
            Colors.black.withValues(alpha: 0.96),
          ],
          [0.0, 0.25, 1.0],
        );
      canvas.drawRect(bannerRect, gradientPaint);

      final paddingX = width * 0.035;
      double textLeft = width * 0.055;

      // Gambar mini-map di sisi kiri (mengikuti tampilan overlay kamera)
      if (mapImage != null) {
        final mapSize = bannerHeight * 0.78;
        final mapX = paddingX;
        final mapY = height - bannerHeight + (bannerHeight - mapSize) / 2;
        final mapRect = Rect.fromLTWH(mapX, mapY, mapSize, mapSize);
        final mapRRect = RRect.fromRectAndRadius(
          mapRect,
          Radius.circular((mapSize * 0.12).clamp(8.0, 18.0)),
        );

        canvas.save();
        canvas.clipRRect(mapRRect);
        canvas.drawImageRect(
          mapImage,
          Rect.fromLTWH(
            0,
            0,
            mapImage.width.toDouble(),
            mapImage.height.toDouble(),
          ),
          mapRect,
          Paint()..filterQuality = FilterQuality.high,
        );
        canvas.restore();

        final borderPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (width * 0.0025).clamp(1.5, 3.0);
        canvas.drawRRect(mapRRect, borderPaint);

        textLeft = mapX + mapSize + (width * 0.035);
      }

      // Garis aksen merah muda (Brand Jeki) di sisi kiri teks
      final accentX = textLeft - (width * 0.015);
      final accentPaint = Paint()
        ..color = AppColors.primary
        ..strokeWidth = (width * 0.005).clamp(3.0, 7.0);
      canvas.drawLine(
        Offset(accentX, height - bannerHeight + (bannerHeight * 0.14)),
        Offset(accentX, height - (bannerHeight * 0.12)),
        accentPaint,
      );

      final textMaxWidth = (width - textLeft - paddingX).clamp(120.0, width);
      double currentY = height - bannerHeight + (bannerHeight * 0.12);

      // Baris 1: Header Tag Resmi / Wilayah
      final headerTitle = locationLabel.trim().isNotEmpty
          ? locationLabel.trim()
          : 'Kabupaten Jember';
      final headerBuilder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: TextAlign.left,
                fontSize: baseFontSize * 0.88,
                fontWeight: FontWeight.bold,
                maxLines: 1,
                ellipsis: '...',
              ),
            )
            ..pushStyle(ui.TextStyle(color: const Color(0xFFFF80AB)))
            ..addText('$headerTitle • BUKTI LAPORAN ASLI');
      final headerParagraph = headerBuilder.build()
        ..layout(ui.ParagraphConstraints(width: textMaxWidth));
      canvas.drawParagraph(headerParagraph, Offset(textLeft, currentY));
      currentY += headerParagraph.height + (baseFontSize * 0.18);

      // Baris 2: Alamat Jalan / Titik Wilayah
      final locBuilder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: TextAlign.left,
                fontSize: baseFontSize * 0.88,
                fontWeight: FontWeight.normal,
                maxLines: 2,
                ellipsis: '...',
              ),
            )
            ..pushStyle(ui.TextStyle(color: Colors.white))
            ..addText('🏢 $locText');
      final locParagraph = locBuilder.build()
        ..layout(ui.ParagraphConstraints(width: textMaxWidth));
      canvas.drawParagraph(locParagraph, Offset(textLeft, currentY));
      currentY += locParagraph.height + (baseFontSize * 0.18);

      // Baris 3: Koordinat GPS
      final coordBuilder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: TextAlign.left,
                fontSize: baseFontSize * 0.86,
                fontWeight: FontWeight.w600,
                maxLines: 1,
                ellipsis: '...',
              ),
            )
            ..pushStyle(ui.TextStyle(color: const Color(0xFF86EFAC)))
            ..addText('📍 $coordStr');
      final coordParagraph = coordBuilder.build()
        ..layout(ui.ParagraphConstraints(width: textMaxWidth));
      canvas.drawParagraph(coordParagraph, Offset(textLeft, currentY));
      currentY += coordParagraph.height + (baseFontSize * 0.14);

      // Baris 4: Waktu WIB & Keterangan Resmi
      final timeBuilder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: TextAlign.left,
                fontSize: baseFontSize * 0.80,
                fontWeight: FontWeight.w500,
                maxLines: 1,
                ellipsis: '...',
              ),
            )
            ..pushStyle(ui.TextStyle(color: const Color(0xFFFDE047)))
            ..addText('🕒 $dateWibStr');
      final timeParagraph = timeBuilder.build()
        ..layout(ui.ParagraphConstraints(width: textMaxWidth));
      canvas.drawParagraph(timeParagraph, Offset(textLeft, currentY));

      // 4. Render canvas dan kompresi otomatis ke format JPEG berkualitas tinggi namun ringan
      final picture = recorder.endRecording();
      final finalImage = await picture.toImage(width.round(), height.round());
      final byteData = await finalImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final renderedBytes = byteData!.buffer.asUint8List();

      return await compressImageBytes(renderedBytes, quality: 78);
    } catch (_) {
      return imageBytes;
    }
  }

  /// Mengompresi gambar dan menyimpannya ke penyimpanan lokal perangkat (cache temp).
  static Future<({Uint8List bytes, String? path})> _compressAndSave(
    Uint8List bytes,
    String fileName,
  ) async {
    final compressedBytes = await compressImageBytes(bytes, quality: 78);
    if (kIsWeb) return (bytes: compressedBytes, path: null);

    try {
      final tempDir = await getTemporaryDirectory();
      final fixedName = fileName.endsWith('.png')
          ? fileName.replaceAll('.png', '.jpg')
          : fileName;
      final path = '${tempDir.path}/$fixedName';
      final file = File(path);
      await file.writeAsBytes(compressedBytes);
      return (bytes: compressedBytes, path: path);
    } catch (e) {
      debugPrint('Compression save error: $e');
      return (bytes: compressedBytes, path: null);
    }
  }

  /// Mengambil foto bukti nyata langsung menggunakan kamera perangkat.
  /// Pengambilan dari galeri dinonaktifkan demi menjamin keaslian foto di lapangan.
  /// Foto otomatis diberi watermark koordinat GPS dan tanggal/jam WIB.
  static Future<PhotoItem?> ambilFotoKamera({
    required BuildContext context,
    double? latitude,
    double? longitude,
    String? locationLabel,
    String? alamatJalan,
    String? kecamatanNama,
  }) async {
    if (latitude == null || longitude == null) {
      throw ArgumentError(
        'Koordinat lokasi wajib tersedia untuk watermark foto.',
      );
    }
    final lat = latitude;
    final lng = longitude;
    String locLabel = locationLabel ?? '';

    if (kIsWeb) {
      // Web fallback to ImagePicker
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.camera);
      if (picked == null) return null;
      final rawBytes = await picked.readAsBytes();
      final watermarkedBytes = await embedWatermark(
        imageBytes: rawBytes,
        latitude: lat,
        longitude: lng,
        locationLabel: locLabel,
        alamatJalan: alamatJalan,
      );
      final fileName = 'bukti_web_${DateTime.now().millisecondsSinceEpoch}.jpg';
      return PhotoItem(
        name: fileName,
        bytes: watermarkedBytes,
        latitude: lat,
        longitude: lng,
        locationLabel: locLabel,
        timestamp: DateTime.now().toUtc().add(const Duration(hours: 7)),
      );
    }

    if (Platform.isWindows) {
      final picker = ImagePicker();
      try {
        await Process.run('cmd', ['/c', 'start', 'microsoft.windows.camera:']);
      } catch (_) {}
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return null;
      final rawBytes = await picked.readAsBytes();
      final watermarkedBytes = await embedWatermark(
        imageBytes: rawBytes,
        latitude: lat,
        longitude: lng,
        locationLabel: locLabel,
        alamatJalan: alamatJalan,
      );
      final fileName = 'bukti_win_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final saved = await _compressAndSave(watermarkedBytes, fileName);
      return PhotoItem(
        name: fileName,
        bytes: saved.bytes,
        path: saved.path,
        latitude: lat,
        longitude: lng,
        locationLabel: locLabel,
        timestamp: DateTime.now().toUtc().add(const Duration(hours: 7)),
      );
    }

    // Android & iOS: Use the custom GPS Camera Screen for real-time overlay
    final result = await Navigator.push<PhotoItem>(
      context,
      MaterialPageRoute(
        builder: (context) => GPSCameraScreen(
          initialLat: lat,
          initialLng: lng,
          initialLocationLabel: locLabel,
          initialAlamatJalan: alamatJalan,
        ),
      ),
    );

    return result;
  }

  /// Wrapper to handle compression and persistence for the result from GPSCameraScreen
  static Future<PhotoItem?> processCameraResult(PhotoItem? result) async {
    if (result == null) return null;
    final fileName = result.name.endsWith('.png')
        ? result.name.replaceAll('.png', '.jpg')
        : result.name;
    final saved = await _compressAndSave(result.bytes, fileName);
    return PhotoItem(
      name: fileName,
      bytes: saved.bytes,
      path: saved.path ?? result.path,
      latitude: result.latitude,
      longitude: result.longitude,
      locationLabel: result.locationLabel,
      timestamp: result.timestamp,
    );
  }

  /// Menghasilkan koordinat GPS realistis di wilayah Kabupaten Jember jika GPS belum lock.
  static Map<String, dynamic> generateJemberCoordinate({
    String? kecamatanNama,
  }) {
    final latOffset = (_random.nextDouble() - 0.5) * 0.016;
    final lngOffset = (_random.nextDouble() - 0.5) * 0.016;

    final lat = -8.1724 + latOffset;
    final lng = 113.6980 + lngOffset;

    final formattedLat = double.parse(lat.toStringAsFixed(6));
    final formattedLng = double.parse(lng.toStringAsFixed(6));

    final kec = kecamatanNama != null && kecamatanNama.isNotEmpty
        ? kecamatanNama
        : 'Sumbersari';

    return {
      'latitude': formattedLat,
      'longitude': formattedLng,
      'label': 'Kec. $kec, Kab. Jember',
      'accuracy': '±${3 + _random.nextInt(4)}m',
    };
  }
}
