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
    final double s = size.width;
    final Offset c = Offset(s / 2, s / 2);
    final double stroke = s * 0.23;
    final Rect rect = Rect.fromCircle(center: c, radius: (s - stroke) / 2);

    void arc(double startDeg, double sweepDeg, Color color) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = color;
      canvas.drawArc(
        rect,
        startDeg * 3.1415926535 / 180,
        sweepDeg * 3.1415926535 / 180,
        false,
        paint,
      );
    }

    // Segmen warna khas logo Google (searah jarum jam dari kanan).
    arc(-8, 62, _green); // kanan-bawah
    arc(54, 66, _yellow); // kiri-bawah
    arc(120, 82, _red); // kiri-atas
    arc(202, 128, _blue); // atas sampai kanan-atas

    // Batang horizontal huruf "G".
    final double barH = stroke;
    final double barTop = c.dy - barH / 2;
    canvas.drawRect(
      Rect.fromLTWH(c.dx - s * 0.04, barTop, s * 0.52, barH),
      Paint()..color = _blue,
    );
    // Cekungan agar batang terbaca sebagai huruf G, bukan silang.
    canvas.drawRect(
      Rect.fromLTWH(c.dx - s * 0.04, barTop, s * 0.22, barH),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
