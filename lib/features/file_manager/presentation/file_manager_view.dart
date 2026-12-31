import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/models/file_item.dart';
import '../../../core/services/share_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/file_type_badge.dart';
import '../../../core/widgets/marquee_text.dart';
import '../controllers/file_manager_controller.dart';

/// Full offline File Manager supporting folders, search, sort, filters,
/// Saved & Exported library, Recently Worked strip, duplicates, large files,
/// Recycle Bin, multi-select, batch rename & metadata.
class FileManagerView extends StatelessWidget {
  const FileManagerView({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<FileManagerController>();

    return Obx(() {
      final selecting = ctrl.selectedIds.isNotEmpty;
      final files = ctrl.visibleFiles;
      final showFolders = ctrl.filterView.value == FileFilterView.all &&
          ctrl.searchQuery.value.trim().isEmpty;

      return Scaffold(
        appBar: AppBar(
          leading: selecting
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: ctrl.clearSelection,
                )
              : (ctrl.currentFolder.value.isNotEmpty &&
                      ctrl.filterView.value == FileFilterView.all
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: ctrl.navigateUp,
                    )
                  : null),
          title: MarqueeText(
            selecting
                ? '${ctrl.selectedIds.length} selected'
                : (ctrl.filterView.value == FileFilterView.all
                    ? (ctrl.currentFolder.value.isEmpty
                        ? 'nav_files'.tr
                        : ctrl.currentFolder.value.split('/').last)
                    : ctrl.filterView.value.label),
          ),
          actions: selecting
              ? [
                  IconButton(
                    tooltip: 'Batch Rename',
                    icon: const Icon(Icons.drive_file_rename_outline_rounded),
                    onPressed: () => _showBatchRenameDialog(context, ctrl),
                  ),
                  IconButton(
                    tooltip: 'Move to Recycle Bin',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: ctrl.moveSelectedToTrash,
                  ),
                ]
              : [
                  if (ctrl.filterView.value == FileFilterView.trash &&
                      ctrl.trashedFiles.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _confirmEmptyTrash(context, ctrl),
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: const Text('Empty'),
                    ),
                  IconButton(
                    tooltip: 'New Folder',
                    icon: const Icon(Icons.create_new_folder_outlined),
                    onPressed: () => _showCreateFolderDialog(context, ctrl),
                  ),
                  IconButton(
                    tooltip: ctrl.isGridView.value ? 'List view' : 'Grid view',
                    icon: Icon(
                      ctrl.isGridView.value
                          ? Icons.view_list_rounded
                          : Icons.grid_view_rounded,
                    ),
                    onPressed: () => ctrl.isGridView.toggle(),
                  ),
                  PopupMenuButton<FileSortField>(
                    tooltip: 'Sort',
                    icon: const Icon(Icons.sort_rounded),
                    onSelected: (field) {
                      if (ctrl.sortField.value == field) {
                        ctrl.sortAscending.toggle();
                      } else {
                        ctrl.sortField.value = field;
                        ctrl.sortAscending.value = field == FileSortField.name;
                      }
                    },
                    itemBuilder: (_) => FileSortField.values
                        .map(
                          (f) => PopupMenuItem(
                            value: f,
                            child: Row(
                              children: [
                                Icon(
                                  ctrl.sortField.value == f
                                      ? (ctrl.sortAscending.value
                                          ? Icons.arrow_upward_rounded
                                          : Icons.arrow_downward_rounded)
                                      : Icons.circle_outlined,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Text('Sort by ${f.label}'),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: ctrl.importFiles,
          icon: const Icon(Icons.upload_file_rounded),
          label: Text('import_file'.tr),
        ),
        body: Column(
          children: [
            // Search box
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Search files, extensions, or tags...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  suffixIcon: ctrl.searchQuery.value.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => ctrl.searchQuery.value = '',
                        )
                      : null,
                ),
                onChanged: (v) => ctrl.searchQuery.value = v,
              ),
            ),

            // Filter chips
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: FileFilterView.values.map((view) {
                  final count = switch (view) {
                    FileFilterView.recent => ctrl.recentWorkedFiles.length,
                    FileFilterView.exported => ctrl.savedAndExportedFiles.length,
                    FileFilterView.trash => ctrl.trashedFiles.length,
                    FileFilterView.duplicates => ctrl.duplicateIds.length,
                    FileFilterView.favorites =>
                      ctrl.activeFiles.where((f) => f.isFavorite).length,
                    FileFilterView.pinned => ctrl.pinnedFiles.length,
                    _ => null,
                  };
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(
                        count != null && count > 0
                            ? '${view.label} ($count)'
                            : view.label,
                      ),
                      selected: ctrl.filterView.value == view,
                      onSelected: (_) {
                        ctrl.filterView.value = view;
                        ctrl.selectedIds.clear();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

            // Breadcrumb bar
            if (showFolders && ctrl.currentFolder.value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () => ctrl.openFolder(''),
                      child: const Text(
                        'Workspace',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18),
                    Expanded(
                      child: MarqueeText(
                        ctrl.currentFolder.value.replaceAll('/', ' / '),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (ctrl.isBusy.value) const LinearProgressIndicator(),

            // Content
            Expanded(
              child: files.isEmpty &&
                      (!showFolders || ctrl.subfolders.isEmpty)
                  ? EmptyStateView(
                      icon: ctrl.filterView.value == FileFilterView.trash
                          ? Icons.delete_outline_rounded
                          : Icons.folder_open_rounded,
                      title: 'no_files'.tr,
                      subtitle: ctrl.filterView.value == FileFilterView.trash
                          ? 'Deleted files appear here for safe recovery.'
                          : ctrl.filterView.value == FileFilterView.exported
                              ? 'Files you save or export from any Office360 tool will appear here.'
                              : 'Import documents or generate files using any Office360 tool.',
                      actionLabel: ctrl.filterView.value == FileFilterView.all
                          ? 'import_file'.tr
                          : null,
                      onAction: ctrl.filterView.value == FileFilterView.all
                          ? ctrl.importFiles
                          : null,
                    )
                  : RefreshIndicator(
                      onRefresh: ctrl.refreshFiles,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        children: [
                          if (showFolders &&
                              ctrl.currentFolder.value.isEmpty &&
                              ctrl.recentWorkedFiles.isNotEmpty) ...[
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Recently Worked',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () {
                                    ctrl.filterView.value =
                                        FileFilterView.exported;
                                  },
                                  child: Text(
                                    'Saved & Exported (${ctrl.savedAndExportedFiles.length})',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(
                              height: 92,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount:
                                    ctrl.recentWorkedFiles.take(10).length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (_, i) {
                                  final rf = ctrl.recentWorkedFiles[i];
                                  final folderTag = rf.folder.isEmpty
                                      ? 'Workspace'
                                      : rf.folder.split('/').last;
                                  return SizedBox(
                                    width: 190,
                                    child: Card(
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () => ctrl.openFile(rf),
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  FileTypeBadge(
                                                    extension: rf.extension,
                                                    size: 26,
                                                    iconSize: 14,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: MarqueeText(
                                                      folderTag,
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const Spacer(),
                                              MarqueeText(
                                                rf.name,
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '${Formatters.fileSize(rf.sizeBytes)} • ${Formatters.relativeDate(rf.lastOpenedAt ?? rf.updatedAt)}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (showFolders && ctrl.subfolders.isNotEmpty) ...[
                            ...ctrl.subfolders.map((folderName) {
                              final full = ctrl.currentFolder.value.isEmpty
                                  ? folderName
                                  : '${ctrl.currentFolder.value}/$folderName';
                              final insideCount = ctrl.activeFiles
                                  .where(
                                    (f) =>
                                        f.folder == full ||
                                        f.folder.startsWith('$full/'),
                                  )
                                  .length;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Card(
                                  child: ListTile(
                                    leading: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primaryContainer,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        Icons.folder_rounded,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                    ),
                                    title: MarqueeText(
                                      folderName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text('$insideCount files'),
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                    ),
                                    onTap: () => ctrl.openFolder(full),
                                  ),
                                ),
                              );
                            }),
                            if (files.isNotEmpty) const SizedBox(height: 6),
                          ],
                          if (ctrl.isGridView.value)
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: files.length,
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                mainAxisExtent: 148,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ),
                              itemBuilder: (_, i) =>
                                  _buildGridCard(context, ctrl, files[i]),
                            )
                          else
                            ...files.map(
                              (f) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _buildListCard(context, ctrl, f),
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildListCard(
    BuildContext context,
    FileManagerController ctrl,
    FileItem file,
  ) {
    final selected = ctrl.selectedIds.contains(file.id);
    final isDup = ctrl.duplicateIds.contains(file.id);
    final showFolderOrigin = ctrl.filterView.value != FileFilterView.all ||
        ctrl.searchQuery.value.trim().isNotEmpty;
    final folderPart = showFolderOrigin && file.folder.isNotEmpty
        ? '${file.folder.split('/').last} • '
        : '';
    return Card(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45)
          : null,
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: selected
            ? CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: const Icon(Icons.check_rounded, color: Colors.white),
              )
            : FileTypeBadge(extension: file.extension),
        title: Row(
          children: [
            Expanded(
              child: MarqueeText(
                file.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (file.isPinned)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.push_pin_rounded, size: 14),
              ),
            if (file.isFavorite)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  Icons.star_rounded,
                  size: 15,
                  color: Colors.amber.shade700,
                ),
              ),
          ],
        ),
        subtitle: MarqueeText(
          '$folderPart${Formatters.fileSize(file.sizeBytes)} • ${Formatters.relativeDate(file.lastOpenedAt ?? file.updatedAt)}'
          '${isDup && !file.isTrashed ? ' • Duplicate' : ''}'
          '${file.tags.isNotEmpty ? ' • ${file.tags.join(', ')}' : ''}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: file.isTrashed
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'restore'.tr,
                    icon: const Icon(Icons.restore_from_trash_rounded),
                    onPressed: () => ctrl.restore(file),
                  ),
                  IconButton(
                    tooltip: 'Delete Forever',
                    icon: const Icon(Icons.delete_forever_rounded),
                    onPressed: () => ctrl.deletePermanently(file),
                  ),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Share',
                    icon: const Icon(Icons.share_rounded, size: 19),
                    onPressed: () => ShareService.shareFile(
                      file.path,
                      text: file.name,
                      context: context,
                    ),
                  ),
                  _fileMenu(context, ctrl, file),
                ],
              ),
        onTap: () {
          if (ctrl.selectedIds.isNotEmpty) {
            ctrl.toggleSelection(file.id);
          } else if (!file.isTrashed) {
            ctrl.openFile(file);
          }
        },
        onLongPress: file.isTrashed ? null : () => ctrl.toggleSelection(file.id),
      ),
    );
  }

  Widget _buildGridCard(
    BuildContext context,
    FileManagerController ctrl,
    FileItem file,
  ) {
    final selected = ctrl.selectedIds.contains(file.id);
    final showFolderOrigin = ctrl.filterView.value != FileFilterView.all ||
        ctrl.searchQuery.value.trim().isNotEmpty;
    return Card(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          if (ctrl.selectedIds.isNotEmpty) {
            ctrl.toggleSelection(file.id);
          } else if (!file.isTrashed) {
            ctrl.openFile(file);
          }
        },
        onLongPress: file.isTrashed ? null : () => ctrl.toggleSelection(file.id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FileTypeBadge(extension: file.extension, size: 38, iconSize: 20),
                  const Spacer(),
                  if (!file.isTrashed) _fileMenu(context, ctrl, file),
                ],
              ),
              const Spacer(),
              MarqueeText(
                file.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              MarqueeText(
                '${showFolderOrigin && file.folder.isNotEmpty ? '${file.folder.split('/').last} • ' : ''}${Formatters.fileSize(file.sizeBytes)}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuButton<String> _fileMenu(
    BuildContext context,
    FileManagerController ctrl,
    FileItem file,
  ) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, size: 20),
      onSelected: (action) async {
        switch (action) {
          case 'open':
            await ctrl.openFile(file);
          case 'fav':
            await ctrl.toggleFavorite(file);
          case 'pin':
            await ctrl.togglePin(file);
          case 'rename':
            if (context.mounted) _showRenameDialog(context, ctrl, file);
          case 'duplicate':
            await ctrl.duplicate(file);
          case 'tags':
            if (context.mounted) _showTagsDialog(context, ctrl, file);
          case 'info':
            if (context.mounted) _showMetadataDialog(context, file);
          case 'share':
            await ShareService.shareFile(file.path, text: file.name);
          case 'trash':
            await ctrl.moveToTrash(file);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'open', child: Text('Open')),
        PopupMenuItem(
          value: 'fav',
          child: Text(file.isFavorite ? 'Remove Favorite' : 'Add Favorite'),
        ),
        PopupMenuItem(
          value: 'pin',
          child: Text(file.isPinned ? 'Unpin' : 'Pin to Dashboard'),
        ),
        const PopupMenuItem(value: 'rename', child: Text('Rename')),
        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
        const PopupMenuItem(value: 'tags', child: Text('Edit Tags')),
        const PopupMenuItem(value: 'info', child: Text('File Details')),
        const PopupMenuItem(value: 'share', child: Text('Share')),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'trash',
          child: Text('Move to Recycle Bin', style: TextStyle(color: Colors.red)),
        ),
      ],
    );
  }

  Future<void> _showCreateFolderDialog(
    BuildContext context,
    FileManagerController ctrl,
  ) async {
    final tc = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('new_folder'.tr),
        content: TextField(
          controller: tc,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, tc.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    tc.dispose();
    if (name != null && name.trim().isNotEmpty) {
      await ctrl.createFolder(name);
    }
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    FileManagerController ctrl,
    FileItem file,
  ) async {
    final tc = TextEditingController(text: file.nameWithoutExtension);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('rename'.tr),
        content: TextField(
          controller: tc,
          autofocus: true,
          decoration: InputDecoration(suffixText: '.${file.extension}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, tc.text),
            child: Text('save'.tr),
          ),
        ],
      ),
    );
    tc.dispose();
    if (result != null && result.trim().isNotEmpty) {
      await ctrl.rename(file, result.trim());
    }
  }

  Future<void> _showBatchRenameDialog(
    BuildContext context,
    FileManagerController ctrl,
  ) async {
    final tc = TextEditingController(text: 'Office360_Doc');
    final prefix = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batch Rename'),
        content: TextField(
          controller: tc,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Filename Prefix',
            helperText: 'Files become prefix_01.ext, prefix_02.ext...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, tc.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    tc.dispose();
    if (prefix != null && prefix.trim().isNotEmpty) {
      await ctrl.batchRename(prefix);
    }
  }

  Future<void> _showTagsDialog(
    BuildContext context,
    FileManagerController ctrl,
    FileItem file,
  ) async {
    final tc = TextEditingController(text: file.tags.join(', '));
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Tags'),
        content: TextField(
          controller: tc,
          decoration: const InputDecoration(
            hintText: 'invoice, work, 2026',
            helperText: 'Comma-separated tags',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, tc.text),
            child: Text('save'.tr),
          ),
        ],
      ),
    );
    tc.dispose();
    if (raw != null) {
      final tags = raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      await ctrl.updateTags(file, tags);
    }
  }

  void _showMetadataDialog(BuildContext context, FileItem file) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(file.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _metaRow('Type', '${file.extension.toUpperCase()} (${file.mimeType})'),
            _metaRow('Size', Formatters.fileSize(file.sizeBytes)),
            _metaRow('Folder', file.folder.isEmpty ? 'Workspace Root' : file.folder),
            _metaRow('Created', Formatters.fullDateTime(file.createdAt)),
            _metaRow('Modified', Formatters.fullDateTime(file.updatedAt)),
            if (file.sha256 != null)
              _metaRow(
                'SHA-256',
                '${file.sha256!.substring(0, 16)}…',
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 78,
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
            Expanded(
              child: SelectableText(value, style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      );

  Future<void> _confirmEmptyTrash(
    BuildContext context,
    FileManagerController ctrl,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Empty Recycle Bin?'),
        content: const Text(
          'This will permanently delete all files inside the Recycle Bin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete All'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ctrl.emptyRecycleBin();
    }
  }
}
