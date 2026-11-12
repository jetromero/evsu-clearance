import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// A plain icon with a consistent hit area and an accessible tooltip.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.foregroundColor,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? foregroundColor;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: icon,
    onPressed: onPressed,
    style: AppTheme.plainIconButtonStyle(foreground: foregroundColor),
  );
}

/// The framed control reserved for filters beside compact search fields.
class AppFilterButton extends StatelessWidget {
  const AppFilterButton({
    super.key,
    required this.onPressed,
    this.active = false,
    this.tooltip = 'Filter requests',
  });
  final VoidCallback? onPressed;
  final bool active;
  final String tooltip;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    style: AppTheme.filterButtonStyle,
    icon: Badge(isLabelVisible: active, child: const Icon(Icons.tune)),
  );
}
