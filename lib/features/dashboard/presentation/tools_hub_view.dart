import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/constants/tool_catalog.dart';
import '../../../core/models/tool_item.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/suite_highlight_strip.dart';
import '../../settings/controllers/settings_controller.dart';

/// Full categorized catalog of all executable Office360 tools with search
/// and favorite pinning.
class ToolsHubView extends StatefulWidget {
  const ToolsHubView({super.key});

  @override
  State<ToolsHubView> createState() => _ToolsHubViewState();
}

class _ToolsHubViewState extends State<ToolsHubView> {
  String _query = '';
  ToolCategory? _selectedCategory;

  static String? _suiteTagFor(ToolItem tool) {
    if (tool.id == 'word_editor') return 'WORD';
    if (tool.id == 'spreadsheet_editor') return 'EXCEL';
    if (tool.id == 'pdf_reader' || tool.id == 'pdf_editor') return 'PDF';
    if (tool.category == ToolCategory.pdf) return 'PDF';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();

    return Scaffold(
      appBar: AppBar(
        title: Text('nav_tools'.tr),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(62),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Filter tools (merge, scan, compress, QR, EMI)...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() => _query = ''),
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
      ),
      body: Obx(() {
        final favs = settings.favoriteToolIds.toSet();
        final categories = _selectedCategory == null
            ? ToolCategory.values
            : [_selectedCategory!];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            if (_query.trim().isEmpty && _selectedCategory == null) ...[
              const SuiteHighlightStrip(heading: 'Featured Suite'),
              const SizedBox(height: 16),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    label: const Text('All'),
                    selected: _selectedCategory == null,
                    onSelected: (_) => setState(() => _selectedCategory = null),
                  ),
                  const SizedBox(width: 8),
                  ...ToolCategory.values.map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(c.label),
                        selected: _selectedCategory == c,
                        onSelected: (sel) => setState(
                          () => _selectedCategory = sel ? c : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...categories.map((cat) {
              final tools = ToolCatalog.byCategory(cat)
                  .where((t) => t.matches(_query))
                  .toList();
              if (tools.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: cat.label),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: tools.length,
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 280,
                      mainAxisExtent: 94,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemBuilder: (_, i) {
                      final tool = tools[i];
                      final isFav = favs.contains(tool.id);
                      final suiteTag = _suiteTagFor(tool);
                      final isHighlighted = suiteTag != null;
                      return Card(
                        color: isHighlighted
                            ? tool.color.withValues(alpha: 0.06)
                            : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: isHighlighted
                              ? BorderSide(
                                  color: tool.color.withValues(alpha: 0.42),
                                  width: 1.2,
                                )
                              : BorderSide.none,
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Get.toNamed(
                            tool.route,
                            arguments: tool.arguments,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: isHighlighted
                                        ? tool.color
                                        : tool.color.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    tool.icon,
                                    color: isHighlighted
                                        ? Colors.white
                                        : tool.color,
                                    size: 23,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              tool.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                              ),
                                            ),
                                          ),
                                          if (suiteTag != null) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: tool.color
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                suiteTag,
                                                style: TextStyle(
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.4,
                                                  color: tool.color,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tool.subtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: isFav
                                      ? 'Remove favorite'
                                      : 'Add to favorites',
                                  icon: Icon(
                                    isFav
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: isFav ? Colors.amber.shade700 : null,
                                  ),
                                  onPressed: () =>
                                      settings.toggleFavoriteTool(tool.id),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              );
            }),
          ],
        );
      }),
    );
  }
}
