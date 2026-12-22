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

  static const Set<String> _highlightedExts = {
    'doc',
    'docx',
    'rtf',
    'odt',
    'xls',
    'xlsx',
    'csv',
    'tsv',
    'ods',
    'pdf',
  };

  @override
  Widget build(BuildContext context) {
    final ext = extension.toLowerCase().replaceAll('.', '');
    final color = AppColors.forExtension(ext);
    final icon = AppColors.iconForExtension(ext);
    final isCore = _highlightedExts.contains(ext);
    final badgeText = ext.length > 4 ? ext.substring(0, 4).toUpperCase() : ext.toUpperCase();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isCore ? color : color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: isCore
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: isCore && badgeText.isNotEmpty ? size * 0.14 : 0),
            child: Icon(
              icon,
              color: isCore ? Colors.white : color,
              size: isCore ? iconSize * 0.85 : iconSize,
            ),
          ),
          if (isCore && badgeText.isNotEmpty)
            Positioned(
              bottom: size * 0.08,
              child: Text(
                badgeText,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.95),
                  fontSize: (size * 0.17).clamp(7.0, 9.5),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.3,
                  height: 1,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
