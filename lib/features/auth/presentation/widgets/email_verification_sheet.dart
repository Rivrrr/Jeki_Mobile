import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../data/verification_service.dart';

/// Hasil verifikasi email: email yang sudah lolos OTP + token sekali pakai
/// untuk dikirim ke `POST /api/register`.
class EmailVerificationResult {
  const EmailVerificationResult({
    required this.email,
    required this.verificationToken,
  });

  final String email;
  final String verificationToken;
}

/// Lembar bawah untuk verifikasi email lewat kode 6 digit.
///
/// Dipakai pada tahap registrasi awal. Nomor WhatsApp sengaja tidak diminta di
/// sini — verifikasi WA dilakukan belakangan (sebelum laporan pertama) agar
/// pendaftaran tidak berat.
Future<EmailVerificationResult?> showEmailVerificationSheet(
  BuildContext context, {
  required String initialEmail,
}) {
  return showModalBottomSheet<EmailVerificationResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _EmailVerificationSheet(initialEmail: initialEmail),
  );
}

class _EmailVerificationSheet extends StatefulWidget {
  const _EmailVerificationSheet({required this.initialEmail});

  final String initialEmail;

  @override
  State<_EmailVerificationSheet> createState() => _EmailVerificationSheetState();
}

class _EmailVerificationSheetState extends State<_EmailVerificationSheet> {
  final _kodeController = TextEditingController();
  final _emailController = TextEditingController();

  bool _codeSent = false;
  bool _isSending = false;
  bool _isVerifying = false;
  String? _infoMessage;
  String? _errorMessage;

  /// Detik sisa sebelum tombol "Kirim Ulang" aktif.
  int _cooldown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.initialEmail;
    // Kode langsung dikirim saat sheet terbuka: satu langkah lebih sedikit
    // untuk user, dan kegagalan kirim terlihat lebih awal.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sendCode();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _kodeController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    setState(() => _cooldown = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldown <= 1) {
        timer.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  Future<void> _sendCode() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _errorMessage = 'Isi alamat email yang valid dulu.');
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    final result = await VerificationService.requestEmailOtp(email: email);

    if (!mounted) return;

    if (result['success'] == true) {
      setState(() {
        _isSending = false;
        _codeSent = true;
        _infoMessage = result['message'] as String?;
      });
      _startCooldown((result['resendCooldown'] as num?)?.toInt() ?? 60);
      return;
    }

    setState(() {
      _isSending = false;
      _errorMessage = result['message'] as String? ?? 'Gagal mengirim kode.';
    });

    final retryAfter = (result['retryAfter'] as num?)?.toInt();
    if (retryAfter != null && retryAfter > 0) {
      _startCooldown(retryAfter);
    }
  }

  Future<void> _verify() async {
    final kode = _kodeController.text.trim();
    if (kode.length != 6) {
      setState(() => _errorMessage = 'Kode verifikasi harus 6 digit.');
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorMessage = null;
    });

    final result = await VerificationService.verifyEmailOtp(
      email: _emailController.text.trim(),
      kode: kode,
    );

    if (!mounted) return;

    if (result['success'] == true) {
      final token = result['verificationToken'] as String?;
      if (token == null || token.isEmpty) {
        setState(() {
          _isVerifying = false;
          _errorMessage = 'Server tidak mengirim token verifikasi. Coba lagi.';
        });
        return;
      }
      Navigator.of(context).pop(
        EmailVerificationResult(
          email: result['email'] as String? ?? _emailController.text.trim(),
          verificationToken: token,
        ),
      );
      return;
    }

    setState(() {
      _isVerifying = false;
      _errorMessage = result['message'] as String? ?? 'Kode salah.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.cardSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              SizedBox(height: AppSizes.responsiveSpacing(context, 18)),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.mark_email_read_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Verifikasi Email',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Kode 6 digit dikirim ke email Anda',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _emailController,
                enabled: !_codeSent,
                keyboardType: TextInputType.emailAddress,
                decoration: _decoration(
                  hint: 'Alamat email',
                  icon: Icons.mail_outline_rounded,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _kodeController,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  letterSpacing: 10,
                  fontWeight: FontWeight.bold,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: _decoration(
                  hint: '000000',
                  icon: Icons.password_rounded,
                ),
                onSubmitted: (_) => _isVerifying ? null : _verify(),
              ),
              if (_infoMessage != null && _errorMessage == null) ...[
                const SizedBox(height: 12),
                _note(_infoMessage!, const Color(0xFF25D366)),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                _note(_errorMessage!, AppColors.error),
              ],
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: (_isVerifying || !_codeSent) ? null : _verify,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppColors.primary.withValues(alpha: 0.5),
                  disabledForegroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                child: _isVerifying
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Verifikasi Email',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: (_isSending || _cooldown > 0) ? null : _sendCode,
                child: _isSending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _cooldown > 0
                            ? 'Kirim ulang dalam ${_cooldown}s'
                            : _codeSent
                                ? 'Kirim Ulang Kode'
                                : 'Kirim Kode',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _note(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.35, color: color),
      ),
    );
  }

  InputDecoration _decoration({required String hint, required IconData icon}) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: AppColors.textMuted, size: 20),
      filled: true,
      fillColor: AppColors.background,
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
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
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.border),
      ),
    );
  }
}
