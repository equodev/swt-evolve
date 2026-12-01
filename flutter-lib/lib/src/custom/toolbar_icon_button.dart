import 'package:flutter/material.dart';

/// A small icon button of the toolbar's optional controls row: an icon with a tooltip and a
/// rounded ink, disabled while [onTap] is null.
class ToolbarIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double iconSize;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;

  const ToolbarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.iconSize,
    required this.padding,
    required this.color,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Padding(
          padding: padding,
          child: Icon(icon, size: iconSize, color: color),
        ),
      ),
    );
  }
}
