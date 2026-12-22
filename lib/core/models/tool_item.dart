import 'package:flutter/material.dart';

/// Category grouping for tools on the Dashboard and Tools Hub.
enum ToolCategory {
  pdf('PDF Tools'),
  scan('Scan & Capture'),
  image('Image Tools'),
  productivity('Productivity'),
  utilities('Utilities'),
  archive('Archives');

  final String label;
  const ToolCategory(this.label);
}

/// Descriptor for an executable tool in Office360.
class ToolItem {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final ToolCategory category;
  final String route;
  final Map<String, dynamic>? arguments;
  final List<String> keywords;
  final bool isOffline;

  const ToolItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.category,
    required this.route,
    this.arguments,
    this.keywords = const [],
    this.isOffline = true,
  });

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        subtitle.toLowerCase().contains(q) ||
        category.label.toLowerCase().contains(q) ||
        keywords.any((k) => k.toLowerCase().contains(q));
  }
}
