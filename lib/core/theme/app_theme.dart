import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Single source of brand colors, typography, shapes, and component styles.
abstract final class AppTheme {
  static const otpGap = 8.0;
  static const otpHeight = 52.0;
  static TextStyle get otpDigit => referenceCode.copyWith(height: 1.0);
  static const otpDecoration = InputDecoration(
    isDense: true,
    contentPadding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(height: otpHeight),
    counterText: '',
  );
  static const setupCardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
    side: BorderSide(color: hairlineSoft),
  );
  static TextStyle get railBrand => _ui(
    15,
    weight: FontWeight.w500,
    color: text,
  ).copyWith(decoration: TextDecoration.none);
  static const railCountDot = BoxDecoration(
    color: maroon,
    shape: BoxShape.circle,
  );
  static const railItemRadius = BorderRadius.all(Radius.circular(8));
  static TextStyle get railLabel => listRowTitle.copyWith(color: text);
  static const sidePanelDecoration = BoxDecoration(
    color: canvas,
    border: Border(right: BorderSide(color: hairlineSoft)),
  );
  static const tableRowDecoration = BoxDecoration(
    border: Border(bottom: BorderSide(color: hairlineSoft)),
  );
  static const studentContentMaxWidth = 560.0;
  static const expandedBreakpoint = 840.0;
  static const modalConstraints = BoxConstraints(maxWidth: 480);

  // Provisional maroon until the school confirms its official brand color.
  // DESIGN.md tokens. Legacy aliases below keep existing screens on one theme.
  static ButtonStyle plainIconButtonStyle({Color? foreground}) =>
      IconButton.styleFrom(
        foregroundColor: foreground ?? text,
        disabledForegroundColor: mutedSoft,
        iconSize: 22,
        fixedSize: const Size(44, 44),
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        side: BorderSide.none,
        shape: const CircleBorder(),
        backgroundColor: Colors.transparent,
      ).copyWith(
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? surfaceSoft
              : Colors.transparent,
        ),
      );

  static ButtonStyle get filterButtonStyle => plainIconButtonStyle().copyWith(
    fixedSize: const WidgetStatePropertyAll(Size(40, 40)),
    minimumSize: const WidgetStatePropertyAll(Size(40, 40)),
    iconSize: const WidgetStatePropertyAll(20),
    backgroundColor: const WidgetStatePropertyAll(canvas),
    side: const WidgetStatePropertyAll(BorderSide(color: inputBorderColor)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
  static const summaryRowPadding = EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 12,
  );

  static final qrRadius = BorderRadius.circular(12);
  static const canvas = Color(0xFFFAF9F5);
  static const surfaceSoft = Color(0xFFF5F0E8);
  static const surfaceCard = Color(0xFFEFE9DE);
  static const surfaceStrong = Color(0xFFE8E0D2);
  static const hairlineSoft = Color(0xFFEBE6DF);
  static const inputBorderColor = Color(0xFFD9D1C5);
  static const bodyStrong = Color(0xFF252523);
  static const body = Color(0xFF3D3D3A);
  static const mutedSoft = Color(0xFF8E8B82);
  static const primaryActive = Color(0xFF5E0000);
  static const onPrimary = Color(0xFFFFFFFF);
  static const surfaceDark = Color(0xFF181715);
  static const surfaceDarkElevated = Color(0xFF252320);
  static const onDark = canvas;
  static const onDarkSoft = Color(0xFFA09D96);
  static const successText = Color(0xFF2E7D46);
  static const warningText = Color(0xFF8A6508);
  static const errorTextColor = Color(0xFFA12F2F);
  static const success = Color(0xFF5DB872);
  static const warning = Color(0xFFD4A017);
  static const error = Color(0xFFC64545);
  static TextStyle get navLabel =>
      _ui(12, weight: FontWeight.w500).copyWith(height: 1.2);
  static TextStyle get display => _heading(28);
  static TextStyle get darkTitle => _heading(20).copyWith(color: onDark);
  static TextStyle get darkCaption => _ui(13.5, color: onDarkSoft);
  static TextStyle get darkCode =>
      GoogleFonts.jetBrainsMono(fontSize: 16, color: onDark);
  static TextStyle get calloutTitle => _heading(20).copyWith(color: onPrimary);
  static TextStyle get calloutBody => _ui(13.5, color: onPrimary);
  static ButtonStyle get inlineLinkButtonStyle => TextButton.styleFrom(
    foregroundColor: maroon,
    minimumSize: const Size(48, 48),
    textStyle: _ui(
      13.5,
      weight: FontWeight.w500,
    ).copyWith(decoration: TextDecoration.underline, decorationColor: maroon),
  );
  static BoxDecoration panelDecoration(Color color, {double radius = 12}) =>
      BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius));
  static BoxDecoration get focusRing => BoxDecoration(
    borderRadius: BorderRadius.circular(12),
    boxShadow: [
      BoxShadow(color: maroon.withValues(alpha: .15), spreadRadius: 3),
    ],
  );
  static TextStyle get badgeMaroonText => _ui(
    11,
    weight: FontWeight.w500,
    color: onPrimary,
  ).copyWith(height: 1.2, letterSpacing: 1.2);
  static Color statusLabelColor(String status) => switch (status) {
    'completed' => successText,
    'in_progress' => warningText,
    'rejected' => errorTextColor,
    _ => muted,
  };
  static const destructive = Color(0xFFC64545);
  static const dialogPadding = EdgeInsets.all(20);
  static TextStyle get dialogTitle =>
      _ui(17, weight: FontWeight.w500).copyWith(height: 1.35);
  static TextStyle get dialogMessage => _ui(13.5, color: muted);
  static ButtonStyle get cancelButtonStyle => OutlinedButton.styleFrom(
    backgroundColor: surface,
    side: const BorderSide(color: inputBorderColor),
  );
  static ButtonStyle get destructiveButtonStyle => FilledButton.styleFrom(
    backgroundColor: destructive,
    foregroundColor: onPrimary,
  );

  static const maroon = Color(0xFF800000);
  static const gold = Color(0xFFC9A227);
  static const background = Color(0xFFFAF9F5);
  static const surface = Color(0xFFFAF9F5);
  static const border = Color(0xFFE6DFD8);
  static const text = Color(0xFF141413);
  static const muted = Color(0xFF6C6A64);
  static const _error = Color(0xFFA12F2F);
  static const radius = 12.0;
  static const inputRadius = 12.0;
  static const modalRadius = 20.0;
  static const buttonIconSize = 18.0;
  static const selectRowHeight = 48.0;
  static const fieldHeight = 44.0;
  static const badgeDensity = VisualDensity.compact;
  static const badgeTapTarget = MaterialTapTargetSize.shrinkWrap;
  static const buttonRadius = 12.0;
  static const motion = Duration(milliseconds: 200);
  static const desktopDetailPadding = EdgeInsets.all(24);
  static const screenPadding = EdgeInsets.all(16);
  static const referenceQrSize = 140.0;
  // A clear margin around the QR helps phone cameras recognize its edges.
  static const referenceQrPadding = EdgeInsets.all(16);
  static const cardPadding = EdgeInsets.all(16);
  static const accountAvatarRadius = 16.0;
  static const profileAvatarRadius = 48.0;
  static Color get photoCropMask => surfaceDark.withValues(alpha: .6);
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
  static const requestStatusDotSize = 8.0;
  static TextStyle get requestMetadata =>
      _ui(12.5, color: muted).copyWith(height: 1.25);
  static TextStyle get requestMetadataReference =>
      GoogleFonts.jetBrainsMono(textStyle: requestMetadata);
  static TextStyle requestStatusText(Color color) =>
      _ui(12, color: color).copyWith(height: 1.25);
  static Color requestStatusColor(BuildContext context, String status) {
    final colors = Theme.of(context).extension<ClearanceStatusColors>()!;
    return switch (status) {
      'submitted' || 'awaiting_final_confirmation' => maroon,
      'completed' || 'released' => colors.approved,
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
  static const requestPressTint = surfaceSoft;
  static InputDecoration requestSearchDecoration(
    BuildContext context, {
    Widget? suffixIcon,
  }) => InputDecoration(
    hintText: 'Search name, ID or code',
    counterText: '',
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
  static TextStyle get listRowTitle =>
      _ui(15, weight: FontWeight.w500).copyWith(height: 1.4);
  static TextStyle get listRowSubtitle =>
      _ui(12.5, color: muted).copyWith(height: 1.4);
  static TextStyle get listInitials =>
      _ui(12, weight: FontWeight.w500, color: maroon);
  static TextStyle get destructiveAction =>
      _ui(15, weight: FontWeight.w500, color: destructive);
  static BoxDecoration get fixedActionBarDecoration => const BoxDecoration(
    color: surface,
    border: Border(top: BorderSide(color: border)),
  );

  // Analytics series use muted editorial colors, separate from status colors.
  static const chartColors = [
    Color(0xFF800000),
    Color(0xFFC9A227),
    Color(0xFF6C6A64),
    Color(0xFFE8E0D2),
  ];
  static const chartBarRadius = BorderRadius.vertical(top: Radius.circular(4));
  static TextStyle get chartLabel => _ui(12, color: muted);
  static TextStyle get chartValue => _ui(13, weight: FontWeight.w500);
  static TextStyle get chartTooltip => _ui(13, color: surface);
  static const chartTooltipColor = text;

  static final _cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: const BorderSide(color: border),
  );
  static final _modalShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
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
    fontWeight: FontWeight.w400,
    height: size == 20 ? 1.25 : 1.2,
    color: text,
    letterSpacing: size == 20 ? -0.2 : -0.3,
  );

  static TextStyle _ui(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = body,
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
          onPrimary: onPrimary,
          primaryContainer: const Color(0xFFEFE9DE),
          onPrimaryContainer: maroon,
          secondary: gold,
          onSecondary: text,
          secondaryContainer: const Color(0xFFEFE9DE),
          onSecondaryContainer: text,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: muted,
          surfaceContainerLowest: surface,
          surfaceContainerLow: background,
          surfaceContainer: const Color(0xFFF5F0E8),
          surfaceContainerHigh: const Color(0xFFE8E0D2),
          surfaceContainerHighest: border,
          outline: border,
          outlineVariant: border,
          error: _error,
          onError: onPrimary,
          errorContainer: const Color(0xFFFBECE9),
          onErrorContainer: _error,
          surfaceTint: surface,
        );
    final type = TextTheme(
      displayLarge: _heading(28),
      displayMedium: _heading(28),
      displaySmall: _heading(28),
      headlineLarge: _heading(28),
      headlineMedium: _heading(24),
      headlineSmall: _heading(24),
      titleLarge: _heading(20),
      titleMedium: _ui(16, weight: FontWeight.w500).copyWith(height: 1.3),
      titleSmall: _ui(13, weight: FontWeight.w500, color: muted),
      bodyLarge: _ui(15),
      bodyMedium: _ui(15),
      bodySmall: _ui(13.5, color: muted),
      labelLarge: _ui(15, weight: FontWeight.w500),
      labelMedium: _ui(12.5, weight: FontWeight.w500),
      labelSmall: _ui(11, weight: FontWeight.w500),
    );
    OutlineInputBorder inputBorder(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(inputRadius),
          borderSide: BorderSide(color: color, width: width),
        );
    return ThemeData(
      hoverColor: surfaceSoft,
      focusColor: maroon.withValues(alpha: .15),
      highlightColor: surfaceSoft,
      splashColor: surfaceSoft,
      useMaterial3: true,
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: maroon,
        foregroundColor: onPrimary,
        elevation: 1,
        focusElevation: 1,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
        extendedTextStyle: type.labelLarge,
        iconSize: buttonIconSize,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: surface,
        surfaceTintColor: surface,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(navLabel),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 20,
            color: states.contains(WidgetState.selected) ? maroon : muted,
          ),
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: maroon,
        textColor: onPrimary,
        textStyle: badgeMaroonText,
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
          foregroundColor: onPrimary,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          textStyle: _ui(15, weight: FontWeight.w500).copyWith(height: 1),
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          elevation: 0,
          overlayColor: primaryActive,
          animationDuration: motion,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          backgroundColor: canvas,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          side: const BorderSide(color: inputBorderColor),
          textStyle: _ui(15, weight: FontWeight.w500).copyWith(height: 1),
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          animationDuration: motion,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size(48, 44),
          textStyle: _ui(15, weight: FontWeight.w500).copyWith(height: 1),
          iconSize: buttonIconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: _buttonShape,
          animationDuration: motion,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: plainIconButtonStyle()),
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
        fillColor: canvas,
        border: inputBorder(inputBorderColor),
        enabledBorder: inputBorder(inputBorderColor),
        disabledBorder: inputBorder(inputBorderColor),
        focusedBorder: inputBorder(maroon, width: 1.5),
        errorBorder: inputBorder(_error),
        focusedErrorBorder: inputBorder(_error, width: 1.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
        labelStyle: type.bodyMedium,
        hintStyle: _ui(15, color: mutedSoft),
        helperStyle: type.bodySmall,
        errorStyle: _ui(12, color: _error),
        errorMaxLines: 4,
        helperMaxLines: 4,
        prefixIconColor: muted,
        suffixIconColor: muted,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: background,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        selectedColor: surfaceCard,
        labelStyle: _ui(14, weight: FontWeight.w500, color: muted),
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
        modalElevation: 1,
        showDragHandle: true,
        dragHandleColor: border,
        shape: _sheetShape,
        clipBehavior: Clip.antiAlias,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceDark,
        contentTextStyle: _ui(13.5, color: onDark),
        actionTextColor: surface,
        behavior: SnackBarBehavior.floating,
        shape: _inputShape,
        insetPadding: const EdgeInsets.all(16),
        elevation: 1,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: muted),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? maroon : surface,
        ),
        checkColor: const WidgetStatePropertyAll(onPrimary),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        textColor: text,
        titleTextStyle: type.bodyMedium,
        subtitleTextStyle: type.bodySmall,
        minTileHeight: 52,
        minVerticalPadding: 0,
        tileColor: canvas,
        selectedTileColor: scheme.primaryContainer,
        selectedColor: text,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        shape: const Border(bottom: BorderSide(color: hairlineSoft)),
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
  static TextStyle get requestProgram => _ui(13.5, color: muted);
  static TextStyle get requestTerm => _ui(13, color: muted);
  static TextStyle get timelineTitle => _ui(15, weight: FontWeight.w500);
  static TextStyle timelineStepTitle({required bool unreached}) =>
      _ui(15, weight: FontWeight.w500, color: unreached ? muted : text);
  static TextStyle timelineDetail(Color color) => _ui(
    12.5,
    color: color == const Color(0xFF5DB872)
        ? successText
        : color == const Color(0xFFD4A017)
        ? warningText
        : color == const Color(0xFFC64545)
        ? errorTextColor
        : muted,
  );
  static TextStyle get referenceCode =>
      GoogleFonts.jetBrainsMono(fontSize: 16, height: 1.5, color: text);
  static BoxDecoration get remarksDecoration => BoxDecoration(
    color: const Color(0xFFEFE9DE),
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
      BoxDecoration(color: surfaceCard, borderRadius: BorderRadius.circular(4));
}

@immutable
class ClearanceStatusColors extends ThemeExtension<ClearanceStatusColors> {
  const ClearanceStatusColors({
    this.approved = const Color(0xFF5DB872),
    this.pending = const Color(0xFFD4A017),
    this.rejected = const Color(0xFFC64545),
    this.notReached = const Color(0xFF8E8B82),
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
