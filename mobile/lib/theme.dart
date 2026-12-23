import 'package:flutter/material.dart';

/// Shared spacing steps (base 4), so screens stop writing their own.
abstract final class Gap {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
}

/// Shared corner radii.
abstract final class Radii {
  static const double small = 8;
  static const double tile = 16;
  static const double sheet = 24;
}

/// "Online / available" dot. The colour scheme has no success role.
const onlineColor = Color(0xFF16A34A);

/// MicroJob brand colour (indigo). Everything else derives from it.
const brandSeed = Color(0xFF4F46E5);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: brandSeed, primary: brandSeed);
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tile));
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: const CardThemeData(elevation: 0.5),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide.none),
    ),
    // The sheets' main action: full width and tall, like a ride app's order button.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: buttonShape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: buttonShape),
    ),
  );
}
