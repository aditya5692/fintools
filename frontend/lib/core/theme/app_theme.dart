import 'package:flutter/material.dart';

/// Unified Fintools Design System — cohesive Indigo, Midnight Navy & Slate palette
/// shared across all Marketing pages, Auth windows, and the Lease Accounting app.
class BrandColors {
  // Primary Brand Indigo
  static const Color indigo = Color(0xFF4F46E5);
  static const Color indigoDark = Color(0xFF3730A3);
  static const Color indigoDeep = Color(0xFF312E81);
  static const Color indigoLight = Color(0xFF818CF8);
  static const Color indigoTint = Color(0xFFEEF2FF);
  static const Color indigoBorder = Color(0xFFC7D2FE);

  // Midnight Navy & Ink
  static const Color navy = Color(0xFF0F172A);
  static const Color navyMid = Color(0xFF1E293B);
  static const Color navyIndigo = Color(0xFF1E1B4B);

  // Neutral Surfaces & Borders
  static const Color white = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF8FAFC);
  static const Color surfaceSubtle = Color(0xFFF1F5F9);
  static const Color border = Color(0xFFE2E8F0);
  static const Color borderStrong = Color(0xFFCBD5E1);

  // Typography Neutrals
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textBody = Color(0xFF334155);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textOnDarkMuted = Color(0xFFCBD5E1);

  // Restrained Semantic Accents
  static const Color emerald = Color(0xFF059669);
  static const Color emeraldBright = Color(0xFF10B981);
  static const Color emeraldMint = Color(0xFF34D399);
  static const Color emeraldTint = Color(0xFFECFDF5);
  static const Color amber = Color(0xFFD97706);
  static const Color amberTint = Color(0xFFFFFBEB);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerTint = Color(0xFFFEF2F2);
  static const Color sky = Color(0xFF0284C7);
  static const Color skyTint = Color(0xFFF0F9FF);

  static const LinearGradient heroDarkGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, navyIndigo],
  );

  static const LinearGradient ctaGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigo, indigoDark],
  );

  static const LinearGradient subtleHeroBg = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [surface, white],
  );
}

class AppTheme {
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: BrandColors.indigo,
        primary: BrandColors.indigo,
        secondary: BrandColors.navy,
        surface: BrandColors.white,
        brightness: Brightness.light,
      ),
      scaffoldBackgroundColor: BrandColors.surface,
      textTheme: ThemeData.light().textTheme.apply(
        fontFamily: 'Inter',
        fontFamilyFallback: const [
          '-apple-system',
          'BlinkMacSystemFont',
          'Segoe UI',
          'Roboto',
          'sans-serif',
        ],
      ),

      appBarTheme: const AppBarTheme(
        backgroundColor: BrandColors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: BrandColors.navy),
        titleTextStyle: TextStyle(
          color: BrandColors.navy,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BrandColors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: BrandColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: BrandColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: BrandColors.indigo, width: 1.6),
        ),
        labelStyle: const TextStyle(
          color: BrandColors.textMuted,
          fontSize: 14,
        ),
        hintStyle: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 13.5,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: BrandColors.indigo,
          foregroundColor: BrandColors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: BrandColors.navy,
          side: const BorderSide(color: BrandColors.borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: BrandColors.textSecondary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
    );
  }

  // Force consistent corporate light theme
  static ThemeData get darkTheme => lightTheme;
}
