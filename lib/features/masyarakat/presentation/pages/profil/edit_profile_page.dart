import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:infrast/core/constants/api_constants.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/core/services/storage_service.dart';
import 'package:infrast/features/auth/data/auth_service.dart';
import 'package:infrast/features/masyarakat/data/laporan_service.dart';

/// Halaman edit profil masyarakat.
///
/// Menampilkan foto profil (dapat diubah lewat galeri/kamera),
/// data yang dapat diubah (nama, nomor HP, alamat, jenis kelamin, tanggal lahir),
/// serta data yang tidak dapat diubah (email).
///
/// Mengembalikan `true` lewat [Navigator.pop] bila profil berhasil diperbarui,
/// sehingga halaman pemanggil dapat memuat ulang datanya.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _picker = ImagePicker();

  String _email = '';
  String _gender = 'Laki-laki';
  DateTime? _birthDate;

  // Data wilayah (Kecamatan -> Kode Pos -> Kelurahan/Desa)
  List<Map<String, dynamic>> _kecamatanList = [];
  bool _loadingWilayah = true;
  int? _selectedKecamatanId;
  String? _selectedKodePos;
  String? _selectedKelurahanNama;
  String _rawAddressFromServer = '';

  /// URL foto profil aktif. `null` → tampilkan avatar inisial.
  String? _photoUrl;

  /// Foto baru yang dipilih tapi belum diunggah (preview lokal sebelum simpan).
  Uint8List? _pendingPhotoBytes;
  String? _pendingPhotoName;

  bool _photoBusy = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final user = await StorageService.getUser();
    if (!mounted) return;
    setState(() {
      _applyUser(user);
      _loading = false;
    });

    // Muat data wilayah (kecamatan, kode pos, kelurahan) & sinkronkan profil paralel.
    final results = await Future.wait([
      LaporanService.fetchKecamatan().catchError((_) => <String, dynamic>{}),
      AuthService.syncUser().catchError((_) => null),
    ]);

    if (!mounted) return;
    final kecRes = results[0];
    final synced = results[1];

    setState(() {
      if (kecRes != null && kecRes['success'] == true) {
        final rawList = kecRes['data']?['data'] ?? kecRes['data'];
        if (rawList is List) {
          _kecamatanList = rawList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
      _loadingWilayah = false;
      if (synced != null) {
        _applyUser(synced);
      }
      _hydrateAddressFromMaster();
    });
  }

  void _applyUser(Map<String, dynamic>? user) {
    if (user == null) return;
    final roleData = user['role_data'] is Map
        ? Map<String, dynamic>.from(user['role_data'] as Map)
        : null;

    _nameController.text = user['name']?.toString() ?? '';
    _phoneController.text =
        (user['no_hp'] ?? roleData?['no_hp'])?.toString() ?? '';
    _rawAddressFromServer =
        (user['address'] ?? user['alamat'] ?? roleData?['alamat'])
            ?.toString() ??
        '';
    if (_kecamatanList.isEmpty) {
      _addressController.text = _rawAddressFromServer;
    }
    _email = user['email']?.toString() ?? '';
    final gender = (user['gender'] ?? roleData?['gender'])?.toString() ?? '';
    _gender = gender == 'Perempuan' ? 'Perempuan' : 'Laki-laki';
    final birth =
        (user['birth_date'] ?? roleData?['birth_date'])?.toString() ?? '';
    final parsed = birth.isNotEmpty ? DateTime.tryParse(birth) : null;
    // Tolak tanggal yang mustahil (sebelum 1900 atau di masa depan) agar
    // showDatePicker tidak menerima initialDate di luar range.
    if (parsed == null) {
      _birthDate = null;
    } else {
      final now = DateTime.now();
      final last = DateTime(now.year, now.month, now.day);
      _birthDate = parsed.isBefore(DateTime(1900)) || parsed.isAfter(last)
          ? null
          : parsed;
    }
    // Foto profil: normalisasi URL/path agar selalu mengarah ke host aktif.
    final photo = user['foto_profil_url']?.toString();
    final path = user['foto_profil']?.toString();
    _photoUrl = ApiConstants.resolveMediaUrl(
      (photo != null && photo.isNotEmpty) ? photo : path,
    );
  }

  // ─── Foto profil ───────────────────────────────────────────────────────────

  /// Dialog pilihan sumber foto: galeri atau kamera.
  Future<void> _showPhotoSourceSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Ubah Foto Profil',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Pilih dari Galeri'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Ambil dari Kamera'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            if (_photoUrl != null || _pendingPhotoBytes != null)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.error,
                ),
                title: const Text(
                  'Hapus Foto',
                  style: TextStyle(color: AppColors.error),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _deletePhoto();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (source != null) await _pickPhoto(source);
  }

  /// Ambil gambar dari galeri/kamera lalu jadikan preview (belum diunggah).
  Future<void> _pickPhoto(ImageSource source) async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pendingPhotoBytes = bytes;
        _pendingPhotoName = file.name;
      });
    } catch (e) {
      if (!mounted) return;
      final message = e.toString().contains('camera_access_denied')
          ? 'Izin kamera ditolak. Aktifkan izin kamera di pengaturan aplikasi.'
          : e.toString().contains('photo_access_denied')
          ? 'Izin galeri ditolak. Aktifkan izin penyimpanan di pengaturan aplikasi.'
          : 'Gagal mengambil foto. Silakan coba lagi.';
      _showSnack(message, isError: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  /// Unggah foto yang dipilih ke server. Tidak menutup halaman.
  Future<bool> _uploadPendingPhoto() async {
    final bytes = _pendingPhotoBytes;
    if (bytes == null) return true;

    final res = await AuthService.uploadProfilePhoto(
      bytes: bytes,
      fileName: _pendingPhotoName ?? 'foto_profil.jpg',
    );
    if (!mounted) return false;

    if (res['success'] == true) {
      // Hanya perbarui URL foto dari server — jangan memanggil _applyUser()
      // di sini karena akan menimpa input nama/HP/alamat/gender yang baru
      // diisi pengguna sebelum updateProfile() dipanggil.
      final synced = await AuthService.syncUser();
      if (!mounted) return true;
      setState(() {
        _pendingPhotoBytes = null;
        _pendingPhotoName = null;
        if (synced != null) {
          final photo = synced['foto_profil_url']?.toString();
          final path = synced['foto_profil']?.toString();
          _photoUrl = ApiConstants.resolveMediaUrl(
            (photo != null && photo.isNotEmpty) ? photo : path,
          );
        }
      });
      return true;
    }
    _showSnack(
      res['message']?.toString() ?? 'Gagal mengunggah foto profil',
      isError: true,
    );
    return false;
  }

  /// Hapus foto profil di server.
  Future<void> _deletePhoto() async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    final res = await AuthService.deleteProfilePhoto();
    if (!mounted) return;

    if (res['success'] == true) {
      final synced = await StorageService.getUser();
      if (!mounted) return;
      setState(() {
        _pendingPhotoBytes = null;
        _pendingPhotoName = null;
        _applyUser(synced);
        _photoUrl = null;
      });
      _showSnack('Foto profil berhasil dihapus', isError: false);
    } else {
      _showSnack(
        res['message']?.toString() ?? 'Gagal menghapus foto profil',
        isError: true,
      );
    }
    if (mounted) setState(() => _photoBusy = false);
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    // Jaga agar initialDate selalu di dalam rentang [firstDate, lastDate].
    // Tanpa clamp, tanggal lahir dari server yang kosong/rusak/masa depan
    // memicu assertion showDatePicker dan aplikasi crash.
    final first = DateTime(1900);
    final last = DateTime(now.year, now.month, now.day);
    var initial = _birthDate ?? DateTime(2000);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Pilih Tanggal Lahir',
    );
    if (picked != null && mounted) setState(() => _birthDate = picked);
  }

  /// Format tanggal lahir dengan nama bulan Indonesia.
  ///
  /// Locale `id_ID` diinisialisasi di `main()` lewat `initializeDateFormatting`.
  /// Bila karena satu dan lain hal data locale belum siap, jatuh ke format
  /// numerik agar halaman tidak melempar `LocaleDataException`.
  String _formatBirthDate(DateTime date) {
    try {
      return DateFormat('dd MMMM yyyy', 'id_ID').format(date);
    } catch (_) {
      return DateFormat('dd/MM/yyyy').format(date);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() => _saving = true);

    // Foto diunggah lebih dulu supaya bila gagal, data teks tidak setengah tersimpan.
    final photoOk = await _uploadPendingPhoto();
    if (!mounted) return;
    if (!photoOk) {
      setState(() => _saving = false);
      return;
    }

    final res = await AuthService.updateProfile(
      name: _nameController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _composeFullAddress(),
      gender: _gender,
      birthDate: _birthDate != null
          ? DateFormat('yyyy-MM-dd').format(_birthDate!)
          : null,
    );
    if (!mounted) return;

    setState(() => _saving = false);
    if (res['success'] == true) {
      _showSnack(
        res['message']?.toString() ?? 'Profil berhasil diperbarui',
        isError: false,
      );
      Navigator.pop(context, true);
    } else {
      _showSnack(
        res['message']?.toString() ?? 'Gagal memperbarui profil',
        isError: true,
      );
    }
  }

  void _showSnack(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Edit Profil',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildAvatarSection(),
                    const SizedBox(height: 28),
                    _sectionTitle('Informasi Pribadi'),
                    const SizedBox(height: 12),
                    _buildField(
                      label: 'Nama Lengkap',
                      controller: _nameController,
                      hint: 'Masukkan nama lengkap Anda',
                      icon: Icons.person_outline,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Nama tidak boleh kosong';
                        }
                        if (value.trim().length < 3) {
                          return 'Nama minimal 3 karakter';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    _buildField(
                      label: 'Nomor HP',
                      controller: _phoneController,
                      hint: 'Contoh: 081234567890',
                      icon: Icons.phone_android,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(13),
                      ],
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        if (!RegExp(r'^08[1-9][0-9]{7,10}$').hasMatch(text)) {
                          return 'Nomor HP harus diawali 08 dan 10–13 digit';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    _buildAddressSection(),
                    const SizedBox(height: 16),
                    _buildGenderField(),
                    const SizedBox(height: 16),
                    _buildBirthDateField(),
                    const SizedBox(height: 28),
                    _sectionTitle('Informasi Akun'),
                    const SizedBox(height: 12),
                    _buildReadOnlyField(
                      label: 'Email',
                      value: _email.isEmpty ? 'Belum tersedia' : _email,
                      icon: Icons.mail_outline,
                      note: 'Email tidak dapat diubah. Hubungi kami jika perlu mengganti email.',
                    ),
                    const SizedBox(height: 32),
                    _buildSaveButton(),
                  ],
                ),
              ),
            ),
    );
  }

  /// Avatar besar (responsif) dengan tombol kamera untuk memilih foto.
  Widget _buildAvatarSection() {
    final name = _nameController.text.trim();
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final screenWidth = MediaQuery.sizeOf(context).width;
    // Skala avatar mengikuti lebar layar: HP kecil tidak ketarik, tablet tidak kekecilan.
    final radius = (screenWidth * 0.125).clamp(38.0, 60.0).toDouble();
    final badgeSize = (radius * 0.62).clamp(26.0, 34.0).toDouble();
    final pending = _pendingPhotoBytes;

    Widget inner;
    if (pending != null) {
      inner = Image.memory(
        pending,
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
      );
    } else if (_photoUrl != null) {
      inner = Image.network(
        _photoUrl!,
        key: ValueKey(_photoUrl),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _initialAvatar(radius, initial),
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : _initialAvatar(radius, initial),
      );
    } else {
      inner = _initialAvatar(radius, initial);
    }

    return Center(
      child: Column(
        children: [
          SizedBox(
            width: radius * 2 + 8,
            height: radius * 2 + 8,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: _photoBusy ? null : _showPhotoSourceSheet,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        color: AppColors.accentPink,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.2),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipOval(child: SizedBox.expand(child: inner)),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    onTap: _photoBusy ? null : _showPhotoSourceSheet,
                    child: Container(
                      width: badgeSize,
                      height: badgeSize,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                      child: _photoBusy
                          ? const Padding(
                              padding: EdgeInsets.all(6),
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              Icons.camera_alt_rounded,
                              size: badgeSize * 0.5,
                              color: Colors.white,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              name.isEmpty ? 'Pengguna' : name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _photoBusy ? null : _showPhotoSourceSheet,
            icon: const Icon(Icons.photo_camera_outlined, size: 16),
            label: Text(
              pending != null
                  ? 'Foto dipilih — tekan Simpan'
                  : 'Ubah foto profil',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }

  Widget _initialAvatar(double radius, String initial) {
    return Container(
      color: AppColors.accentPink,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.72,
          fontWeight: FontWeight.bold,
          color: AppColors.primary,
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.bold,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    int maxLines = 1,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel(label),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          textCapitalization: textCapitalization,
          inputFormatters: inputFormatters,
          validator: validator,
          onChanged: label == 'Nama Lengkap' ? (_) => setState(() {}) : null,
          decoration: _inputDecoration(hint: hint, icon: icon),
        ),
      ],
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.textMuted),
      prefixIcon: Icon(icon, size: 20, color: AppColors.textSecondary),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.error),
      ),
    );
  }

  Map<String, dynamic>? get _selectedKecamatan {
    if (_selectedKecamatanId == null) return null;
    for (final k in _kecamatanList) {
      if (k['id'] == _selectedKecamatanId) return k;
    }
    return null;
  }

  List<Map<String, dynamic>> get _kelurahanOfSelectedKecamatan {
    final kec = _selectedKecamatan;
    if (kec == null) return const [];
    final raw = kec['kelurahan'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<String> get _kodePosOptions {
    final set = <String>{};
    for (final kel in _kelurahanOfSelectedKecamatan) {
      final kp = kel['kode_pos']?.toString().trim() ?? '';
      if (kp.isNotEmpty) set.add(kp);
    }
    final kecKp = _selectedKecamatan?['kode_pos']?.toString().trim() ?? '';
    if (set.isEmpty && kecKp.isNotEmpty) set.add(kecKp);
    final list = set.toList()..sort();
    return list;
  }

  List<Map<String, dynamic>> get _kelurahanOptionsForKodePos {
    final all = _kelurahanOfSelectedKecamatan;
    if (_selectedKodePos == null || _selectedKodePos!.isEmpty) return all;
    final filtered = all
        .where((k) => k['kode_pos']?.toString().trim() == _selectedKodePos)
        .toList();
    return filtered.isNotEmpty ? filtered : all;
  }

  void _onKecamatanChanged(int? kecId) {
    setState(() {
      _selectedKecamatanId = kecId;
      final codes = _kodePosOptions;
      final defaultKp = _selectedKecamatan?['kode_pos']?.toString().trim();
      _selectedKodePos = (defaultKp != null && codes.contains(defaultKp))
          ? defaultKp
          : (codes.isNotEmpty ? codes.first : null);
      final kels = _kelurahanOptionsForKodePos;
      _selectedKelurahanNama =
          kels.isNotEmpty ? kels.first['nama']?.toString() : null;
    });
  }

  void _onKodePosChanged(String? kodePos) {
    setState(() {
      _selectedKodePos = kodePos;
      final kels = _kelurahanOptionsForKodePos;
      _selectedKelurahanNama =
          kels.isNotEmpty ? kels.first['nama']?.toString() : null;
    });
  }

  void _hydrateAddressFromMaster() {
    if (_kecamatanList.isEmpty || _rawAddressFromServer.isEmpty) {
      _addressController.text = _rawAddressFromServer;
      return;
    }

    final raw = _rawAddressFromServer.trim();
    // Pola tersimpan: "<detail>, Kel./Desa <kel>, Kec. <kec>, <kode_pos>"
    final kecMatch = RegExp(r'Kec\.\s*([^,]+)', caseSensitive: false).firstMatch(raw);
    if (kecMatch == null) {
      _addressController.text = raw;
      return;
    }

    final kecName = kecMatch.group(1)!.trim().toLowerCase();
    Map<String, dynamic>? matchedKec;
    for (final k in _kecamatanList) {
      if ((k['nama']?.toString().trim().toLowerCase() ?? '') == kecName) {
        matchedKec = k;
        break;
      }
    }

    if (matchedKec == null) {
      _addressController.text = raw;
      return;
    }

    _selectedKecamatanId = matchedKec['id'] as int?;

    final kpMatch = RegExp(r'\b(68\d{3})\b').firstMatch(raw);
    final codes = _kodePosOptions;
    if (kpMatch != null && codes.contains(kpMatch.group(1))) {
      _selectedKodePos = kpMatch.group(1);
    } else if (codes.isNotEmpty) {
      _selectedKodePos = codes.first;
    }

    final kelMatch = RegExp(r'(?:Kel\.|Desa)\s+([^,]+)', caseSensitive: false)
        .firstMatch(raw);
    final kelOpts = _kelurahanOptionsForKodePos;
    if (kelMatch != null) {
      final targetKel = kelMatch.group(1)!.trim().toLowerCase();
      for (final item in kelOpts) {
        if ((item['nama']?.toString().trim().toLowerCase() ?? '') == targetKel) {
          _selectedKelurahanNama = item['nama']?.toString();
          break;
        }
      }
    }
    _selectedKelurahanNama ??=
        kelOpts.isNotEmpty ? kelOpts.first['nama']?.toString() : null;

    // Ekstrak detail jalan (bagian sebelum Kel./Desa atau Kec.)
    var detail = raw;
    detail = detail.replaceAll(RegExp(r',?\s*(?:Kel\.|Desa)\s+[^,]+', caseSensitive: false), '');
    detail = detail.replaceAll(RegExp(r',?\s*Kec\.\s*[^,]+', caseSensitive: false), '');
    detail = detail.replaceAll(RegExp(r',?\s*\b68\d{3}\b'), '');
    _addressController.text = detail.replaceAll(RegExp(r'^[,\s]+|[,\s]+$'), '');
  }

  String _composeFullAddress() {
    final detail = _addressController.text.trim();
    final kec = _selectedKecamatan;
    if (kec == null) return detail;

    final parts = <String>[
      if (detail.isNotEmpty) detail,
    ];

    if (_selectedKelurahanNama != null && _selectedKelurahanNama!.isNotEmpty) {
      String tipe = 'Desa';
      for (final item in _kelurahanOfSelectedKecamatan) {
        if (item['nama']?.toString() == _selectedKelurahanNama) {
          tipe = (item['tipe']?.toString() == 'kelurahan') ? 'Kel.' : 'Desa';
          break;
        }
      }
      parts.add('$tipe $_selectedKelurahanNama');
    }

    parts.add('Kec. ${kec['nama']}');
    if (_selectedKodePos != null && _selectedKodePos!.isNotEmpty) {
      parts.add(_selectedKodePos!);
    }

    return parts.join(', ');
  }

  Widget _buildAddressSection() {
    final kodePosList = _kodePosOptions;
    final kelList = _kelurahanOptionsForKodePos;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Kecamatan'),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: ValueKey('kec_${_selectedKecamatanId}_${_kecamatanList.length}'),
          initialValue: _kecamatanList.any((k) => k['id'] == _selectedKecamatanId)
              ? _selectedKecamatanId
              : null,
          isExpanded: true,
          decoration: _inputDecoration(
            hint: _loadingWilayah ? 'Memuat kecamatan...' : 'Pilih kecamatan',
            icon: Icons.location_city_outlined,
          ),
          borderRadius: BorderRadius.circular(14),
          items: _kecamatanList
              .map(
                (k) => DropdownMenuItem<int>(
                  value: k['id'] as int,
                  child: Text(k['nama']?.toString() ?? '-'),
                ),
              )
              .toList(),
          onChanged: _loadingWilayah ? null : _onKecamatanChanged,
        ),
        if (!_loadingWilayah && _kecamatanList.isEmpty) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                setState(() => _loadingWilayah = true);
                final res = await LaporanService.fetchKecamatan(forceRefresh: true)
                    .catchError((_) => <String, dynamic>{});
                if (!mounted) return;
                setState(() {
                  if (res['success'] == true) {
                    final rawList = res['data']?['data'] ?? res['data'];
                    if (rawList is List) {
                      _kecamatanList = rawList
                          .whereType<Map>()
                          .map((e) => Map<String, dynamic>.from(e))
                          .toList();
                    }
                  }
                  _loadingWilayah = false;
                  _hydrateAddressFromMaster();
                });
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text(
                'Data kecamatan gagal dimuat. Ketuk untuk muat ulang',
                style: TextStyle(fontSize: 12),
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _buildLabel('Kode Pos'),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('kp_${_selectedKecamatanId}_$_selectedKodePos'),
          initialValue: kodePosList.contains(_selectedKodePos)
              ? _selectedKodePos
              : null,
          isExpanded: true,
          decoration: _inputDecoration(
            hint: _selectedKecamatanId == null
                ? 'Pilih kecamatan terlebih dahulu'
                : 'Pilih kode pos',
            icon: Icons.markunread_mailbox_outlined,
          ),
          borderRadius: BorderRadius.circular(14),
          items: kodePosList
              .map(
                (kp) => DropdownMenuItem<String>(
                  value: kp,
                  child: Text(kp),
                ),
              )
              .toList(),
          onChanged: _selectedKecamatanId == null ? null : _onKodePosChanged,
        ),
        if (kelList.isNotEmpty) ...[
          const SizedBox(height: 16),
          _buildLabel('Kelurahan / Desa (Otomatis dari Kode Pos)'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('kel_${_selectedKodePos}_$_selectedKelurahanNama'),
            initialValue: kelList.any(
                    (k) => k['nama']?.toString() == _selectedKelurahanNama)
                ? _selectedKelurahanNama
                : null,
            isExpanded: true,
            decoration: _inputDecoration(
              hint: 'Otomatis terpilih berdasarkan kode pos',
              icon: Icons.home_work_outlined,
            ),
            borderRadius: BorderRadius.circular(14),
            items: kelList
                .map(
                  (k) => DropdownMenuItem<String>(
                    value: k['nama']?.toString(),
                    child: Text(
                      '${k['tipe'] == 'kelurahan' ? 'Kel.' : 'Desa'} ${k['nama']}',
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() => _selectedKelurahanNama = value);
              }
            },
          ),
        ],
        const SizedBox(height: 16),
        _buildField(
          label: 'Detail Alamat (Jalan / Blok / RT-RW)',
          controller: _addressController,
          hint: 'Contoh: Jl. Kalimantan No. 12, Blok A, RT 02/RW 01',
          icon: Icons.location_on_outlined,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    );
  }

  Widget _buildGenderField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Jenis Kelamin'),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('gender_$_gender'),
          initialValue: _gender,
          decoration: _inputDecoration(
            hint: 'Pilih jenis kelamin',
            icon: Icons.wc_outlined,
          ),
          borderRadius: BorderRadius.circular(14),
          items: const [
            DropdownMenuItem(value: 'Laki-laki', child: Text('Laki-laki')),
            DropdownMenuItem(value: 'Perempuan', child: Text('Perempuan')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _gender = value);
          },
        ),
      ],
    );
  }

  Widget _buildBirthDateField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Tanggal Lahir'),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _pickBirthDate,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  _birthDate == null
                      ? 'Pilih tanggal lahir'
                      : _formatBirthDate(_birthDate!),
                  style: TextStyle(
                    fontSize: 13.5,
                    color: _birthDate == null
                        ? AppColors.textMuted
                        : AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                const Icon(Icons.expand_more, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReadOnlyField({
    required String label,
    required String value,
    required IconData icon,
    required String note,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel(label),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const Icon(
                Icons.lock_outline,
                size: 16,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          note,
          style: const TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _saving ? null : _save,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: _saving
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Text(
                'Simpan Perubahan',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
    );
  }
}
