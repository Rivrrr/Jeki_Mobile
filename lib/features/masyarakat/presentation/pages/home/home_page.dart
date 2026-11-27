import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/core/services/storage_service.dart';
import 'package:infrast/core/services/laporan_service.dart';
import 'package:infrast/features/masyarakat/data/notifikasi_service.dart';
import 'package:infrast/features/auth/data/auth_service.dart';
import 'package:infrast/features/masyarakat/presentation/widgets/home_widgets.dart';
import 'package:infrast/features/masyarakat/presentation/pages/laporan/create/create_laporan_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/laporan/detail/laporan_detail_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/laporan/list/my_laporan_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/notifikasi/notifikasi_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/peta/peta_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/profil/profil_page.dart';

class HomeScreen extends StatefulWidget {
  final void Function(int tabIndex)? onSwitchTab;

  const HomeScreen({super.key, this.onSwitchTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _myReports = [];
  List<Map<String, dynamic>> _nearbyReports = [];
  bool _loadingReports = true;
  int _notifCount = 0;
  String? _userName;

  // Lokasi pengguna untuk filter laporan terdekat
  double? _userLat;
  double? _userLng;

  @override
  void initState() {
    super.initState();
    LaporanService.syncPendingReports().then((_) {
      if (mounted) _loadReports();
    });
    _loadUser();
    _loadUserLocation();
    _loadReports();
  }

  Future<void> _loadUser() async {
    final local = await StorageService.getUser();
    if (mounted && local != null) {
      setState(() {
        _userName =
            local['name'] as String? ??
            (local['email'] as String?)?.split('@')[0];
      });
    }
    try {
      final synced = await AuthService.syncUser();
      if (mounted && synced != null) {
        setState(() {
          _userName =
              synced['name'] as String? ??
              (synced['email'] as String?)?.split('@')[0];
        });
      }
    } catch (_) {}
  }

  Future<void> _loadUserLocation() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
        ),
      );
      if (mounted) {
        setState(() {
          _userLat = pos.latitude;
          _userLng = pos.longitude;
        });
        _filterNearby();
      }
    } catch (_) {}
  }

  Future<void> _loadReports() async {
    setState(() => _loadingReports = true);
    // Refresh user profile asynchronously
    _loadUser();
    // Load laporan saya + semua laporan untuk peta/sekitar secara paralel,
    // plus inbox notifikasi untuk badge jumlah belum dibaca.
    final results = await Future.wait([
      LaporanService.fetchMyLaporan(),
      LaporanService.fetchAllLaporan(),
      NotifikasiService.fetchAll(),
    ]);

    if (!mounted) return;

    // Laporan milik saya
    if (results[0]['success'] == true) {
      final rawMy =
          results[0]['data'] is Map &&
              (results[0]['data'] as Map).containsKey('data')
          ? results[0]['data']['data']
          : results[0]['data'];
      final list = (rawMy is List)
          ? List<Map<String, dynamic>>.from(rawMy)
          : <Map<String, dynamic>>[];

      // Badge notif: jumlah notifikasi belum dibaca dari tabel notifikasi
      // (bukan ditebak dari riwayat laporan) supaya konsisten dengan inbox.
      final notifRes = results[2];
      setState(() {
        _myReports = list;
        if (notifRes['success'] == true && notifRes['data'] is Map) {
          final count = (notifRes['data'] as Map)['unread_count'];
          if (count is int) {
            _notifCount = count;
          } else if (count is num) {
            _notifCount = count.toInt();
          } else {
            // Tidak ada info unread -> jangan biarkan badge angka lama nempel.
            _notifCount = 0;
          }
        } else {
          _notifCount = 0;
        }
        _loadingReports = false;
      });
    } else {
      setState(() => _loadingReports = false);
    }

    // Laporan di sekitar (semua laporan berkoordinat)
    if (results[1]['success'] == true) {
      final rawAll =
          results[1]['data'] is Map &&
              (results[1]['data'] as Map).containsKey('data')
          ? results[1]['data']['data']
          : results[1]['data'];
      final allLaporan = (rawAll is List)
          ? List<Map<String, dynamic>>.from(rawAll)
          : <Map<String, dynamic>>[];
      setState(() {
        // Simpan semua dahulu, filter akan dilakukan setelah lokasi tersedia
        _nearbyReports = allLaporan;
      });
      _filterNearby();
    }
  }

  /// Filter laporan terdekat dari posisi user (radius 5 km, max 5 laporan)
  void _filterNearby() {
    if (_userLat == null || _userLng == null || _nearbyReports.isEmpty) return;

    final withDist =
        _nearbyReports
            .where((l) => l['latitude'] != null && l['longitude'] != null)
            .map((l) {
              final lat = _parseDouble(l['latitude']) ?? 0.0;
              final lng = _parseDouble(l['longitude']) ?? 0.0;
              final dist = _haversineKm(_userLat!, _userLng!, lat, lng);
              return {...l, '_distance_km': dist};
            })
            .where((l) => (l['_distance_km'] as double) <= 5.0)
            .toList()
          ..sort(
            (a, b) => (a['_distance_km'] as double).compareTo(
              b['_distance_km'] as double,
            ),
          );

    if (mounted) {
      setState(() {
        _nearbyReports = withDist.take(5).toList();
      });
    }
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLng = _deg2rad(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  double _deg2rad(double deg) => deg * math.pi / 180;

  double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    return double.tryParse(v.toString());
  }

  String _formatDistance(double km) {
    if (km < 1) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  void _openCreateLaporan() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CreateLaporanScreen()))
        .then((_) => _loadReports());
  }

  void _openMyLaporan(String status) {
    if (widget.onSwitchTab != null) {
      widget.onSwitchTab!(3);
    } else {
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => MyLaporanPage(initialStatus: status),
            ),
          )
          .then((_) => _loadReports());
    }
  }

  void _openPeta() {
    if (widget.onSwitchTab != null) {
      widget.onSwitchTab!(1);
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const PetaPage()));
    }
  }

  void _openNotifikasi() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NotifikasiPage()))
        .then((_) => _loadReports());
  }

  void _openProfil() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProfilPage()));
  }

  void _openDetail(int id) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(builder: (_) => LaporanDetailPage(laporanId: id)),
        )
        .then((_) => _loadReports());
  }

  String? _extractPhotoUrl(dynamic fotoData) {
    if (fotoData == null) return null;
    if (fotoData is List && fotoData.isNotEmpty) {
      final first = fotoData.first;
      if (first is Map && first['url'] != null) {
        final u = first['url'].toString().trim();
        return u.isNotEmpty ? u : null;
      }
      if (first is String && first.trim().isNotEmpty) {
        return first.trim();
      }
    } else if (fotoData is String && fotoData.trim().isNotEmpty) {
      return fotoData.trim();
    }
    return null;
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    try {
      final dt = DateTime.parse(iso).toLocal();
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'Mei',
        'Jun',
        'Jul',
        'Agu',
        'Sep',
        'Okt',
        'Nov',
        'Des',
      ];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso.split('T').first;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadReports,
          color: AppColors.primary,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header + tombol notifikasi fungsional
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    HomeHeader(
                      onNotifTap: _openNotifikasi,
                      onProfilTap: _openProfil,
                      notifCount: _notifCount,
                      userName: _userName,
                    ),
                    const Positioned(
                      bottom: -24,
                      left: 0,
                      right: 0,
                      child: FloatingSearchBar(),
                    ),
                  ],
                ),
                const SizedBox(height: 48),

                // 3. Aksi Cepat
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: QuickActionItem(
                          icon: Icons.camera_alt_rounded,
                          label: 'Lapor\nSekarang',
                          isPrimary: true,
                          onTap: _openCreateLaporan,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: QuickActionItem(
                          icon: Icons.assignment_outlined,
                          label: 'Laporan\nSaya',
                          onTap: () => _openMyLaporan('semua'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: QuickActionItem(
                          icon: Icons.map_outlined,
                          label: 'Peta\nLokasi',
                          onTap: _openPeta,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: QuickActionItem(
                          icon: Icons.notifications_outlined,
                          label: 'Update\nLaporan',
                          onTap: _openNotifikasi,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // 4. Laporan Terbaru Saya â€” data real
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Laporan Terbaru Saya',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Update real-time',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => _openMyLaporan('semua'),
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 0),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Lihat Semua >',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_loadingReports)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      else if (_myReports.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: const BoxDecoration(
                                  color: AppColors.accentPink,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.note_add_outlined,
                                  color: AppColors.primary,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Belum Ada Laporan',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Laporkan fasilitas umum atau jalan rusak di sekitar Anda untuk ditangani segera.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: _openCreateLaporan,
                                icon: const Icon(
                                  Icons.add_a_photo_rounded,
                                  size: 16,
                                ),
                                label: const Text('Buat Laporan Sekarang'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._myReports.take(3).map((r) {
                          final String? imgUrl = _extractPhotoUrl(r['foto']);
                          return RecentReportTile(
                            title: r['judul'] ?? 'Laporan Tanpa Judul',
                            location:
                                r['lokasi'] ??
                                r['kecamatan']?['nama'] ??
                                'Kab. Jember',
                            date: _formatDate(r['created_at'] as String?),
                            status: r['status_label'] ?? r['status'] ?? 'Baru',
                            imageUrl: imgUrl,
                            onTap: () => _openDetail(r['id'] as int),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // 5. Laporan di Sekitar â€” data real dari backend
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Laporan di Sekitar',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _userLat != null
                                        ? 'Radius 5 km dari lokasi Anda'
                                        : 'Aktifkan GPS untuk filter lokasi',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: _openPeta,
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 0),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Lihat Peta >',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 184,
                        child: _nearbyReports.isEmpty
                            ? ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  Container(
                                    width:
                                        MediaQuery.of(context).size.width - 48,
                                    margin: const EdgeInsets.only(right: 16),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Center(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.location_searching_rounded,
                                            color: AppColors.textMuted,
                                            size: 32,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            _userLat == null
                                                ? 'Izinkan akses lokasi untuk\nmelihat laporan di sekitar Anda'
                                                : 'Tidak ada laporan dalam\nradius 5 km dari lokasi Anda',
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _nearbyReports.length,
                                itemBuilder: (_, i) {
                                  final l = _nearbyReports[i];
                                  final imgUrl = _extractPhotoUrl(l['foto']);
                                  final distKm = l['_distance_km'] as double?;
                                  return NearbyReportCard(
                                    title: l['judul'] ?? '-',
                                    distance: distKm != null
                                        ? _formatDistance(distKm)
                                        : '-',
                                    status:
                                        l['status_label'] ??
                                        l['status'] ??
                                        'Baru',
                                    imageUrl: imgUrl,
                                    onTap: () => _openDetail(l['id'] as int),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // 6. Contribution Banner â€” data real
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ContributionBanner(
                    totalSelesai: _myReports.where((r) {
                      final s = (r['status'] as String? ?? '').toLowerCase();
                      return ['selesai', 'dikonfirmasi'].contains(s);
                    }).length,
                  ),
                ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
