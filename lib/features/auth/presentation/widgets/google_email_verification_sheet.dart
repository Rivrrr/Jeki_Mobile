import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../data/auth_service.dart';
import '../../data/verification_service.dart';

/// Hasil verifikasi email akun Google.
class GoogleEmailVerificationResult {
  final bool success;
  final String role;
  final String message;
  final String? accessToken;
  final Map<String, dynamic>? user;

  const GoogleEmailVerificationResult({
    required this.success,
    this.role = 'masyarakat',
    this.message = '',
    this.accessToken,
    this.user,
  });
}

/// Menampilkan sheet 6 digit OTP untuk menyelesaikan pendaftaran akun Google.
///
/// Sheet ini wajib ditampilkan ketika `AuthService.loginWithGoogle()` membalas
/// `needs_email_verification: true`. Kode dikirim ke inbox akun Google, dan
/// token akses baru diterbitkan setelah kode terbukti benar.
Future<GoogleEmailVerificationResult?> showGoogleEmailVerificationSheet(
  BuildContext context, {
  required String email,
  String? initialMessage,
  int? resendCooldown,
  bool persistSession = true,
}) {
  return showModalBottomSheet<GoogleEmailVerificationResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _GoogleEmailVerificationSheet(
      email: email,
      initialMessage: initialMessage,
      resendCooldown: resendCooldown ?? 60,
      persistSession: persistSession,
    ),
  );
}

class _GoogleEmailVerificationSheet extends StatefulWidget {
  final String email;
  final String? initialMessage;
  final int resendCooldown;
  final bool persistSession;

  const _GoogleEmailVerificationSheet({
    required this.email,
    this.initialMessage,
    required this.resendCooldown,
    required this.persistSession,
  });

  @override
  State<_GoogleEmailVerificationSheet> createState() =>
      _GoogleEmailVerificationSheetState();
}

class _GoogleEmailVerificationSheetState
    extends State<_GoogleEmailVerificationSheet> {
  final _codeController = TextEditingController();
  final _focusNode = FocusNode();

  Timer? _timer;
  int _secondsLeft = 0;
  bool _isVerifying = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _startCooldown(widget.resendCooldown);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    setState(() => _secondsLeft = seconds);
    if (seconds <= 0) return;

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() => _errorText = 'Kode harus 6 digit.');
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorText = null;
    });

    final result = await AuthService.verifyGoogleEmail(
      email: widget.email,
      kode: code,
      persistSession: widget.persistSession,
    );

    if (!mounted) return;

    if (result['success'] == true) {
      Navigator.pop(
        context,
        GoogleEmailVerificationResult(
          success: true,
          role: (result['role'] ?? 'masyarakat') as String,
          accessToken: result['access_token'] as String?,
          user: result['user'] is Map
              ? Map<String, dynamic>.from(result['user'] as Map)
              : null,
        ),
      );
      return;
    }

    setState(() {
      _isVerifying = false;
      _errorText = (result['message'] ?? 'Kode verifikasi tidak valid.')
          .toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.85;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppSizes.radiusXL)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: AppSizes.paddingLG,
            right: AppSizes.paddingLG,
            top: AppSizes.paddingLG,
            bottom: MediaQuery.of(context).viewInsets.bottom + AppSizes.paddingLG,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.textMuted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: AppSizes.paddingLG),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppSizes.radiusMD),
                      ),
                      child: const Icon(
                        Icons.mark_email_read_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: AppSizes.paddingMD),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verifikasi Email',
                            style: TextStyle(
                              fontSize: 16.0,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Satu langkah lagi sebelum akun aktif.',
                            style: TextStyle(
                              fontSize: 13.0,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: AppSizes.paddingMD),
                Container(
                  padding: const EdgeInsets.all(AppSizes.paddingMD),
                  decoration: BoxDecoration(
                    color: AppColors.statusVerification.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppSizes.radiusMD),
                    border: Border.all(
                      color: AppColors.statusVerification.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: AppColors.statusVerification,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.initialMessage ??
                              'Kami mengirim 6 digit kode ke ${widget.email}. '
                                  'Masukkan kode tersebut untuk mengaktifkan akun Google Anda.',
                          style: TextStyle(
                            fontSize: 13.0,
                            height: 1.45,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSizes.paddingLG),
                TextField(
                  controller: _codeController,
                  focusNode: _focusNode,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 12,
                    color: AppColors.textPrimary,
                  ),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '······',
                    hintStyle: TextStyle(
                      letterSpacing: 12,
                      color: AppColors.textMuted,
                    ),
                    filled: true,
                    fillColor: AppColors.background,
                    errorText: _errorText,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radiusMD),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radiusMD),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 1.6,
                      ),
                    ),
                  ),
                  onChanged: (value) {
                    if (_errorText != null && value.isNotEmpty) {
                      setState(() => _errorText = null);
                    }
                    if (value.length == 6) _verify();
                  },
                ),
                const SizedBox(height: AppSizes.paddingMD),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _secondsLeft > 0
                          ? 'Kirim ulang tersedia dalam ${_secondsLeft}s'
                          : 'Belum menerima kode? Cek folder spam.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                if (_secondsLeft == 0) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _isVerifying
                        ? null
                        : () async {
                            final res = await VerificationService.requestEmailOtp(
                              email: widget.email,
                              purpose: 'register',
                            );
                            if (res['success'] == true) {
                              _startCooldown((res['resendCooldown'] as num?)?.toInt() ?? 60);
                            }
                          },
                    child: const Text(
                      'Kirim Ulang Kode Verifikasi',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSizes.paddingLG),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isVerifying ? null : _verify,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppColors.primary.withValues(alpha: 0.5),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppSizes.radiusMD),
                      ),
                    ),
                    child: _isVerifying
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : Text(
                            'Verifikasi & Masuk',
                            style: TextStyle(
                              fontSize: 15.0,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
