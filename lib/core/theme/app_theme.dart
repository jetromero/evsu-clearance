import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Central source of brand colors, typography, and component styles.
abstract final class AppTheme {
  // Provisional colors until the official EVSU logo replaces the placeholder.
  static const maroon = Color(0xFF800000);
  static const gold = Color(0xFFC9A227);
  static const background = Color(0xFFFAFAFA);
  static const text = Color(0xFF212121);
  static const _white = Color(0xFFFFFFFF);
  static const radius = 12.0;

  static ThemeData get light {
    // Poppins files are bundled in assets/fonts; no runtime download is needed.
    GoogleFonts.config.allowRuntimeFetching = false;
    final scheme = ColorScheme.fromSeed(seedColor: maroon).copyWith(
      primary: maroon,
      onPrimary: _white,
      secondary: gold,
      onSecondary: text,
      surface: background,
      onSurface: text,
      error: const Color(0xFFB3261E),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
    );
    return base.copyWith(
      textTheme: GoogleFonts.poppinsTextTheme(base.textTheme),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        errorMaxLines: 4,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: maroon,
        foregroundColor: _white,
        centerTitle: false,
        toolbarHeight: 64,
      ),
      cardTheme: CardThemeData(
        color: _white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 56),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          textStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      extensions: const [ClearanceStatusColors()],
    );
  }
}

/// Widgets obtain their status colors from the theme, not hardcoded values.
@immutable
class ClearanceStatusColors extends ThemeExtension<ClearanceStatusColors> {
  const ClearanceStatusColors({
    this.approved = const Color(0xFF216E39),
    this.pending = const Color(0xFF805800),
    this.rejected = const Color(0xFFB3261E),
    this.notReached = const Color(0xFF616161),
  });

  final Color approved;
  final Color pending;
  final Color rejected;
  final Color notReached;

  @override
  ClearanceStatusColors copyWith({
    Color? approved,
    Color? pending,
    Color? rejected,
    Color? notReached,
  }) => ClearanceStatusColors(
    approved: approved ?? this.approved,
    pending: pending ?? this.pending,
    rejected: rejected ?? this.rejected,
    notReached: notReached ?? this.notReached,
  );

  @override
  ClearanceStatusColors lerp(covariant ClearanceStatusColors? other, double t) {
    if (other == null) return this;
    return ClearanceStatusColors(
      approved: Color.lerp(approved, other.approved, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      rejected: Color.lerp(rejected, other.rejected, t)!,
      notReached: Color.lerp(notReached, other.notReached, t)!,
    );
  }
}
