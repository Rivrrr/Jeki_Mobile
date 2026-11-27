import 'package:flutter/material.dart';
import 'package:infrast/core/constants/api_constants.dart';
import 'package:infrast/core/constants/app_colors.dart';
import 'package:infrast/core/constants/app_sizes.dart';
import 'package:infrast/features/auth/data/auth_service.dart';
import 'package:infrast/features/auth/presentation/widgets/google_email_verification_sheet.dart';
import 'package:infrast/features/auth/presentation/widgets/google_sign_in_button.dart';
import 'package:infrast/features/auth/presentation/screens/register_screen.dart';
import 'package:infrast/features/pelaksana/presentation/main_pelaksana_page.dart';
import 'package:infrast/features/masyarakat/presentation/pages/main_navigation_page.dart';
import 'package:infrast/presentation/widgets/animated_blob_background.dart';
import 'package:infrast/presentation/widgets/dialogs/user_friendly_dialog.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _obscurePassword = true;
  bool _isLoading = false;

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    // Pemanasan auto-discovery base URL di background
    ApiConstants.warmup();
  }

  // Validasi format email
  String? _validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email tidak boleh kosong';
    }
    final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegex.hasMatch(value.trim())) {
      return 'Format email tidak valid';
    }
    return null;
  }

  // Validasi password
  String? _validatePassword(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Kata sandi tidak boleh kosong';
    }
    if (value.length < 6) {
      return 'Kata sandi minimal 6 karakter';
    }
    return null;
  }

  void _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final result = await AuthService.login(
      _emailController.text.trim(),
      _passwordController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result['success'] == true) {
      final role = result['role'] as String? ?? 'masyarakat';

      // Routing berdasarkan role
      final Widget destination = role == 'pelaksana'
          ? const MainPelaksanaPage()
          : const MainNavigation();

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => destination),
      );
    } else {
      // Penanganan error ramah pengguna
      if (result['isNetworkError'] == true) {
        UserFriendlyDialog.show(
          context: context,
          type: DialogType.error,
          title: ApiConstants.userNetworkTitle,
          message: ApiConstants.userNetworkMessage,
          solutionSteps: ApiConstants.userNetworkSteps,
          primaryButtonText: 'Coba Lagi',
        );
      } else if (result['role_mismatch'] == true) {
        UserFriendlyDialog.show(
          context: context,
          type: DialogType.warning,
          title: 'Akun Tidak Dapat Masuk',
          message:
              result['message'] ??
              'Akun ini tidak dapat menggunakan aplikasi JEKI di HP.',
          solutionSteps: const [
            'Aplikasi ini digunakan oleh warga dan petugas pelaksana.',
            'Jika Anda petugas administrasi, silakan masuk melalui situs resmi JEKI.',
          ],
          primaryButtonText: 'Mengerti',
        );
      } else {
        UserFriendlyDialog.show(
          context: context,
          type: DialogType.error,
          title: 'Gagal Masuk',
          message:
              result['message'] ??
              'Email atau kata sandi yang Anda masukkan salah.',
          solutionSteps: const [
            'Pastikan email dan kata sandi sudah benar.',
            'Periksa huruf besar/kecil pada kata sandi.',
          ],
          primaryButtonText: 'Coba Lagi',
        );
      }
    }
  }

  /// Login memakai akun Google (SSO masyarakat).
  void _handleGoogleLogin() async {
    setState(() => _isLoading = true);

    final result = await AuthService.loginWithGoogle(mode: 'login');

    if (!mounted) return;
    setState(() => _isLoading = false);

    // 1. Sukses masuk langsung
    if (result['success'] == true) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const MainNavigation()),
      );
      return;
    }

    // 2. Dibatalkan oleh pengguna
    if (result['cancelled'] == true) return;

    // 3. Butuh verifikasi email (jika akun baru atau belum verifikasi OTP)
    if (result['needs_email_verification'] == true) {
      final verifyResult = await showGoogleEmailVerificationSheet(
        context,
        email: result['email'] as String? ?? '',
        initialMessage: result['message'] as String?,
        resendCooldown: (result['resend_cooldown'] as num?)?.toInt(),
      );

      if (verifyResult != null && verifyResult.success && mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const MainNavigation()),
        );
      }
      return;
    }

    // 4. Belum terdaftar -> tampilkan dialog peringatan disuruh registrasi
    if (result['is_registered'] == false) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 28),
              SizedBox(width: 10),
              Text(
                'Akun Belum Terdaftar',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Text(
            result['message'] ??
                'Akun Google ini belum terdaftar di JEKI. Silakan lakukan registrasi terlebih dahulu.',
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
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Daftar Sekarang'),
            ),
          ],
        ),
      );
      return;
    }

    // 5. Role mismatch (bukan akun masyarakat)
    if (result['role_mismatch'] == true) {
      UserFriendlyDialog.show(
        context: context,
        type: DialogType.warning,
        title: 'Khusus Warga Masyarakat',
        message: result['message'] ??
            'Login Google hanya diperuntukkan bagi warga masyarakat. Akun petugas pelaksana silakan masuk melalui formulir login dengan email dan kata sandi.',
        solutionSteps: const [
          'Gunakan formulir login biasa di atas.',
          'Masukkan email dan kata sandi petugas pelaksana.',
        ],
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
      title: 'Gagal Masuk dengan Google',
      message: result['message'] ?? 'Silakan coba beberapa saat lagi.',
      solutionSteps: const [
        'Pastikan perangkat memiliki koneksi internet.',
        'Gunakan akun Google pribadi yang aktif.',
        'Jika masalah berlanjut, masuk dengan email dan kata sandi.',
      ],
      primaryButtonText: 'Mengerti',
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            // â”€â”€ Curved Header â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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
                                color: Colors.white.withValues(alpha: 0.45),
                              ),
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
                          SizedBox(
                            height: AppSizes.responsiveSpacing(context, 16),
                          ),
                          Text(
                            'Masuk Ke Akun',
                            style: TextStyle(
                              fontSize: AppSizes.responsiveWidth(context, 25),
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 0.3,
                            ),
                          ),
                          SizedBox(
                            height: AppSizes.responsiveSpacing(context, 6),
                          ),
                          Text(
                            'Masuk untuk melaporkan infrastruktur',
                            style: TextStyle(
                              fontSize: AppSizes.responsiveWidth(context, 13),
                              color: Colors.white.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(
                            height: AppSizes.responsiveSpacing(context, 16),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Form card — beri jarak dari lekukan header, tanpa menimpanya
            const SizedBox(height: 8),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.cardSurface,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Email Field
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        validator: _validateEmail,
                        decoration: InputDecoration(
                          hintText: 'Alamat Email',
                          prefixIcon: const Icon(
                            Icons.mail_outline_rounded,
                            color: AppColors.textMuted,
                          ),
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
                            borderSide: const BorderSide(
                              color: AppColors.primary,
                              width: 1.5,
                            ),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: AppColors.error,
                            ),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 16,
                            horizontal: 16,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Password Field
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        validator: _validatePassword,
                        decoration: InputDecoration(
                          hintText: 'Kata Sandi',
                          prefixIcon: const Icon(
                            Icons.lock_outline_rounded,
                            color: AppColors.textMuted,
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: AppColors.textMuted,
                              size: 20,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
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
                            borderSide: const BorderSide(
                              color: AppColors.primary,
                              width: 1.5,
                            ),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: AppColors.error,
                            ),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 16,
                            horizontal: 16,
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // TOMBOL LOGIN
                      ElevatedButton(
                        onPressed: _isLoading ? null : _handleLogin,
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
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'Masuk',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.arrow_forward_rounded, size: 20),
                                ],
                              ),
                      ),

                      const SizedBox(height: 16),

                      // â”€â”€ Divider OR â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                      Row(
                        children: [
                          Expanded(
                            child: Divider(
                              color: AppColors.border,
                              thickness: 1,
                            ),
                          ),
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
                          Expanded(
                            child: Divider(
                              color: AppColors.border,
                              thickness: 1,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Tombol Google (tampilan standar)
                      GoogleSignInButton(
                        label: 'Masuk dengan Google',
                        isLoading: _isLoading,
                        onPressed: _handleGoogleLogin,
                      ),
                    ],
                  ),
                ),
              ),

            // Link daftar (hanya untuk masyarakat)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Belum punya akun? ',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RegisterScreen(),
                      ),
                    );
                  },
                  child: const Text(
                    'Daftar Sekarang',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

}

class CustomHeaderClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 48);

    // Smooth organic wave dipping on left and swooping across
    path.cubicTo(
      size.width * 0.28,
      size.height - 12,
      size.width * 0.65,
      size.height - 75,
      size.width,
      size.height - 42,
    );

    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}
