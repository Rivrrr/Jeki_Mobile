import 'package:flutter/material.dart';
import 'package:infrast/core/constants/app_colors.dart';

/// Utilitas evaluasi kekuatan kata sandi (minimal 8 karakter, huruf besar &
/// kecil, angka, dan simbol).
class PasswordStrengthHelper {
  PasswordStrengthHelper._();

  static bool hasMin8(String value) => value.length >= 8;

  static bool hasUpperAndLower(String value) =>
      value.contains(RegExp(r'[A-Z]')) && value.contains(RegExp(r'[a-z]'));

  static bool hasDigit(String value) => value.contains(RegExp(r'[0-9]'));

  static bool hasSymbol(String value) =>
      value.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=/\\\[\]~`]'));

  static int score(String value) {
    int s = 0;
    if (hasMin8(value)) s++;
    if (hasUpperAndLower(value)) s++;
    if (hasDigit(value)) s++;
    if (hasSymbol(value)) s++;
    return s;
  }

  static bool isStrong(String value) => score(value) == 4;

  static String label(String value) {
    if (value.isEmpty) return 'Belum diisi';
    switch (score(value)) {
      case 0:
      case 1:
        return 'Lemah';
      case 2:
      case 3:
        return 'Sedang';
      default:
        return 'Kuat';
    }
  }

  static Color color(String value) {
    if (value.isEmpty) return AppColors.textMuted;
    switch (score(value)) {
      case 0:
      case 1:
        return AppColors.error;
      case 2:
      case 3:
        return AppColors.warning;
      default:
        return AppColors.success;
    }
  }
}

/// Kartu indikator kekuatan kata sandi (4 segmen bar + 4 kriteria strong password).
class PasswordStrengthIndicator extends StatelessWidget {
  const PasswordStrengthIndicator({
    super.key,
    required this.password,
  });

  final String password;

  @override
  Widget build(BuildContext context) {
    final score = PasswordStrengthHelper.score(password);
    final label = PasswordStrengthHelper.label(password);
    final color = PasswordStrengthHelper.color(password);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Kekuatan Kata Sandi',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: List.generate(4, (idx) {
              final active = password.isNotEmpty && idx < score;
              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 6,
                  margin: EdgeInsets.only(right: idx < 3 ? 6 : 0),
                  decoration: BoxDecoration(
                    color: active ? color : AppColors.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          _CriteriaRow(
            met: PasswordStrengthHelper.hasMin8(password),
            text: 'Minimal 8 karakter',
          ),
          _CriteriaRow(
            met: PasswordStrengthHelper.hasUpperAndLower(password),
            text: 'Huruf besar & huruf kecil (A-Z, a-z)',
          ),
          _CriteriaRow(
            met: PasswordStrengthHelper.hasDigit(password),
            text: 'Mengandung angka (0-9)',
          ),
          _CriteriaRow(
            met: PasswordStrengthHelper.hasSymbol(password),
            text: 'Mengandung simbol (!@#\$%^&*)',
          ),
        ],
      ),
    );
  }
}

class _CriteriaRow extends StatelessWidget {
  const _CriteriaRow({required this.met, required this.text});

  final bool met;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(
            met ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 15,
            color: met ? AppColors.success : AppColors.textMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                color: met ? AppColors.textPrimary : AppColors.textSecondary,
                fontWeight: met ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
