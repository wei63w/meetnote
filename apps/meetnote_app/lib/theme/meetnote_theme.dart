import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'meetnote_colors.dart';

abstract final class MeetNoteTheme {
  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: MeetNoteColors.bg,
      colorScheme: ColorScheme.light(
        primary: MeetNoteColors.accent,
        onPrimary: MeetNoteColors.onAccent,
        secondary: MeetNoteColors.accentSoft,
        onSecondary: MeetNoteColors.accentDeep,
        surface: MeetNoteColors.surface,
        onSurface: MeetNoteColors.ink,
        error: MeetNoteColors.danger,
      ),
    );

    final textTheme = base.textTheme
        .copyWith(
          displayLarge: GoogleFonts.outfit(textStyle: base.textTheme.displayLarge),
          displayMedium:
              GoogleFonts.outfit(textStyle: base.textTheme.displayMedium),
          displaySmall: GoogleFonts.outfit(textStyle: base.textTheme.displaySmall),
          headlineLarge:
              GoogleFonts.outfit(textStyle: base.textTheme.headlineLarge),
          headlineMedium:
              GoogleFonts.outfit(textStyle: base.textTheme.headlineMedium),
          headlineSmall:
              GoogleFonts.outfit(textStyle: base.textTheme.headlineSmall),
          titleLarge: GoogleFonts.outfit(textStyle: base.textTheme.titleLarge),
          titleMedium: GoogleFonts.inter(textStyle: base.textTheme.titleMedium),
          titleSmall: GoogleFonts.inter(textStyle: base.textTheme.titleSmall),
          bodyLarge: GoogleFonts.inter(textStyle: base.textTheme.bodyLarge),
          bodyMedium: GoogleFonts.inter(textStyle: base.textTheme.bodyMedium),
          bodySmall: GoogleFonts.inter(textStyle: base.textTheme.bodySmall),
          labelLarge: GoogleFonts.inter(textStyle: base.textTheme.labelLarge),
          labelMedium: GoogleFonts.inter(textStyle: base.textTheme.labelMedium),
          labelSmall: GoogleFonts.inter(textStyle: base.textTheme.labelSmall),
        )
        .apply(
          bodyColor: MeetNoteColors.ink,
          displayColor: MeetNoteColors.ink,
        );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: MeetNoteColors.bg,
        foregroundColor: MeetNoteColors.ink,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: GoogleFonts.outfit(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: MeetNoteColors.ink,
          letterSpacing: -0.3,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MeetNoteColors.surface,
        hintStyle: const TextStyle(color: MeetNoteColors.ink3, fontSize: 15),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: MeetNoteColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: MeetNoteColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              const BorderSide(color: MeetNoteColors.accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: MeetNoteColors.accent,
          foregroundColor: MeetNoteColors.onAccent,
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.02,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: MeetNoteColors.ink,
          minimumSize: const Size.fromHeight(52),
          side: const BorderSide(color: MeetNoteColors.lineStrong),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      dividerColor: MeetNoteColors.line,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: MeetNoteColors.ink,
        contentTextStyle: GoogleFonts.inter(
          color: MeetNoteColors.bg,
          fontSize: 13,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
