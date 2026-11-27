import 'package:flutter/material.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/features/masyarakat/presentation/widgets/info_highlight_card.dart';

/// Halaman panduan langkah demi langkah untuk membuat laporan kerusakan
/// infrastruktur melalui aplikasi JEKI.
///
/// Tampilan bersih, konsisten, dan rapi mengikuti standar Pengaturan Notifikasi.
class PanduanMelaporPage extends StatelessWidget {
  const PanduanMelaporPage({super.key});

  static const List<_PanduanStep> _steps = [
    _PanduanStep(
      icon: Icons.person_outline,
      title: 'Lengkapi Informasi Pribadi di Edit Profil',
      description:
          'Sebelum membuat laporan pertama, pastikan informasi pribadi Anda di menu '
          'Edit Profil (nama lengkap, nomor HP, alamat, jenis kelamin, dan tanggal lahir) sudah terisi lengkap.',
    ),
    _PanduanStep(
      icon: Icons.category_outlined,
      title: 'Pilih Kategori Kerusakan',
      description:
          'Buka menu Buat Laporan lalu pilih kategori kerusakan yang sesuai: '
          'Jalan Berlubang atau Rusak, atau Jembatan Rusak atau Retak.',
    ),
    _PanduanStep(
      icon: Icons.map_outlined,
      title: 'Tentukan Lokasi Kerusakan',
      description:
          'Pilih Kecamatan di Kabupaten Jember, tentukan titik lokasi melalui GPS '
          'atau peta, lalu isi alamat jalan serta patokan sekitar.',
    ),
    _PanduanStep(
      icon: Icons.photo_camera_outlined,
      title: 'Ambil Foto Bukti & Tulis Deskripsi',
      description:
          'Ambil minimal 3 foto (maksimal 5 foto) langsung menggunakan kamera aplikasi '
          '(tanpa galeri) — sistem otomatis membubuhkan watermark GPS dan waktu WIB. '
          'Lalu tulis deskripsi tingkat kerusakan secara jelas.',
    ),
    _PanduanStep(
      icon: Icons.fact_check_outlined,
      title: 'Periksa Kembali & Kirim Laporan',
      description:
          'Tinjau ringkasan kategori, lokasi, foto bukti, dan deskripsi pada tahap '
          'konfirmasi. Centang persetujuan lalu kirim laporan Anda.',
    ),
    _PanduanStep(
      icon: Icons.notifications_active_outlined,
      title: 'Pantau Status di Laporan Saya',
      description:
          'Setelah terkirim, pantau perkembangan penanganan laporan di menu '
          'Laporan Saya. Anda juga akan menerima notifikasi saat status diperbarui.',
    ),
  ];

  static const List<String> _tips = [
    'Pastikan lokasi kerusakan berada di wilayah Kabupaten Jember.',
    'Foto wajib diambil langsung dari kamera (minimal 3 foto, maksimal 5 foto) dengan pencahayaan yang jelas.',
    'Buat satu laporan untuk satu titik kerusakan agar tim pelaksana lebih mudah menindaklanjuti.',
    'Jika koneksi internet terputus saat mengirim, laporan tetap dapat disimpan sebagai antrean sinkronisasi.',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Panduan Melapor',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeaderCard(),
            const SizedBox(height: 24),
            _sectionTitle('Langkah-Langkah Melapor'),
            const SizedBox(height: 12),
            ..._steps.asMap().entries.map(
                  (entry) => _buildStepItem(entry.key + 1, entry.value),
                ),
            const SizedBox(height: 16),
            _sectionTitle('Tips & Catatan Penting'),
            const SizedBox(height: 12),
            _buildTipsCard(),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.menu_book_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Alur Pengaduan JEKI',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ikuti panduan berikut agar laporan kerusakan jalan atau jembatan Anda valid dan cepat diproses.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildStepItem(int number, _PanduanStep step) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.accentPink,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  number.toString(),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(step.icon, size: 16, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          step.title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    step.description,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTipsCard() {
    return const InfoHighlightCard(
      icon: Icons.lightbulb_outline,
      title: 'Tips Agar Laporan Cepat Ditindaklanjuti',
      lines: _tips,
    );
  }
}

class _PanduanStep {
  final IconData icon;
  final String title;
  final String description;

  const _PanduanStep({
    required this.icon,
    required this.title,
    required this.description,
  });
}
