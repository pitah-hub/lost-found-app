import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData light() {
    const base = Color(0xFF4361EE);
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: base, brightness: Brightness.light),
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: const Color(0xFFF8F9FA),
      appBarTheme: const AppBarTheme(centerTitle: false),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
      ),
    );
  }

  static ThemeData dark() {
    const base = Color(0xFF4361EE);
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: base, brightness: Brightness.dark),
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: const Color(0xFF121212),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: Color(0xFF121212),
        foregroundColor: Color(0xFFE6EFFA),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF2E3E57)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF2E3E57)),
        ),
        filled: true,
        fillColor: const Color(0xFF1A2232),
      ),
    );
  }
}
