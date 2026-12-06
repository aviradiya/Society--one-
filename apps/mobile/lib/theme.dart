import 'package:flutter/material.dart';

/// Society One look: deep blue brand, soft background, rounded cards.
const brandBlue = Color(0xFF244E9A);
const brandDeep = Color(0xFF16336B);
const brandTeal = Color(0xFF1E9C8A);
/// Dual-tone partner colour: dark orange, used for accents and highlights.
const brandOrange = Color(0xFFD9641E);
const brandOrangeSoft = Color(0xFFFBEEE3);
const pageBackground = Color(0xFFF2F5FB);

const brandGradient = LinearGradient(
  colors: [brandDeep, brandBlue, Color(0xFF3A6FD0)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: brandBlue, primary: brandBlue, secondary: brandOrange, surface: Colors.white);
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pageBackground,
    appBarTheme: const AppBarTheme(backgroundColor: brandBlue, foregroundColor: Colors.white, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 2,
      shadowColor: const Color(0x22244E9A),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFEAEEF6))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 50), shape: rounded, textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: rounded, textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD5DCE8))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: brandBlue, width: 2)),
    ),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: brandBlue.withValues(alpha: 0.14),
      elevation: 3,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? brandBlue : const Color(0xFF5B6475),
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) =>
          IconThemeData(color: states.contains(WidgetState.selected) ? brandBlue : const Color(0xFF5B6475))),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: brandBlue, foregroundColor: Colors.white),
    dividerTheme: const DividerThemeData(color: Color(0xFFE3E8F2)),
  );
}

/// The round app logo: a building in a white circle.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 84});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Icon(Icons.apartment_rounded, size: size * 0.55, color: brandBlue),
    );
  }
}

/// Blue gradient header used at the top of the login and join screens.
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
