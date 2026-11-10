import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Single source of brand colors, typography, shapes, and component styles.
abstract final class AppTheme {
  // Provisional maroon until the school confirms its official brand color.
  static const destructive = Color(0xFFC73E3A);
  static const dialogPadding = EdgeInsets.all(20);
  static TextStyle get dialogTitle => _ui(18, weight: FontWeight.w600);
  static TextStyle get dialogMessage => _ui(14, color: muted);
  static ButtonStyle get cancelButtonStyle => OutlinedButton.styleFrom(
    backgroundColor: surface,
    side: const BorderSide(color: border),
  );
  static ButtonStyle get destructiveButtonStyle => FilledButton.styleFrom(
    backgroundColor: destructive,
    foregroundColor: surface,
  );

  static const maroon = Color(0xFF800000);
  static const gold = Color(0xFFC9A227);
  static const background = Color(0xFFFAF9F5);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE8E6DC);
  static const text = Color(0xFF1F1E1D);
  static const muted = Color(0xFF6B6A65);
  static const _error = Color(0xFFB3261E);
  static const radius = 16.0;
  static const inputRadius = 12.0;
  static const modalRadius = 20.0;
  static const buttonIconSize = 18.0;
  static const selectRowHeight = 48.0;
  static const fieldHeight = 44.0;
  static const badgeDensity = VisualDensity.compact;
  static const badgeTapTarget = MaterialTapTargetSize.shrinkWrap;
  static const buttonRadius = 999.0;
  static const motion = Duration(milliseconds: 200);
  static const screenPadding = EdgeInsets.all(16);
  static const referenceQrSize = 200.0;
  // A clear margin around the QR helps phone cameras recognize its edges.
  static const referenceQrPadding = EdgeInsets.all(16);
  static const cardPadding = EdgeInsets.all(16);
  static const accountAvatarRadius = 16.0;
  static const listAvatarRadius = 18.0;
  static const compactRowHeight = 64.0;
  static const requestRowPadding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 12,
  );
  static const requestHeaderPadding = EdgeInsets.symmetric(horizontal: 16);
  static const requestListPadding = EdgeInsets.symmetric(vertical: 8);
  static const requestRowMinHeight = 60.0;
  static const requestSearchHeight = 40.0;
  static const requestStatusDotSize = 6.0;
  static TextStyle get requestMetadata =>
      _ui(12.5, color: muted).copyWith(height: 1.25);
  static TextStyle get requestMetadataReference =>
      requestMetadata.copyWith(fontFamily: 'monospace');
  static TextStyle requestStatusText(Color color) =>
      _ui(12, color: color).copyWith(height: 1.25);
  static Color requestStatusColor(BuildContext context, String status) {
    final colors = Theme.of(context).extension<ClearanceStatusColors>()!;
    return switch (status) {
      'submitted' || 'awaiting_final_confirmation' => maroon,
      'completed' => colors.approved,
      'rejected' => colors.rejected,
      'in_progress' => colors.pending,
      _ => muted,
    };
  }

  static BoxDecoration requestStatusDot(Color color) =>
      BoxDecoration(color: color, shape: BoxShape.circle);
  static const requestRowDivider = Divider(
    height: 1,
    thickness: 1,
    indent: 16,
    endIndent: 16,
  );
  static Color get requestPressTint => maroon.withValues(alpha: 0.04);
  static InputDecoration requestSearchDecoration(
    BuildContext context, {
    Widget? suffixIcon,
  }) => InputDecoration(
    hintText: 'Search name, ID or code',
    prefixIcon: const Icon(Icons.search),
    suffixIcon: suffixIcon,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    constraints: const BoxConstraints(minHeight: requestSearchHeight),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(inputRadius),
      borderSide: const BorderSide(color: maroon),
    ),
  );
  static LinearGradient requestChipFade({
    required bool left,
    required bool right,
  }) => LinearGradient(
    colors: [
      left ? const Color(0x00FFFFFF) : surface,
      surface,
      surface,
      right ? const Color(0x00FFFFFF) : surface,
    ],
    stops: const [0, 0.06, 0.94, 1],
  );
  static TextStyle get requestRowReference =>
      referenceCode.copyWith(fontSize: 12, height: 1.25);
  static const compactRowVerticalPadding = 4.0;
  static TextStyle get listRowTitle => _ui(15, weight: FontWeight.w500);
  static TextStyle get listRowSubtitle =>
      _ui(12, color: muted).copyWith(height: 1.25);
  static TextStyle get listInitials =>
      _ui(12, weight: FontWeight.w600, color: maroon);
  static TextStyle get destructiveAction =>
      _ui(15, weight: FontWeight.w500, color: destructive);
  static BoxDecoration get fixedActionBarDecoration => const BoxDecoration(
    color: surface,
    border: Border(top: BorderSide(color: border)),
  );

  // Analytics series use muted editorial colors, separate from status colors.
  static const chartColors = [
    Color(0xFF617A83),
    Color(0xFFAB8068),
    Color(0xFF8B87A0),
    Color(0xFF87977C),
  ];
  static const chartBarRadius = BorderRadius.vertical(top: Radius.circular(4));
  static TextStyle get chartLabel => _ui(12, color: muted);
  static TextStyle get chartValue => _ui(13, weight: FontWeight.w600);
  static TextStyle get chartTooltip => _ui(13, color: surface);
  static const chartTooltipColor = text;

  static final _cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: const BorderSide(color: border),
  );
  static final _modalShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(modalRadius),
  );
  static const _sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(modalRadius)),
  );
  static final _inputShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(inputRadius),
  );
  static final _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(buttonRadius),
  );

  static TextStyle _heading(double size) => GoogleFonts.lora(
    fontSize: size,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: text,
    letterSpacing: -0.4,
  );

  static TextStyle _ui(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = text,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: 1.5,
    letterSpacing: 0,
  );

  static ThemeData get light {
    // Inter and Lora are bundled in assets/fonts, including for offline use.
    GoogleFonts.config.allowRuntimeFetching = false;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: maroon,
          brightness: Brightness.light,
        ).copyWith(
          primary: maroon,
          onPrimary: surface,
          primaryContainer: const Color(0xFFF5E9E6),
          onPrimaryContainer: maroon,
          secondary: gold,
          onSecondary: text,
          secondaryContainer: const Color(0xFFF5F0DF),
          onSecondaryContainer: text,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: muted,
          surfaceContainerLowest: surface,
          surfaceContainerLow: background,
          surfaceContainer: const Color(0xFFF2F0E9),
          surfaceContainerHigh: const Color(0xFFEDEBE3),
          surfaceContainerHighest: border,
          outline: border,
          outlineVariant: border,
          error: _error,
          onError: surface,
          errorContainer: const Color(0xFFFBECE9),
          onErrorContainer: _error,
          surfaceTint: surface,
        );
    final type = TextTheme(
      displayLarge: _heading(48),
      displayMedium: _heading(40),
      displaySmall: _heading(36),
      headlineLarge: _heading(32),
      headlineMedium: _heading(24),
      headlineSmall: _heading(24),
      titleLarge: _heading(20),
      titleMedium: _ui(16, weight: FontWeight.w600),
      titleSmall: _ui(13, weight: FontWeight.w500, color: muted),
      bodyLarge: _ui(15),
      bodyMedium: _ui(15),
      bodySmall: _ui(12, color: muted),
      labelLarge: _ui(15, weight: FontWeight.w600),
      labelMedium: _ui(12, weight: FontWeight.w500),
      labelSmall: _ui(11, weight: FontWeight.w500),
    );
    OutlineInputBorder inputBorder(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(inputRadius),
          borderSide: BorderSide(color: color, width: width),
        );
    return ThemeData(
      useMaterial3: true,
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: maroon,
        foregroundColor: surface,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: _buttonShape,
        extendedTextStyle: type.labelLarge,
        iconSize: buttonIconSize,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: surface,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(type.labelMedium),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 20,
            color: states.contains(WidgetState.selected) ? maroon : muted,
          ),
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: maroon,
        textColor: surface,
        textStyle: type.labelSmall,
      ),
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      textTheme: type,
      primaryTextTheme: type,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      iconTheme: const IconThemeData(color: muted, size: 20),
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 24,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: background,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 52,
        titleSpacing: 16,
        titleTextStyle: type.titleMedium,
        iconTheme: const IconThemeData(color: muted, size: 20),
        actionsIconTheme: const IconThemeData(color: muted, size: 20),
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: background,
          systemNavigationBarColor: background,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: _cardShape,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: maroon,
          foregroundColor: surface,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          textStyle: type.labelLarge,
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          elevation: 0,
          animationDuration: motion,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          backgroundColor: const Color(0xFFF0EEE6),
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          side: BorderSide.none,
          textStyle: type.labelLarge,
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          animationDuration: motion,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: maroon,
          minimumSize: const Size(48, 44),
          textStyle: type.labelLarge,
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          animationDuration: motion,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: muted,
          iconSize: 20,
          minimumSize: const Size(48, 48),
          shape: _buttonShape,
          animationDuration: motion,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        isDense: true,
        constraints: const BoxConstraints(minHeight: fieldHeight),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
          maxHeight: fieldHeight,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
        counterStyle: type.bodySmall,
        fillColor: surface,
        border: inputBorder(border),
        enabledBorder: inputBorder(border),
        disabledBorder: inputBorder(border),
        focusedBorder: inputBorder(maroon, width: 1.5),
        errorBorder: inputBorder(_error),
        focusedErrorBorder: inputBorder(_error, width: 1.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
        labelStyle: type.bodyMedium,
        hintStyle: _ui(15, color: muted),
        helperStyle: type.bodySmall,
        errorStyle: _ui(12, color: _error),
        errorMaxLines: 4,
        helperMaxLines: 4,
        prefixIconColor: muted,
        suffixIconColor: muted,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: background,
        side: const BorderSide(color: border),
        shape: _buttonShape,
        labelStyle: type.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        showCheckmark: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: surface,
        elevation: 0,
        shape: _modalShape,
        titleTextStyle: type.headlineSmall,
        contentTextStyle: type.bodyMedium,
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: surface,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: border,
        shape: _sheetShape,
        clipBehavior: Clip.antiAlias,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: text,
        contentTextStyle: _ui(14, color: surface),
        actionTextColor: surface,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: _inputShape,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: muted),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? maroon : surface,
        ),
        checkColor: const WidgetStatePropertyAll(surface),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        textColor: text,
        titleTextStyle: type.bodyMedium,
        subtitleTextStyle: type.bodySmall,
        minTileHeight: 52,
        minVerticalPadding: 0,
        tileColor: const Color(0xFFF0EEE6),
        selectedTileColor: scheme.primaryContainer,
        selectedColor: text,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        shape: _cardShape,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        backgroundColor: surface,
        collapsedBackgroundColor: surface,
        textColor: text,
        collapsedTextColor: text,
        iconColor: muted,
        collapsedIconColor: muted,
        shape: const Border(),
        collapsedShape: const Border(),
        expansionAnimationStyle: const AnimationStyle(duration: motion),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: surface,
        surfaceTintColor: surface,
        shape: _modalShape,
        headerHeadlineStyle: type.headlineMedium,
        headerHelpStyle: type.bodyMedium,
        weekdayStyle: type.bodySmall,
        dayStyle: type.bodyMedium,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: maroon),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: maroon,
        selectionColor: maroon.withValues(alpha: 0.15),
        selectionHandleColor: maroon,
      ),
      tooltipTheme: TooltipThemeData(textStyle: _ui(12, color: surface)),
      extensions: const [ClearanceStatusColors()],
    );
  }

  static BoxDecoration inlineErrorDecoration(BuildContext context) =>
      BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(inputRadius),
      );

  // Compact student status details share the same typography and tonal fills.
  static TextStyle get requestProgram => _ui(14, color: muted);
  static TextStyle get requestTerm => _ui(13, color: muted);
  static TextStyle get timelineTitle => _ui(15, weight: FontWeight.w500);
  static TextStyle timelineStepTitle({required bool unreached}) =>
      _ui(15, weight: FontWeight.w500, color: unreached ? muted : text);
  static TextStyle timelineDetail(Color color) => _ui(13, color: color);
  static TextStyle get referenceCode => const TextStyle(
    fontFamily: 'monospace',
    fontSize: 16,
    height: 1.5,
    color: text,
  );
  static BoxDecoration get remarksDecoration => BoxDecoration(
    color: const Color(0xFFF0EEE6),
    borderRadius: BorderRadius.circular(inputRadius),
  );
  static const remarksPadding = EdgeInsets.all(12);
  static const timelineIconSize = 20.0;
  static const historyEntryPadding = EdgeInsets.symmetric(vertical: 12);
  static const historyDivider = Divider(height: 1, thickness: 1);

  static TextStyle errorText(BuildContext context) => Theme.of(
    context,
  ).textTheme.bodySmall!.copyWith(color: Theme.of(context).colorScheme.error);

  static TextStyle messageText(BuildContext context, {required bool isError}) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        color: isError ? Theme.of(context).colorScheme.error : text,
      );

  static TextStyle statusText(BuildContext context, Color color) =>
      Theme.of(context).textTheme.labelMedium!.copyWith(color: color);

  static Color statusTint(Color color) => color.withValues(alpha: 0.08);

  static BoxDecoration skeletonDecoration(BuildContext context) =>
      BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(4),
      );
}

@immutable
class ClearanceStatusColors extends ThemeExtension<ClearanceStatusColors> {
  const ClearanceStatusColors({
    this.approved = const Color(0xFF216E39),
    this.pending = const Color(0xFF805800),
    this.rejected = const Color(0xFFB3261E),
    this.notReached = const Color(0xFF6B6A65),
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
