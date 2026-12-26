import 'package:flutter/material.dart';

/// Deep purple on black, with a near-white lavender for highlights.
abstract final class AppColors {
  static const black = Color(0xFF05010D);
  static const deep = Color(0xFF1A0640);
  static const violet = Color(0xFF4B12C8);
  static const primary = Color(0xFF7B3CFF);
  static const accent = Color(0xFFB79CFF);
  static const glow = Color(0xFFEDE4FF);
  static const danger = Color(0xFFFF5C8A);

  /// Background drawn over the translucent window. Lower [opacity] shows more of what is behind.
  static BoxDecoration backdrop({double opacity = 0.62}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        black.withValues(alpha: (opacity + 0.2).clamp(0.0, 1.0)),
        deep.withValues(alpha: opacity),
        violet.withValues(alpha: opacity * 0.55),
      ],
      stops: const [0.0, 0.6, 1.0],
    ),
  );
}

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.dark,
      ).copyWith(
        primary: AppColors.primary,
        secondary: AppColors.accent,
        surface: const Color(0xFF12052B),
        onSurface: AppColors.glow,
        error: AppColors.danger,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    fontFamilyFallback: const ['Hiragino Sans', 'Noto Sans JP'],
    iconTheme: const IconThemeData(color: AppColors.glow),
    dividerColor: AppColors.accent.withValues(alpha: 0.18),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: AppColors.accent.withValues(alpha: 0.2),
      thumbColor: AppColors.glow,
      overlayShape: SliderComponentShape.noOverlay,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.glow
            : AppColors.accent.withValues(alpha: 0.6),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.primary
            : Colors.white.withValues(alpha: 0.08),
      ),
      trackOutlineColor: WidgetStatePropertyAll(
        AppColors.accent.withValues(alpha: 0.35),
      ),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF16073A)),
    popupMenuTheme: const PopupMenuThemeData(color: Color(0xFF1B0A45)),
  );
}

String formatDuration(Duration? d) {
  if (d == null) return '--:--';
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
