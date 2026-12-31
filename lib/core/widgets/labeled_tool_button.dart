import 'package:flutter/material.dart';
import 'marquee_text.dart';

/// Compact vertical Icon + visible label button for editor toolbars and AppBars
/// so mobile users can immediately understand every tool without tooltips.
class LabeledToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isSelected;
  final Color? iconColor;
  final double iconSize;
  final EdgeInsetsGeometry padding;

  const LabeledToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isSelected = false,
    this.iconColor,
    this.iconSize = 19,
    this.padding = const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final fg = !enabled
        ? scheme.onSurface.withValues(alpha: 0.35)
        : isSelected
            ? scheme.primary
            : (iconColor ?? scheme.onSurface);
    final labelColor = !enabled
        ? scheme.onSurface.withValues(alpha: 0.35)
        : isSelected
            ? scheme.primary
            : scheme.onSurfaceVariant;

    return Tooltip(
      message: label,
      child: Material(
        color: isSelected
            ? scheme.primaryContainer.withValues(alpha: 0.78)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPressed,
          child: Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: iconSize, color: fg),
                const SizedBox(height: 1.5),
                MarqueeText(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.05,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: labelColor,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
