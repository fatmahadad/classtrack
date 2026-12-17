import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';

class AppTheme {
  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);
  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
        seedColor: dark ? const Color(0xFFD6B36A) : AppConstants.primary,
        brightness: brightness,
        primary: dark ? const Color(0xFFD6B36A) : AppConstants.primary,
        onPrimary: dark ? const Color(0xFF14151B) : Colors.white,
        secondary: dark ? const Color(0xFF8EA7FF) : AppConstants.primary,
        error: AppConstants.error,
        surface: dark ? const Color(0xFF1B1A24) : Colors.white);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          dark ? const Color(0xFF111018) : AppConstants.canvas,
      fontFamily: 'Poppins',
      textTheme: GoogleFonts.poppinsTextTheme(
          ThemeData(brightness: brightness).textTheme),
      appBarTheme: AppBarTheme(
          backgroundColor: dark ? const Color(0xFF111018) : AppConstants.canvas,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          titleTextStyle: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface)),
      cardTheme: CardThemeData(
          color: scheme.surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                  color: dark ? Colors.white10 : const Color(0xFFE9EDF5)))),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: dark ? const Color(0xFF24222F) : Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                  color: dark ? Colors.white12 : const Color(0xFFE3E8F0))),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                  color: dark ? Colors.white12 : const Color(0xFFE3E8F0))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                  color: dark ? const Color(0xFFD6B36A) : AppConstants.primary,
                  width: 1.5))),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor:
                  dark ? const Color(0xFFD6B36A) : AppConstants.primary,
              foregroundColor: dark ? const Color(0xFF14151B) : Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
      snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    );
  }
}
