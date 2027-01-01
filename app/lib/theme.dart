import 'package:material_ui/material_ui.dart';

/// Must stay the same as the colours at the top of src/index.css.
abstract final class Look {
  static const background = Color(0xff0d0c13);
  static const panel = Color(0xff1a1821);
  static const glass = Color(0x14ffffff);
  static const glassStrong = Color(0x20ffffff);
  static const line = Color(0x26ffffff);
  static const text = Color(0xfffafafa);
  static const soft = Color(0xffd5d5d5);
  static const muted = Color(0xff999999);
  static const accent = Color(0xfff25d0d);
  static const accentLight = Color(0xffff9e69);
  static const onAccent = Color(0xff190e08);
  static const button = Color(0xff37353f);
  static const buttonDim = Color(0xff27252e);
  static const off = Color(0xfff9dedc);
  static const offDark = Color(0xff601410);
  static const leave = Color(0xffdc362e);
  static const error = Color(0xffffb58c);
}

/// One for each person. Must stay the same as COLOURS in src/media.ts.
const teamColours = ['#e5484d', '#0b8bd9', '#2b9a66', '#c2570c', '#8e4ec6'];

/// Grey if it is not one of them.
Color teamColour(String? given) {
  final known = teamColours.contains(given) ? given! : '#6b7280';
  return Color(0xff000000 | int.parse(known.substring(1), radix: 16));
}

OutlineInputBorder _border(Color colour) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(11),
  borderSide: BorderSide(color: colour),
);

final razaTheme = ThemeData(
  fontFamily: 'Inter',
  scaffoldBackgroundColor: Look.background,
  colorScheme: const ColorScheme.dark(
    primary: Look.accent,
    onPrimary: Look.onAccent,
    secondary: Look.accentLight,
    surface: Look.panel,
    onSurface: Look.text,
    error: Look.error,
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: Look.accentLight,
    selectionColor: Color(0x66f25d0d),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0x0bffffff),
    hoverColor: const Color(0x0affffff),
    hintStyle: const TextStyle(color: Look.muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: _border(const Color(0x30ffffff)),
    enabledBorder: _border(const Color(0x30ffffff)),
    focusedBorder: _border(Look.accentLight),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      disabledBackgroundColor: Look.accent.withValues(alpha: 0.45),
      disabledForegroundColor: Look.onAccent,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      backgroundColor: Look.glassStrong,
      foregroundColor: Look.text,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16),
    ),
  ),
  tooltipTheme: TooltipThemeData(
    waitDuration: const Duration(milliseconds: 500),
    decoration: BoxDecoration(color: Look.button, borderRadius: BorderRadius.circular(8)),
    textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Look.text),
  ),
);

/// The frame around every screen outside a call: logo, warm glow and centred content.
class RazaPage extends StatelessWidget {
  const RazaPage({super.key, required this.child, this.onHome});
  final Widget child;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        const Glow(at: Alignment(-0.3, -0.35), size: 260, colour: Color(0x407e3af2)),
        const Glow(at: Alignment(0.3, 0.45), size: 260, colour: Color(0x48f25d0d)),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: InkWell(
                onTap: onHome,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(padding: EdgeInsets.all(8), child: Logo()),
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Soft light behind everything. A blur, because a gradient this faint showed a hard edge.
class Glow extends StatelessWidget {
  const Glow({super.key, required this.at, required this.size, required this.colour});
  final Alignment at;
  final double size;
  final Color colour;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Align(
        alignment: at,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: colour, blurRadius: 180, spreadRadius: 10)],
          ),
        ),
      ),
    ),
  );
}

class Logo extends StatelessWidget {
  const Logo({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      CustomPaint(size: Size.square(28), painter: _LogoPainter()),
      Text('Raza', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
      Text('راځه', style: TextStyle(fontSize: 20, color: Look.muted)),
    ],
  );
}

/// The same shape as public/favicon.svg.
class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32);
    canvas.drawPath(
      Path()
        ..addPolygon(const [Offset(7, 4), Offset(26, 15), Offset(18, 17), Offset(14, 25)], true),
      Paint()..color = Look.accentLight,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => false;
}

/// Frosted glass with a thin edge that catches the light in two corners.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.width = 416});
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(maxWidth: width),
    padding: const EdgeInsets.all(1),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x8cffffff), Color(0x1affffff), Color(0x1affffff), Color(0x59ffffff)],
        stops: [0, 0.35, 0.6, 1],
      ),
      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 8))],
    ),
    child: Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        // The page behind, seen through the glass.
        color: const Color(0xf0262029),
        borderRadius: BorderRadius.circular(23),
      ),
      child: child,
    ),
  );
}

/// A text field with its name above it.
class Labelled extends StatelessWidget {
  const Labelled(this.label, {super.key, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 7,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 14.4, fontWeight: FontWeight.w500, color: Look.soft),
      ),
      child,
    ],
  );
}

enum RoundStyle { normal, off, active, leave, clear }

/// A call button with only an icon, shaped like Google Meet's. The label shows on hover.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style = RoundStyle.normal,
    this.width = 56,
    this.height = 48,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final RoundStyle style;
  final double width;
  final double height;

  /// For example unread messages.
  final int badge;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (style) {
      RoundStyle.normal => (Look.button, Look.text),
      RoundStyle.off => (Look.off, Look.offDark),
      RoundStyle.active => (Look.accent, Look.text),
      RoundStyle.leave => (Look.leave, Look.text),
      RoundStyle.clear => (Colors.transparent, Look.text),
    };
    return Badge(
      isLabelVisible: badge > 0,
      label: Text('$badge', style: const TextStyle(fontWeight: FontWeight.w700)),
      backgroundColor: Look.accentLight,
      textColor: Look.onAccent,
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(icon, size: height < 40 ? 18 : 24),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            fixedSize: Size(width, height),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: background,
            foregroundColor: foreground,
            disabledBackgroundColor: background,
            disabledForegroundColor: foreground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(style == RoundStyle.off ? 16 : 24),
            ),
          ),
        ),
      ),
    );
  }
}

class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) =>
      Text(message, style: const TextStyle(color: Look.error, height: 1.4));
}

const smallMuted = TextStyle(fontSize: 14, height: 1.45, color: Color(0xffbdbdbd));
