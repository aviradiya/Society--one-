import 'package:flutter/material.dart';

/// DigiNest "Forest Pine & Marigold Amber" colour system (shared with the web).
const brandDeep = Color(0xFF0B3B2E); // Deep Forest Pine: primary brand, headers.
const brandJade = Color(0xFF115E59); // Rich Jade: gradient end.
const brandAmber = Color(0xFFD97706); // Marigold Amber: progress, active badges, highlights.
const pageBackground = Color(0xFFF7F8F5); // Warm Alabaster canvas.
const cardBorder = Color(0xFFE4E7E2);
const textStrong = Color(0xFF111827); // Obsidian Charcoal: headings and ₹ figures.
const textMuted = Color(0xFF52605B); // Warm Slate: subtitles.

/// Older names kept so every screen picks up the new palette.
const brandBlue = brandDeep;
const brandBright = brandJade;
const brandTeal = brandJade;

const brandGradient = LinearGradient(
  colors: [brandDeep, brandJade],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Soft ambient shadow used under every white card.
const cardShadow = [BoxShadow(color: Color(0x0D0B3B2E), blurRadius: 14, offset: Offset(0, 5))];

/// Shadow under the green hero banners.
const heroShadow = [BoxShadow(color: Color(0x330B3B2E), blurRadius: 18, offset: Offset(0, 8))];

/// Pure white, radius 18, 1px warm border, ambient shadow.
BoxDecoration elevatedCardDecoration({Color color = Colors.white}) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: cardBorder),
      boxShadow: cardShadow,
    );

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandDeep,
    primary: brandDeep,
    secondary: brandAmber,
    tertiary: brandJade,
    surface: Colors.white,
    onSurface: textStrong,
    onSurfaceVariant: textMuted,
    surfaceTint: Colors.transparent,
  );
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pageBackground,
    textTheme: base.textTheme.apply(bodyColor: textStrong, displayColor: textStrong).copyWith(
          bodySmall: base.textTheme.bodySmall?.copyWith(color: textMuted),
          labelSmall: base.textTheme.labelSmall?.copyWith(color: textMuted),
        ),
    appBarTheme: const AppBarTheme(backgroundColor: brandDeep, foregroundColor: Colors.white, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 1.5,
      shadowColor: const Color(0x260B3B2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: cardBorder)),
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(color: textStrong, fontSize: 16, fontWeight: FontWeight.w500),
      subtitleTextStyle: TextStyle(color: textMuted, fontSize: 14),
      iconColor: brandDeep,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: brandDeep,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      actionTextColor: brandAmber,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brandDeep,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        shape: rounded,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: brandDeep,
        side: const BorderSide(color: cardBorder),
        minimumSize: const Size(0, 50),
        shape: rounded,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: brandJade)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: const TextStyle(color: textMuted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: cardBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: brandJade, width: 2)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      selectedColor: brandAmber.withValues(alpha: 0.18),
      checkmarkColor: brandAmber,
      side: const BorderSide(color: cardBorder),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: brandAmber, linearTrackColor: Color(0xFFF3E8D6)),
    badgeTheme: const BadgeThemeData(backgroundColor: brandAmber, textColor: Colors.white),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: brandAmber.withValues(alpha: 0.16),
      elevation: 3,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? brandDeep : textMuted,
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) =>
          IconThemeData(color: states.contains(WidgetState.selected) ? brandDeep : textMuted)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: brandAmber, foregroundColor: Colors.white),
    dividerTheme: const DividerThemeData(color: cardBorder),
  );
}

/// DigiNest mark: an apartment block resting in an amber nest, inside a forest-pine shield.
/// Same drawing as branding/diginest_logo.svg (100 × 100 grid).
class DigiNestMarkPainter extends CustomPainter {
  const DigiNestMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 100;
    canvas.save();
    canvas.translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2);
    canvas.scale(s);

    final pine = Paint()..color = brandDeep..isAntiAlias = true;
    final white = Paint()..color = Colors.white..isAntiAlias = true;
    final amber = Paint()..color = brandAmber..isAntiAlias = true;

    final shield = Path()
      ..moveTo(50, 4)
      ..lineTo(86, 15)
      ..quadraticBezierTo(90, 16.5, 90, 21)
      ..lineTo(90, 47)
      ..quadraticBezierTo(90, 77, 50, 96)
      ..quadraticBezierTo(10, 77, 10, 47)
      ..lineTo(10, 21)
      ..quadraticBezierTo(10, 16.5, 14, 15)
      ..close();
    canvas.drawPath(shield, pine);

    RRect r(double x, double y, double w, double h, double radius) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(radius));
    canvas.drawRRect(r(25, 43, 12, 25, 1.5), white);
    canvas.drawRRect(r(63, 43, 12, 25, 1.5), white);
    canvas.drawRRect(r(37, 24, 26, 44, 2), white);
    for (final y in const [29.0, 38.0, 47.0]) {
      canvas.drawRRect(r(41, y, 6, 5, 1), pine);
      canvas.drawRRect(r(53, y, 6, 5, 1), pine);
    }
    for (final y in const [48.0, 56.0]) {
      canvas.drawRRect(r(28, y, 6, 4, 1), pine);
      canvas.drawRRect(r(66, y, 6, 4, 1), pine);
    }
    canvas.drawRRect(r(46, 57, 8, 11, 1), amber);

    final nest = Paint()
      ..color = brandAmber
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawPath(Path()..moveTo(19, 63)..quadraticBezierTo(50, 90, 81, 63), nest..strokeWidth = 6);
    canvas.drawPath(Path()..moveTo(27, 75)..quadraticBezierTo(50, 91, 73, 75), nest..strokeWidth = 3.5);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The DigiNest shield mark on its own (no background).
class DigiNestMark extends StatelessWidget {
  const DigiNestMark({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: const CustomPaint(painter: DigiNestMarkPainter()));
}

/// The round app logo: the DigiNest mark on a light disc (used on green headers).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 84});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.13),
      decoration: BoxDecoration(
        color: pageBackground,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: const CustomPaint(painter: DigiNestMarkPainter()),
    );
  }
}

/// Green gradient header used at the top of the login and join screens.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, required this.title, required this.subtitle, this.trailing});
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      padding: EdgeInsets.fromLTRB(24, MediaQuery.of(context).padding.top + 16, 24, 32),
      child: Column(children: [
        if (trailing != null) Align(alignment: Alignment.centerRight, child: trailing!),
        const SizedBox(height: 8),
        const AppLogo(),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15)),
      ]),
    );
  }
}
