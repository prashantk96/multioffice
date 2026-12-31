import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/routes/app_routes.dart';
import '../../../app/themes/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/tool_catalog.dart';
import '../../../core/models/file_item.dart';
import '../../../core/models/tool_item.dart';
import '../../../core/services/share_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/create_action_sheet.dart';
import '../../../core/widgets/file_type_badge.dart';
import '../../../core/widgets/inline_ad_banner.dart';
import '../../../core/widgets/marquee_text.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/suite_highlight_strip.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../settings/controllers/settings_controller.dart';

/// Home Dashboard featuring global search, quick actions, favorite tools,
/// pinned/recent documents, continue editing, storage breakdown, and
/// customizable layout.
class DashboardView extends StatelessWidget {
  final ValueChanged<int> onNavigateToTab;

  const DashboardView({super.key, required this.onNavigateToTab});

  @override
  Widget build(BuildContext context) {
    final files = Get.find<FileManagerController>();
    final settings = Get.find<SettingsController>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          final isGrid = settings.isGridLayout.value;
          final hidden = settings.hiddenSections;
          final favorites = settings.favoriteToolIds
              .map(ToolCatalog.findById)
              .whereType<ToolItem>()
              .toList();
          final pinned = files.pinnedFiles;
          final recentWorked = files.recentWorkedFiles;
          final savedExported = files.savedAndExportedFiles;
          final recentCreated = files.recentCreatedFiles;
          final usedBytes = files.totalUsedBytes;
          final storageRatio = (usedBytes / AppConstants.storageSoftQuotaBytes)
              .clamp(0.0, 1.0);

          return RefreshIndicator(
            onRefresh: files.refreshFiles,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            scheme.primary,
                            scheme.primary.withValues(alpha: 0.72),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.layers_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'app_name'.tr,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                          ),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: AppColors.success,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'offline_badge'.tr,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: isGrid ? 'Switch to List' : 'Switch to Grid',
                      onPressed: settings.toggleDashboardLayout,
                      icon: Icon(
                        isGrid
                            ? Icons.view_agenda_outlined
                            : Icons.grid_view_outlined,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Customize Dashboard',
                      onPressed: () => _showCustomizeSheet(context, settings),
                      icon: const Icon(Icons.tune_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Global Search Bar
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Get.toNamed(AppRoutes.globalSearch),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Theme.of(context).dividerTheme.color ??
                            scheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'search_hint'.tr,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${ToolCatalog.all.length} tools',
                            style: TextStyle(
                              color: scheme.onPrimaryContainer,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Highlighted Core Suite: Word, Excel & PDF
                const SuiteHighlightStrip(heading: 'Core Suite'),
                const SizedBox(height: 20),

                // Quick Actions
                if (!hidden.contains('quick_actions')) ...[
                  SectionHeader(
                    title: 'quick_actions'.tr,
                    actionLabel: 'nav_create'.tr,
                    onAction: () => CreateActionSheet.show(context),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _QuickPill(
                        icon: Icons.document_scanner_rounded,
                        label: 'Scan Doc',
                        color: AppColors.primaryIndigo,
                        onTap: () => Get.toNamed(AppRoutes.documentScanner),
                      ),
                      _QuickPill(
                        icon: Icons.call_merge_rounded,
                        label: 'Merge PDF',
                        color: AppColors.pdfRed,
                        onTap: () => Get.toNamed(
                          AppRoutes.pdfTools,
                          arguments: {'tab': 0},
                        ),
                      ),
                      _QuickPill(
                        icon: Icons.high_quality_rounded,
                        label: 'Compress Image',
                        color: AppColors.imagePurple,
                        onTap: () => Get.toNamed(
                          AppRoutes.imageTools,
                          arguments: {'tab': 1},
                        ),
                      ),
                      _QuickPill(
                        icon: Icons.add_photo_alternate_rounded,
                        label: 'Image → PDF',
                        color: AppColors.presentationOrange,
                        onTap: () => Get.toNamed(
                          AppRoutes.pdfTools,
                          arguments: {'tab': 3},
                        ),
                      ),
                      _QuickPill(
                        icon: Icons.qr_code_2_rounded,
                        label: 'QR Maker',
                        color: AppColors.wordBlue,
                        onTap: () => Get.toNamed(AppRoutes.qrBarcode),
                      ),
                      _QuickPill(
                        icon: Icons.upload_file_rounded,
                        label: 'import_file'.tr,
                        color: AppColors.excelGreen,
                        onTap: files.importFiles,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                // Favorite Tools
                if (!hidden.contains('favorite_tools') &&
                    favorites.isNotEmpty) ...[
                  SectionHeader(
                    title: 'favorite_tools'.tr,
                    actionLabel: 'view_all'.tr,
                    onAction: () => onNavigateToTab(2),
                  ),
                  if (isGrid)
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: favorites.length,
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 250,
                        mainAxisExtent: 104,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemBuilder: (_, i) => _ToolCard(tool: favorites[i]),
                    )
                  else
                    Column(
                      children: favorites
                          .map(
                            (t) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _ToolCard(tool: t, compactList: true),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 20),
                ],

                // Recently Worked / Continue Editing
                if (!hidden.contains('continue_editing') &&
                    recentWorked.isNotEmpty) ...[
                  SectionHeader(
                    title: 'Recently Worked',
                    actionLabel: 'view_all'.tr,
                    onAction: () {
                      files.filterView.value = FileFilterView.recent;
                      onNavigateToTab(1);
                    },
                  ),
                  SizedBox(
                    height: 120,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: recentWorked.take(10).length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, i) => _ContinueCard(
                        file: recentWorked[i],
                        onTap: () => files.openFile(recentWorked[i]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Saved & Exported files across all tools
                if (!hidden.contains('recent_docs') &&
                    savedExported.isNotEmpty) ...[
                  SectionHeader(
                    title: 'Saved & Exported (${savedExported.length})',
                    actionLabel: 'view_all'.tr,
                    onAction: () {
                      files.filterView.value = FileFilterView.exported;
                      onNavigateToTab(1);
                    },
                  ),
                  ...savedExported.take(5).map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _FileTileCard(
                            file: f,
                            showFolder: true,
                            onTap: () => files.openFile(f),
                            onPin: () => files.togglePin(f),
                            onShare: () => ShareService.shareFile(
                              f.path,
                              text: f.name,
                              context: context,
                            ),
                          ),
                        ),
                      ),
                  const SizedBox(height: 16),
                ],

                // Pinned Documents
                if (!hidden.contains('pinned_docs') && pinned.isNotEmpty) ...[
                  SectionHeader(
                    title: 'pinned_docs'.tr,
                    actionLabel: 'view_all'.tr,
                    onAction: () {
                      files.filterView.value = FileFilterView.pinned;
                      onNavigateToTab(1);
                    },
                  ),
                  ...pinned.take(4).map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _FileTileCard(
                            file: f,
                            showFolder: true,
                            onTap: () => files.openFile(f),
                            onPin: () => files.togglePin(f),
                          ),
                        ),
                      ),
                  const SizedBox(height: 16),
                ],

                // Recently Created / Imported List (only if distinct extra items)
                if (!hidden.contains('recent_docs') &&
                    recentCreated.isNotEmpty &&
                    savedExported.isEmpty) ...[
                  SectionHeader(
                    title: 'recent_created'.tr,
                    actionLabel: 'nav_files'.tr,
                    onAction: () {
                      files.filterView.value = FileFilterView.all;
                      onNavigateToTab(1);
                    },
                  ),
                  ...recentCreated.take(5).map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _FileTileCard(
                            file: f,
                            showFolder: true,
                            onTap: () => files.openFile(f),
                            onPin: () => files.togglePin(f),
                          ),
                        ),
                      ),
                  const SizedBox(height: 16),
                ],

                // Storage Usage
                if (!hidden.contains('storage_usage')) ...[
                  SectionHeader(title: 'storage_usage'.tr),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${Formatters.fileSize(usedBytes)} used',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                '${files.activeFiles.length} files stored locally',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: storageRatio < 0.01 && usedBytes > 0
                                  ? 0.015
                                  : storageRatio,
                              minHeight: 10,
                            ),
                          ),
                          if (files.storageByCategory.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              children: files.storageByCategory.entries
                                  .map(
                                    (e) => Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: _catColor(e.key),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${e.key}: ${Formatters.fileSize(e.value)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Categorized Tool Sections
                if (!hidden.contains('categories')) ...[
                  SectionHeader(
                    title: 'all_tools'.tr,
                    actionLabel: 'view_all'.tr,
                    onAction: () => onNavigateToTab(2),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: ToolCategory.values.map((cat) {
                      final count = ToolCatalog.byCategory(cat).length;
                      return ActionChip(
                        avatar: Icon(
                          _categoryIcon(cat),
                          size: 17,
                          color: _categoryColor(cat),
                        ),
                        label: Text('${cat.label} ($count)'),
                        onPressed: () => onNavigateToTab(2),
                      );
                    }).toList(),
                  ),
                ],
                // Reasonable, non-intrusive banner ad at bottom of Home only
                const InlineAdBanner(placement: 'dashboard_bottom'),
              ],
            ),
          );
        }),
      ),
    );
  }

  void _showCustomizeSheet(BuildContext context, SettingsController settings) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Obx(
          () => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'settings_dashboard'.tr,
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              ...AppConstants.dashboardSections.entries.map(
                (entry) => SwitchListTile(
                  title: Text(entry.value),
                  value: !settings.hiddenSections.contains(entry.key),
                  onChanged: (_) => settings.toggleSectionVisibility(entry.key),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _catColor(String key) => switch (key) {
        'PDF' => AppColors.pdfRed,
        'Images' => AppColors.imagePurple,
        'Archives' => AppColors.archiveYellow,
        'Docs & Notes' => AppColors.wordBlue,
        _ => AppColors.defaultSlate,
      };

  IconData _categoryIcon(ToolCategory c) => switch (c) {
        ToolCategory.pdf => Icons.picture_as_pdf_rounded,
        ToolCategory.scan => Icons.document_scanner_rounded,
        ToolCategory.image => Icons.image_rounded,
        ToolCategory.productivity => Icons.sticky_note_2_rounded,
        ToolCategory.utilities => Icons.build_rounded,
        ToolCategory.archive => Icons.folder_zip_rounded,
      };

  Color _categoryColor(ToolCategory c) => switch (c) {
        ToolCategory.pdf => AppColors.pdfRed,
        ToolCategory.scan => AppColors.primaryIndigo,
        ToolCategory.image => AppColors.imagePurple,
        ToolCategory.productivity => AppColors.notesTeal,
        ToolCategory.utilities => AppColors.excelGreen,
        ToolCategory.archive => AppColors.archiveYellow,
      };
}

class _QuickPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  final ToolItem tool;
  final bool compactList;

  const _ToolCard({required this.tool, this.compactList = false});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Get.toNamed(tool.route, arguments: tool.arguments),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: compactList ? 12 : 12,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tool.color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(tool.icon, color: tool.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarqueeText(
                      tool.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    MarqueeText(
                      tool.subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.15,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (compactList)
                const Icon(Icons.chevron_right_rounded, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  final FileItem file;
  final VoidCallback onTap;

  const _ContinueCard({required this.file, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final folderLabel =
        file.folder.isEmpty ? 'Workspace' : file.folder.split('/').last;
    return SizedBox(
      width: 224,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    FileTypeBadge(
                      extension: file.extension,
                      size: 32,
                      iconSize: 17,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: MarqueeText(
                          folderLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      Formatters.fileSize(file.sizeBytes),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                MarqueeText(
                  file.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                Text(
                  Formatters.relativeDate(file.lastOpenedAt ?? file.updatedAt),
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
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

class _FileTileCard extends StatelessWidget {
  final FileItem file;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback? onShare;
  final bool showFolder;

  const _FileTileCard({
    required this.file,
    required this.onTap,
    required this.onPin,
    this.onShare,
    this.showFolder = false,
  });

  @override
  Widget build(BuildContext context) {
    final folderPart = showFolder && file.folder.isNotEmpty
        ? '${file.folder.split('/').last} • '
        : '';
    return Card(
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: FileTypeBadge(extension: file.extension),
        title: MarqueeText(
          file.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: MarqueeText(
          '$folderPart${Formatters.fileSize(file.sizeBytes)} • ${Formatters.relativeDate(file.lastOpenedAt ?? file.updatedAt)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onShare != null)
              IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_rounded, size: 19),
                onPressed: onShare,
              ),
            IconButton(
              tooltip: file.isPinned ? 'Unpin' : 'Pin',
              icon: Icon(
                file.isPinned
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                size: 19,
                color:
                    file.isPinned ? Theme.of(context).colorScheme.primary : null,
              ),
              onPressed: onPin,
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}
