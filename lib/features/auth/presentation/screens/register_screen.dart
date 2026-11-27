import 'package:flutter/material.dart';
import 'package:infrast/core/constants/api_constants.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/core/constants/app_sizes.dart';
import 'package:infrast/features/auth/data/auth_service.dart';
import 'package:infrast/features/auth/presentation/widgets/email_verification_sheet.dart';
import 'package:infrast/features/auth/presentation/widgets/google_email_verification_sheet.dart';
import 'package:infrast/features/auth/presentation/widgets/google_sign_in_button.dart';
import 'package:infrast/core/services/storage_service.dart';
import 'package:infrast/features/auth/presentation/screens/login_screen.dart';
import 'package:infrast/features/masyarakat/presentation/pages/main_navigation_page.dart';
import 'package:infrast/presentation/widgets/animated_blob_background.dart';
import 'package:infrast/presentation/widgets/dialogs/user_friendly_dialog.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  // Validasi Email: format email valid
  String? _validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email tidak boleh kosong';
    }
    final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegex.hasMatch(value.trim())) {
      return 'Masukkan alamat email yang valid (contoh: nama@email.com)';
    }
    return null;
  }

  // Validasi Password: minimal 6 karakter
  String? _validatePassword(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Kata sandi tidak boleh kosong';
    }
    if (value.length < 6) {
      return 'Kata sandi minimal 6 karakter';
    }
    return null;
  }

  // Validasi Konfirmasi Password
  String? _validateConfirmPassword(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Konfirmasi kata sandi tidak boleh kosong';
    }
    if (value != _passwordController.text) {
      return 'Kata sandi tidak cocok';
    }
    return null;
  }

  void _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    // 1. Munculkan sheet verifikasi email.
    // Sheet akan secara otomatis meminta kode OTP dikirim ke email pendaftar.
    final verifyResult = await showEmailVerificationSheet(
      context,
      initialEmail: email,
    );

    if (verifyResult == null || verifyResult.verificationToken.isEmpty) {
      // Pengguna menutup sheet verifikasi atau membatalkan proses
      return;
    }

    if (!mounted) return;
    setState(() => _isLoading = true);

    // 2. Selesaikan pendaftaran setelah kode email berhasil diverifikasi.
    // Nama lengkap & No. HP diisi kemudian di halaman Edit Profil.
    final result = await AuthService.register(
      email: email,
      password: password,
      emailVerificationToken: verifyResult.verificationToken,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pendaftaran berhasil! Selamat datang di JEKI.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const MainNavigation()),
        (route) => false,
      );
    } else if (result['isNetworkError'] == true) {
      UserFriendlyDialog.show(
        context: context,
        type: DialogType.error,
        title: ApiConstants.userNetworkTitle,
        message: ApiConstants.userNetworkMessage,
        solutionSteps: ApiConstants.userNetworkSteps,
        primaryButtonText: 'Coba Lagi',
      );
    } else {
      UserFriendlyDialog.show(
        context: context,
        type: DialogType.error,
        title: 'Pendaftaran Belum Berhasil',
        message: result['message'] ?? 'Terjadi kendala saat membuat akun. Silakan coba lagi.',
        solutionSteps: const [
          'Pastikan data yang diisi sudah benar.',
          'Jika email sudah terdaftar, silakan masuk dengan akun tersebut.',
        ],
        primaryButtonText: 'Coba Lagi',
      );
    }
  }

  /// Registrasi menggunakan akun Google (SSO masyarakat).
  void _handleGoogleRegister() async {
    setState(() => _isLoading = true);

    final result = await AuthService.registerWithGoogle();

    if (!mounted) return;
    setState(() => _isLoading = false);

    // 1. Perlu verifikasi email — HARUS dicek sebelum `success`, karena
    //    backend membalas HTTP 200 dengan `needs_email_verification: true`
    //    dan belum menerbitkan sesi apa pun.
    if (result['needs_email_verification'] == true) {
      final verifyResult = await showGoogleEmailVerificationSheet(
        context,
        email: result['email'] as String? ?? '',
        initialMessage: result['message'] as String?,
        resendCooldown: (result['resend_cooldown'] as num?)?.toInt(),
        persistSession: false,
      );

      if (verifyResult != null && verifyResult.success && mounted) {
        // Setelah verifikasi OTP Google berhasil, wajib atur kata sandi dulu
        // sebelum sesi disimpan dan masuk ke aplikasi.
        final passwordSet = await _showSetPasswordDialog(
          pendingToken: verifyResult.accessToken,
          pendingRole: verifyResult.role,
          pendingUser: verifyResult.user,
        );
        if (!mounted) return;

        if (passwordSet) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Pendaftaran berhasil! Kata sandi telah diatur.',
              ),
              backgroundColor: AppColors.success,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const MainNavigation()),
            (route) => false,
          );
        } else {
          // Pastikan sesi sementara benar-benar bersih bila user membatalkan.
          await StorageService.clearAll();
        }
      }
      return;
    }

    // 2. Sukses langsung (akun baru yang emailnya sudah terbukti)
    if (result['success'] == true) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const MainNavigation()),
        (route) => false,
      );
      return;
    }

    // 3. Dibatalkan oleh pengguna
    if (result['cancelled'] == true) return;

    // 4. Akun Google sudah terdaftar -> arahkan ke Login
    if (result['already_registered'] == true) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, color: Colors.blue, size: 28),
              SizedBox(width: 10),
              Text(
                'Akun Sudah Terdaftar',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Text(
            result['message'] ??
                'Akun Google ini sudah terdaftar di JEKI. Silakan langsung masuk melalui halaman login.',
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal', style: TextStyle(color: AppColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Ke Halaman Masuk'),
            ),
          ],
        ),
      );
      return;
    }

    // 4. Role mismatch (bukan akun masyarakat)
    if (result['role_mismatch'] == true) {
      UserFriendlyDialog.show(
        context: context,
        type: DialogType.warning,
        title: 'Khusus Warga Masyarakat',
        message: result['message'] ??
            'Pendaftaran Google hanya diperuntukkan bagi warga masyarakat.',
        primaryButtonText: 'Mengerti',
      );
      return;
    }

    // 6. Network error
    if (result['isNetworkError'] == true) {
      UserFriendlyDialog.show(
        context: context,
        type: DialogType.error,
        title: ApiConstants.userNetworkTitle,
        message: ApiConstants.userNetworkMessage,
        solutionSteps: ApiConstants.userNetworkSteps,
        primaryButtonText: 'Coba Lagi',
      );
      return;
    }

    // 7. Generic error
    UserFriendlyDialog.show(
      context: context,
      type: DialogType.error,
      title: 'Pendaftaran Google Belum Berhasil',
      message: result['message'] ?? 'Silakan coba beberapa saat lagi.',
      primaryButtonText: 'Mengerti',
    );
  }


  Future<bool> _showSetPasswordDialog({
    String? pendingToken,
    String? pendingRole,
    Map<String, dynamic>? pendingUser,
  }) async {
    final formKey = GlobalKey<FormState>();
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    var obscure1 = true;
    var obscure2 = true;
    var submitting = false;
    String? errorText;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header gradasi pink JEKI agar senada dengan tema aplikasi
                      Container(
                        padding: const EdgeInsets.fromLTRB(22, 20, 16, 20),
                        decoration: const BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.lock_reset_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Atur Kata Sandi',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Selesaikan langkah terakhir untuk mengaktifkan akun Anda',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.88),
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: submitting
                                  ? null
                                  : () => Navigator.of(ctx).pop(false),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
                        child: Form(
                          key: formKey,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.accentPink,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.verified_user_outlined,
                                      color: AppColors.primary,
                                      size: 18,
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Email terverifikasi. Buat kata sandi minimal 6 karakter agar akun Anda aman.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                              TextFormField(
                                controller: passCtrl,
                                obscureText: obscure1,
                                validator: _validatePassword,
                                decoration: _inputDecoration(
                                  hintText: 'Kata Sandi Baru (min. 6 karakter)',
                                  prefixIcon: Icons.lock_outline_rounded,
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      obscure1
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: AppColors.textMuted,
                                      size: 20,
                                    ),
                                    onPressed: () => setDialogState(
                                      () => obscure1 = !obscure1,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: confirmCtrl,
                                obscureText: obscure2,
                                validator: (val) {
                                  if (val == null || val.isEmpty) {
                                    return 'Konfirmasi kata sandi tidak boleh kosong';
                                  }
                                  if (val != passCtrl.text) {
                                    return 'Kata sandi tidak cocok';
                                  }
                                  return null;
                                },
                                decoration: _inputDecoration(
                                  hintText: 'Konfirmasi Kata Sandi',
                                  prefixIcon: Icons.lock_outline_rounded,
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      obscure2
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: AppColors.textMuted,
                                      size: 20,
                                    ),
                                    onPressed: () => setDialogState(
                                      () => obscure2 = !obscure2,
                                    ),
                                  ),
                                ),
                              ),
                              if (errorText != null) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.error.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    errorText!,
                                    style: const TextStyle(
                                      color: AppColors.error,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              SizedBox(
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: submitting
                                      ? null
                                      : () async {
                                          if (!formKey.currentState!
                                              .validate()) {
                                            return;
                                          }
                                          setDialogState(() {
                                            submitting = true;
                                            errorText = null;
                                          });
                                          final res =
                                              await AuthService.setInitialPassword(
                                                password: passCtrl.text,
                                                passwordConfirmation:
                                                    confirmCtrl.text,
                                                pendingToken: pendingToken,
                                                pendingRole: pendingRole,
                                                pendingUser: pendingUser,
                                              );
                                          if (!ctx.mounted) return;
                                          if (res['success'] == true) {
                                            Navigator.of(ctx).pop(true);
                                          } else {
                                            setDialogState(() {
                                              submitting = false;
                                              errorText =
                                                  res['message']?.toString() ??
                                                      'Gagal menyimpan kata sandi.';
                                            });
                                          }
                                        },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: submitting
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 2.2,
                                          ),
                                        )
                                      : const Text(
                                          'Simpan & Masuk',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    passCtrl.dispose();
    confirmCtrl.dispose();
    return result == true;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
    String? helperText,
  }) {
    return InputDecoration(
      hintText: hintText,
      helperText: helperText,
      helperMaxLines: 2,
      prefixIcon: Icon(prefixIcon, color: AppColors.textMuted),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.background,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.error, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Curved Header
            ClipPath(
              clipper: CustomHeaderClipper(),
              child: Container(
                width: double.infinity,
                height: AppSizes.headerHeight(context),
                decoration: const BoxDecoration(
                  gradient: AppColors.primaryGradient,
                ),
                child: SafeArea(
                  child: AnimatedBlobBackground(
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: AppSizes.responsiveWidth(context, 66),
                            height: AppSizes.responsiveWidth(context, 66),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              color: Colors.white.withValues(alpha: 0.22),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.45)),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFB50060)
                                      .withValues(alpha: 0.35),
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(
                                AppSizes.responsiveWidth(context, 12),
                              ),
                              child: Image.asset(
                                'assets/images/logo_jk.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          SizedBox(height: AppSizes.responsiveSpacing(context, 14)),
                          Text(
                            'Buat Akun Baru',
                            style: TextStyle(
                              fontSize: AppSizes.responsiveWidth(context, 24),
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 0.3,
                            ),
                          ),
                          SizedBox(height: AppSizes.responsiveSpacing(context, 5)),
                          Text(
                            'Masuk untuk melaporkan infrastruktur',
                            style: TextStyle(
                              fontSize: AppSizes.responsiveWidth(context, 13),
                              color: Colors.white.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: AppSizes.responsiveSpacing(context, 14)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            
            // Form Card
            Transform.translate(
              offset: const Offset(0, -30),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Email
                      TextFormField(
                        controller: _emailController,
                        validator: _validateEmail,
                        keyboardType: TextInputType.emailAddress,
                        decoration: _inputDecoration(
                          hintText: 'Alamat Email',
                          prefixIcon: Icons.mail_outline_rounded,
                          helperText: 'Pastikan email aktif untuk verifikasi akun',
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Password
                      TextFormField(
                        controller: _passwordController,
                        validator: _validatePassword,
                        obscureText: _obscurePassword,
                        decoration: _inputDecoration(
                          hintText: 'Kata Sandi',
                          prefixIcon: Icons.lock_outline_rounded,
                          helperText: 'Minimal 6 karakter',
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                              color: AppColors.textMuted,
                              size: 20,
                            ),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Konfirmasi Password
                      TextFormField(
                        controller: _confirmPasswordController,
                        validator: _validateConfirmPassword,
                        obscureText: _obscureConfirmPassword,
                        decoration: _inputDecoration(
                          hintText: 'Konfirmasi Kata Sandi',
                          prefixIcon: Icons.lock_outline_rounded,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirmPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                              color: AppColors.textMuted,
                              size: 20,
                            ),
                            onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Register Button
                      ElevatedButton(
                        onPressed: _isLoading ? null : _handleRegister,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                          ),
                          elevation: 4,
                          shadowColor: AppColors.primary.withValues(alpha: 0.4),
                        ),
                        child: _isLoading 
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Daftar',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                                ),
                                SizedBox(width: 8),
                                Icon(Icons.arrow_forward_rounded, size: 20),
                              ],
                            ),
                      ),

                      const SizedBox(height: 20),

                      // Divider OR
                      Row(
                        children: [
                          Expanded(child: Divider(color: AppColors.border, thickness: 1)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'ATAU',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(child: Divider(color: AppColors.border, thickness: 1)),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Tombol Google (tampilan standar)
                      GoogleSignInButton(
                        label: 'Daftar dengan Google',
                        isLoading: _isLoading,
                        onPressed: _handleGoogleRegister,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            
            // Footer Link
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Sudah punya akun? ',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: const Text(
                    'Masuk',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

