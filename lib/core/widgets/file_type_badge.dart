import 'package:flutter/material.dart';
import '../../app/themes/app_colors.dart';

/// Color-coded rounded icon badge representing a file type.
class FileTypeBadge extends StatelessWidget {
  final String extension;
  final double size;
  final double iconSize;

  const FileTypeBadge({
    super.key,
    required this.extension,
    this.size = 44,
    this.iconSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppColors.forExtension(extension);
    final icon = AppColors.iconForExtension(extension);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(icon, color: color, size: iconSize),
    );
  }
}
