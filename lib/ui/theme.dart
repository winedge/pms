import 'package:flutter/material.dart';

/// Tokens from the Accentrix PMS UI build instructions v1.2.
abstract final class AppColors {
  static const sidebar = Color(0xFF091714);
  static const canvas = Color(0xFFF3F7F5);
  static const glass = Color(0xD6FFFFFF);
  static const text = Color(0xFF0F1F1B);
  static const textSecondary = Color(0xFF526660);
  static const onDark = Color(0xFFF4FBF8);
  static const onDarkMuted = Color(0xA6D4E8E0);
  static const emerald = Color(0xFF00875A);
  static const emeraldDark = Color(0xFF006E49);
  static const mint = Color(0xFF6EE7B7);
  static const amber = Color(0xFFD97706);
  static const amberText = Color(0xFF9A4F04);
  static const slate = Color(0xFF64748B);
  static const mintSoft = Color(0x1F10B981);
  static const amberSoft = Color(0x1FF59E0B);
  static const slateSoft = Color(0x1F64748B);
  static const line = Color(0x120F1F1B);
  static const fieldLine = Color(0x660F1F1B);
  static const specular = Color(0xEBFFFFFF);
  static const darkLine = Color(0x14FFFFFF);
  static const navLine = Color(0x736EE7B7);
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF071915), Color(0xFF0D332A), Color(0xFF08201B)],
    stops: [0, .55, 1],
  );
}

const cardShadow = [
  BoxShadow(color: Color(0x08091714), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(
    color: Color(0x17091714),
    blurRadius: 28,
    spreadRadius: -10,
    offset: Offset(0, 10),
  ),
];

abstract final class AppText {
  static const eyebrow = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: .88,
    color: AppColors.textSecondary,
  );
  static const greeting = TextStyle(
    fontSize: 30,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: -.75,
  );
  static const title = TextStyle(
    fontSize: 23,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -.5,
  );
  static const heading = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
  static const strong = TextStyle(fontWeight: FontWeight.w600);
  static const small = TextStyle(fontSize: 13, color: AppColors.textSecondary);
}

ThemeData buildTheme() {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  return ThemeData(
    fontFamily: 'Inter',
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.emerald,
      primary: AppColors.emerald,
      surface: AppColors.canvas,
      onSurface: AppColors.text,
      error: const Color(0xFFB42318),
    ),
    scaffoldBackgroundColor: AppColors.canvas,
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: AppColors.text),
      bodyLarge: TextStyle(fontSize: 15, color: AppColors.text),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      enabledBorder: border(AppColors.fieldLine),
      focusedBorder: border(AppColors.emerald, 2),
      errorBorder: border(const Color(0xFFB42318)),
      focusedErrorBorder: border(const Color(0xFFB42318), 2),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.sidebar,
    ),
  );
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
  ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
];

String formatDay(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

String formatTime(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = '${d.minute}'.padLeft(2, '0');
  return '$hour:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
}

String formatDateTime(DateTime d) => '${formatDay(d)}, ${formatTime(d)}';

String formatSize(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
