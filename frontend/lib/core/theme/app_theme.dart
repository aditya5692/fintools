import 'package:flutter/material.dart';

class AppTheme {
  // A clean, strictly professional minimalist palette
  static const Color _primary = Color(0xFF0F172A); // Slate 900
  static const Color _bg = Color(0xFFF8FAFC); // Slate 50 (Very light gray)

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      colorSchemeSeed: _primary,
      brightness: Brightness.light,
      scaffoldBackgroundColor: _bg,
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
        backgroundColor: _bg,
        elevation: 0,
        iconTheme: IconThemeData(color: _primary),
        titleTextStyle: TextStyle(
          color: _primary,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _primary, width: 1.5),
        ),
        labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          elevation: 0, // Flat design for minimalism
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ), // Standard slight-round
          textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFF475569),
          textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
        ),
      ),
    );
  }

  // Force exactly the same theme for both modes to ensure the aesthetic stays purely corporate and clean.
  static ThemeData get darkTheme => lightTheme;
}
