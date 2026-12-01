import 'package:flutter/material.dart';

/// Tombol masuk/daftar dengan Google, mengikuti tampilan tombol Google
/// standar: latar putih, border tipis abu-abu, logo "G" berwarna resmi,
/// teks netral di tengah.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF3C4043),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFDADCE0)),
          ),
          side: const BorderSide(color: Color(0xFFDADCE0)),
          elevation: 0,
        ),
        child: isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF4285F4),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const GoogleLogo(size: 20),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF3C4043),
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Logo "G" Google 4 warna, digambar dengan CustomPainter supaya tetap
/// tajam di semua kerapatan layar tanpa perlu aset gambar.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleLogoPainter()),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  static const Color _blue = Color(0xFF4285F4);
  static const Color _red = Color(0xFFEA4335);
  static const Color _yellow = Color(0xFFFBBC05);
  static const Color _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    // Skala dari koordinat resmi SVG Google "G" (viewBox 0 0 24 24).
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    // 1. Biru (kanan & batang tengah horizontal)
    final bluePath = Path()
      ..moveTo(23.745, 12.27)
      ..cubicTo(23.745, 11.57, 23.685, 10.87, 23.555, 10.20)
      ..lineTo(12.0, 10.20)
      ..lineTo(12.0, 14.71)
      ..lineTo(18.60, 14.71)
      ..cubicTo(18.31, 16.23, 17.46, 17.53, 16.20, 18.39)
      ..lineTo(16.20, 21.44)
      ..lineTo(20.08, 21.44)
      ..cubicTo(22.35, 19.35, 23.745, 16.27, 23.745, 12.27)
      ..close();
    canvas.drawPath(bluePath, Paint()..color = _blue);

    // 2. Hijau (bawah)
    final greenPath = Path()
      ..moveTo(12.0, 24.0)
      ..cubicTo(15.24, 24.0, 17.95, 22.92, 19.93, 21.09)
      ..lineTo(16.05, 18.04)
      ..cubicTo(14.97, 18.76, 13.60, 19.20, 12.0, 19.20)
      ..cubicTo(8.88, 19.20, 6.23, 17.09, 5.28, 14.24)
      ..lineTo(1.29, 14.24)
      ..lineTo(1.29, 17.38)
      ..cubicTo(3.26, 21.30, 7.31, 24.0, 12.0, 24.0)
      ..close();
    canvas.drawPath(greenPath, Paint()..color = _green);

    // 3. Kuning (kiri)
    final yellowPath = Path()
      ..moveTo(5.28, 14.24)
      ..cubicTo(5.04, 13.52, 4.90, 12.75, 4.90, 12.0)
      ..cubicTo(4.90, 11.25, 5.04, 10.48, 5.28, 9.76)
      ..lineTo(5.28, 6.62)
      ..lineTo(1.29, 6.62)
      ..cubicTo(0.47, 8.24, 0.0, 10.06, 0.0, 12.0)
      ..cubicTo(0.0, 13.94, 0.47, 15.76, 1.29, 17.38)
      ..lineTo(5.28, 14.24)
      ..close();
    canvas.drawPath(yellowPath, Paint()..color = _yellow);

    // 4. Merah (atas)
    final redPath = Path()
      ..moveTo(12.0, 4.80)
      ..cubicTo(13.77, 4.80, 15.35, 5.41, 16.60, 6.60)
      ..lineTo(20.02, 3.18)
      ..cubicTo(17.95, 1.19, 15.24, 0.0, 12.0, 0.0)
      ..cubicTo(7.31, 0.0, 3.26, 2.70, 1.29, 6.62)
      ..lineTo(5.28, 9.76)
      ..cubicTo(6.23, 6.91, 8.88, 4.80, 12.0, 4.80)
      ..close();
    canvas.drawPath(redPath, Paint()..color = _red);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
