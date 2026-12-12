import 'package:flutter/material.dart';

/// DigiNest luxury architectural palette (shared with the web panel and posters):
/// Warm Terracotta + Espresso Charcoal + Champagne Gold + Warm Ivory.
const brandTerracotta = Color(0xFF8C4A27); // Deep Terracotta: app bar, primary buttons, key actions.
const brandTerracottaLight = Color(0xFFA65A32); // Warm Terracotta: gradient end, links.
const brandEspresso = Color(0xFF1E1A18); // Espresso Charcoal: dark hero cards, strong text.
const brandEspressoSoft = Color(0xFF2C2522); // Espresso, lighter: dark gradient end.
const brandGold = Color(0xFFD4AF6A); // Champagne Gold: borders, icons, highlights on dark.
const brandGoldLight = Color(0xFFE6C88B); // Light gold: text/icons on espresso.
/// Gold is too light for text on white (2.1:1). Gold-toned text on light cards uses this ink (6.3:1).
const brandGoldInk = Color(0xFF7A5A1E);
const pageBackground = Color(0xFFFAF7F2); // Warm Ivory canvas.
const cardBorder = Color(0xFFE8DFD3);
const textStrong = brandEspresso; // headings and ₹ figures (16:1 on ivory).
const textMuted = Color(0xFF5E5149); // warm taupe subtitles (7.2:1 on ivory).

/// Status text on white / tinted pills (WCAG AA ≥ 4.5:1). Bright greens/oranges stay for bars and borders only.
const statusOkInk = Color(0xFF1F6B35); // approved, paid, checked in
const statusWaitInk = Color(0xFF8A4B00); // waiting, pending
const statusBadInk = Color(0xFFA1261B); // denied, overdue

/// Older names kept so every screen picks up the palette.
const brandDeep = brandTerracotta;
const brandJade = brandTerracottaLight;
const brandAmber = brandGold;
const brandBlue = brandTerracotta;
const brandBright = brandTerracottaLight;
const brandTeal = brandTerracottaLight;

/// Terracotta: app bar and login/join headers.
const brandGradient = LinearGradient(
  colors: [brandTerracotta, brandTerracottaLight],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Espresso: dashboard hero cards (white and light-gold text on top).
const heroGradient = LinearGradient(
  colors: [brandEspresso, brandEspressoSoft],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Soft ambient shadow used under every white card.
const cardShadow = [BoxShadow(color: Color(0x0D1E1A18), blurRadius: 14, offset: Offset(0, 5))];

/// Shadow under the hero banners.
const heroShadow = [BoxShadow(color: Color(0x331E1A18), blurRadius: 18, offset: Offset(0, 8))];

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
    onPrimary: Colors.white,
    secondary: brandGold,
    onSecondary: brandEspresso,
    tertiary: brandTerracottaLight,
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
    appBarTheme: const AppBarTheme(backgroundColor: brandTerracotta, foregroundColor: Colors.white, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 1.5,
      shadowColor: const Color(0x261E1A18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: cardBorder)),
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(color: textStrong, fontSize: 16, fontWeight: FontWeight.w500),
      subtitleTextStyle: TextStyle(color: textMuted, fontSize: 14),
      iconColor: brandTerracotta,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: brandEspresso,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      actionTextColor: brandGoldLight,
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
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: brandTerracotta)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: const TextStyle(color: textMuted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: cardBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: brandTerracotta, width: 2)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      selectedColor: brandGold.withValues(alpha: 0.30),
      checkmarkColor: brandEspresso,
      side: const BorderSide(color: cardBorder),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: brandTerracotta, linearTrackColor: Color(0xFFF1E7DA)),
    badgeTheme: const BadgeThemeData(backgroundColor: brandGold, textColor: brandEspresso),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: brandGold.withValues(alpha: 0.35),
      elevation: 3,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? brandTerracotta : textMuted,
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) =>
          IconThemeData(color: states.contains(WidgetState.selected) ? brandTerracotta : textMuted)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: brandTerracotta, foregroundColor: Colors.white),
    dividerTheme: const DividerThemeData(color: cardBorder),
  );
}

/// The DigiNest logo (buildings, roof and "DigiNest" wordmark in terracotta and gold).
/// Same artwork as the launcher icon; source: branding/diginest_logo.svg.
const diginestLogoAsset = 'branding/diginest_fg.png';

/// Older painted DigiNest mark: an apartment block resting in a champagne-gold nest, inside a terracotta shield.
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
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: Image.asset(diginestLogoAsset, fit: BoxFit.contain));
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
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(
        color: pageBackground,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Image.asset(diginestLogoAsset, fit: BoxFit.contain),
    );
  }
}

/// Terracotta gradient header used at the top of the login and join screens.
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
