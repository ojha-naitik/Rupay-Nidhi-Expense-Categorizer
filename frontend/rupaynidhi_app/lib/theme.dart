import 'package:material_ui/material_ui.dart';

const primary = Color(0xFF0F7D6C);
const primaryLight = Color(0xFF0BCFB5);
const accent = Color(0xFF1FD17C);
const background = Color(0xFFF2FBF8);
const border = Color(0xFFD3F1EA);
const ink = Color(0xFF1F2A44);
const muted = Color(0xFF6E7787);
const gradient = LinearGradient(colors: [primary, accent]);

ThemeData appTheme() {
  OutlineInputBorder line(Color c, [double w = 1.2]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    scaffoldBackgroundColor: background,
    colorScheme: ColorScheme.fromSeed(seedColor: primary)
        .copyWith(primary: primary, surface: Colors.white, onSurface: ink),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: const Color(0xFFFBFDFD),
      border: line(const Color(0xFFC9D1D9)),
      enabledBorder: line(const Color(0xFFC9D1D9)),
      focusedBorder: line(primary, 2),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      foregroundColor: ink,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: border,
    ),
  );
}

BoxDecoration panel([double radius = 18]) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: border),
  boxShadow: [
    BoxShadow(
      color: primary.withValues(alpha: 0.08),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ],
);

class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.busy = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final off = busy || onPressed == null;
    return Opacity(
      opacity: off ? 0.6 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: primary.withValues(alpha: 0.3),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: off ? null : onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 15),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    Icon(icon, color: Colors.white),
                  const SizedBox(width: 12),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A panel that lifts under the mouse and can be clicked.
class HoverCard extends StatefulWidget {
  const HoverCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => over = true),
    onExit: (_) => setState(() => over = false),
    child: AnimatedSlide(
      duration: const Duration(milliseconds: 150),
      offset: Offset(0, over && widget.onTap != null ? -0.03 : 0),
      child: DecoratedBox(
        decoration: panel(),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: widget.child,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The soft green waves behind the login page.
class Waves extends CustomPainter {
  const Waves();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    canvas.drawCircle(
      Offset(w * 0.08, 0),
      h * 0.25,
      Paint()..color = border.withValues(alpha: 0.5),
    );
    canvas.drawCircle(
      Offset(w, h * 0.04),
      h * 0.22,
      Paint()..color = border.withValues(alpha: 0.6),
    );
    void wave(double top, double dip, Color color) {
      final path = Path()
        ..moveTo(0, h * top)
        ..cubicTo(
          w * 0.22,
          h * (top - 0.05),
          w * 0.3,
          h * dip,
          w * 0.55,
          h * dip,
        )
        ..cubicTo(
          w * 0.75,
          h * dip,
          w * 0.85,
          h * (dip - 0.12),
          w,
          h * (dip - 0.08),
        )
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    wave(0.55, 0.85, const Color(0xFFC4F4E8));
    wave(0.66, 0.96, primaryLight.withValues(alpha: 0.45));
    wave(0.77, 1.04, primary.withValues(alpha: 0.75));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
