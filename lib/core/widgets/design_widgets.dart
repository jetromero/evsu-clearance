import 'responsive_layout.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'evsu_logo.dart';

class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.child, this.padding});
  final EdgeInsetsGeometry? padding;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding ?? AppTheme.cardPadding,
    decoration: AppTheme.panelDecoration(AppTheme.surfaceCard),
    child: child,
  );
}

class DarkCard extends StatelessWidget {
  const DarkCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: AppTheme.dialogPadding,
    decoration: AppTheme.panelDecoration(AppTheme.surfaceDark, radius: 16),
    child: DefaultTextStyle(style: AppTheme.darkCaption, child: child),
  );
}

class CalloutCard extends StatelessWidget {
  const CalloutCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: AppTheme.dialogPadding,
    decoration: AppTheme.panelDecoration(AppTheme.maroon, radius: 16),
    child: child,
  );
}

class BadgePill extends StatelessWidget {
  const BadgePill({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Chip(
    label: Text(label),
    backgroundColor: AppTheme.surfaceCard,
    shape: const StadiumBorder(),
    side: BorderSide.none,
  );
}

class BadgeMaroon extends StatelessWidget {
  const BadgeMaroon({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: AppTheme.panelDecoration(AppTheme.maroon, radius: 999),
    child: Text(label, style: AppTheme.badgeMaroonText),
  );
}

class StatusIndicator extends StatelessWidget {
  const StatusIndicator({super.key, required this.status, required this.label});
  final String status, label;
  @override
  Widget build(BuildContext context) {
    if (status == 'submitted' || status == 'awaiting_final_confirmation') {
      return BadgeMaroon(label: label);
    }
    final color = AppTheme.requestStatusColor(context, status);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: AppTheme.requestStatusDot(color),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTheme.requestStatusText(AppTheme.statusLabelColor(status)),
        ),
      ],
    );
  }
}

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.name,
    this.radius = 18,
    this.photo,
    this.admin = false,
  });
  final String name;
  final double radius;
  final ImageProvider? photo;
  final bool admin;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: admin ? AppTheme.canvas : AppTheme.surfaceStrong,
    foregroundImage: photo,
    onForegroundImageError: photo == null ? null : (_, _) {},
    child: admin
        ? EvsuLogo(size: radius * 2)
        : Text(
            name
                .trim()
                .split(RegExp(r'\s+'))
                .where((s) => s.isNotEmpty)
                .take(2)
                .map((s) => s.characters.first.toUpperCase())
                .join(),
            style: AppTheme.listRowTitle,
          ),
  );
}

class AppTextButton extends StatelessWidget {
  const AppTextButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.isLink = false,
  });
  final Widget child;
  final VoidCallback? onPressed;
  final bool isLink;
  @override
  Widget build(BuildContext context) => TextButton(
    style: isLink ? AppTheme.inlineLinkButtonStyle : null,
    onPressed: onPressed,
    child: child,
  );
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.maxLength,
    this.hint,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int? maxLength;
  final String? hint;
  @override
  Widget build(BuildContext context) => SizedBox(
    height:
        AppTheme.requestSearchHeight *
        MediaQuery.textScalerOf(context).scale(1),
    child: TextFormField(
      controller: controller,
      maxLength: maxLength,
      onChanged: onChanged,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      textInputAction: TextInputAction.search,
      decoration: AppTheme.requestSearchDecoration(
        context,
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ).copyWith(hintText: hint),
    ),
  );
}

class BottomActionBar extends StatelessWidget {
  final EdgeInsets padding;
  const BottomActionBar({
    super.key,
    required this.child,
    this.padding = AppTheme.screenPadding,
  });
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    decoration: AppTheme.fixedActionBarDecoration,
    padding: padding,
    child: child,
  );
}

class AppBottomSheet extends StatelessWidget {
  const AppBottomSheet({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(top: false, child: child);
}

class AppSnackbar extends SnackBar {
  const AppSnackbar({super.key, required super.content, super.action});
}

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, required this.height, this.width});
  final double height;
  final double? width;
  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
    } else {
      _animation.forward();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (_, _) => Opacity(
      opacity: .65 + _animation.value * .35,
      child: Container(
        height: widget.height,
        width: widget.width,
        decoration: AppTheme.skeletonDecoration(context),
      ),
    ),
  );
}

/// Common sheet entry point; caller content and dismissal behavior are preserved.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
}) {
  if (MediaQuery.sizeOf(context).width >= AppTheme.expandedBreakpoint) {
    return showDialog<T>(
      context: context,
      useRootNavigator: useRootNavigator,
      useSafeArea: useSafeArea,
      barrierDismissible: isDismissible,
      builder: (context) => AppDialogOrPanel(
        child: ConstrainedBox(
          constraints: constraints ?? const BoxConstraints(),
          child: AppBottomSheet(child: builder(context)),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: constraints,
    builder: (context) => AppBottomSheet(child: builder(context)),
  );
}

class AppFocusRing extends StatefulWidget {
  const AppFocusRing({super.key, required this.child});
  final Widget child;
  @override
  State<AppFocusRing> createState() => _AppFocusRingState();
}

class _AppFocusRingState extends State<AppFocusRing> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (value) => setState(() => _focused = value),
    child: DecoratedBox(
      decoration: _focused ? AppTheme.focusRing : const BoxDecoration(),
      child: widget.child,
    ),
  );
}
