import 'package:flutter/material.dart';

import '../brand.dart';

/// Tokens from the Accentrix PMS UI build instructions v1.2. The names say
/// emerald and mint; for N2N they are black, dark gold and yellow.
abstract final class AppColors {
  static const sidebar = isN2n ? Color(0xFF11100E) : Color(0xFF091714);
  static const canvas = isN2n ? Color(0xFFF6F5F2) : Color(0xFFF3F7F5);
  static const glass = Color(0xD6FFFFFF);
  static const text = isN2n ? Color(0xFF171614) : Color(0xFF0F1F1B);
  static const textSecondary = isN2n ? Color(0xFF5D594F) : Color(0xFF526660);
  static const onDark = isN2n ? Color(0xFFFBFAF6) : Color(0xFFF4FBF8);
  static const onDarkMuted = isN2n ? Color(0xA6ECE7D9) : Color(0xA6D4E8E0);
  static const emerald = isN2n ? Color(0xFF1F1D19) : Color(0xFF00875A);
  static const emeraldDark = isN2n ? Color(0xFF6B4E00) : Color(0xFF006E49);
  static const mint = isN2n ? Color(0xFFFFC20E) : Color(0xFF6EE7B7);
  static const amber = isN2n ? Color(0xFFC2410C) : Color(0xFFD97706);
  static const amberText = isN2n ? Color(0xFF9A3412) : Color(0xFF9A4F04);
  static const slate = isN2n ? Color(0xFF6E6A60) : Color(0xFF64748B);
  static const mintSoft = isN2n ? Color(0x2EFFC20E) : Color(0x1F10B981);
  static const amberSoft = isN2n ? Color(0x1FEA580C) : Color(0x1FF59E0B);
  static const slateSoft = isN2n ? Color(0x1F6E6A60) : Color(0x1F64748B);
  static const line = isN2n ? Color(0x14171614) : Color(0x120F1F1B);
  static const fieldLine = isN2n ? Color(0x66171614) : Color(0x660F1F1B);
  static const specular = Color(0xEBFFFFFF);
  static const darkLine = Color(0x14FFFFFF);
  static const navLine = isN2n ? Color(0x80FFC20E) : Color(0x736EE7B7);
  static const heroMid = isN2n ? Color(0xFF2B2517) : Color(0xFF0D332A);
  static const glow = isN2n ? Color(0xFFFFC20E) : Color(0xFF34D399);
  static const glowDeep = isN2n ? Color(0xFFFFC20E) : Color(0xFF10B981);
  static const navText = isN2n ? Color(0xFFECE7D9) : Color(0xFFD4E8E0);
  static const bannerText = isN2n ? Color(0xFFCFC8B6) : Color(0xFFB5CCC3);
  static const bannerWarning = isN2n ? Color(0xFFFDBA74) : Color(0xFFFCD34D);
  static const loginSoft = isN2n ? Color(0xD9F3EEDF) : Color(0xD9E6F4EE);
  static const selectedLine = isN2n ? Color(0x99B88A00) : Color(0x6B10B981);
  static const selectedFill = isN2n ? Color(0xE6FFF4CF) : Color(0xE6E3FBF0);
  static const selectedEnd = isN2n ? Color(0xB8FFE9A3) : Color(0xB8D1FAE5);
  static const optionText = isN2n ? Color(0xFF45413A) : Color(0xFF33483F);
  static const slateText = isN2n ? Color(0xFF4F4B42) : Color(0xFF475569);
  static const myMessage = isN2n ? Color(0xFFFFF4CF) : Color(0xFFD3F5E6);
  static const primaryTop = isN2n ? Color(0x9EFFE08A) : Color(0x9EA7F3D0);
  static const primaryEnd = isN2n ? Color(0x99FFC20E) : Color(0x4D10B981);
  static const primaryLine = isN2n ? Color(0x99B88A00) : Color(0x9900875A);
  static const primaryText = isN2n ? Color(0xFF2B2104) : Color(0xFF004D34);
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      isN2n ? Color(0xFF11100E) : Color(0xFF071915),
      heroMid,
      isN2n ? Color(0xFF171511) : Color(0xFF08201B),
    ],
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
      seedColor: isN2n ? AppColors.mint : AppColors.emerald,
      primary: AppColors.emerald,
      surface: AppColors.canvas,
      // Yellow would tint pop-ups salmon and selected chips tan.
      surfaceContainerLow: isN2n ? AppColors.canvas : null,
      secondaryContainer: isN2n ? const Color(0xFFFFE9A3) : null,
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
