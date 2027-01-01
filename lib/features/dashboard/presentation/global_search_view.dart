import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/constants/tool_catalog.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/file_type_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// Unified global search across local files and all Office360 tools.
class GlobalSearchView extends StatefulWidget {
  const GlobalSearchView({super.key});

  @override
  State<GlobalSearchView> createState() => _GlobalSearchViewState();
}

class _GlobalSearchViewState extends State<GlobalSearchView> {
  final _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filesCtrl = Get.find<FileManagerController>();
    final matchingTools = ToolCatalog.search(_query);
    final q = _query.trim().toLowerCase();
    final matchingFiles = filesCtrl.activeFiles
        .where(
          (f) =>
              q.isEmpty ||
              f.name.toLowerCase().contains(q) ||
              f.extension.toLowerCase().contains(q) ||
              f.tags.any((t) => t.toLowerCase().contains(q)),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'search_hint'.tr,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _ctrl.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: matchingTools.isEmpty && matchingFiles.isEmpty
            ? EmptyStateView(
                icon: Icons.search_off_rounded,
                title: 'no_results'.tr,
                subtitle: 'Try searching by tool name (e.g. PDF, QR, EMI) or file extension.',
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (matchingTools.isNotEmpty) ...[
                    SectionHeader(title: 'Tools (${matchingTools.length})'),
                    ...matchingTools.map(
                      (tool) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: tool.color.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(tool.icon, color: tool.color),
                            ),
                            title: Text(
                              tool.title,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(tool.subtitle),
                            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                            onTap: () => Get.toNamed(
                              tool.route,
                              arguments: tool.arguments,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (matchingFiles.isNotEmpty) ...[
                    SectionHeader(title: 'Files (${matchingFiles.length})'),
                    ...matchingFiles.map(
                      (f) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: FileTypeBadge(extension: f.extension),
                            title: MarqueeText(
                              f.name,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '${f.folder.isEmpty ? 'Root' : f.folder} • ${Formatters.fileSize(f.sizeBytes)}',
                            ),
                            onTap: () => filesCtrl.openFile(f),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
