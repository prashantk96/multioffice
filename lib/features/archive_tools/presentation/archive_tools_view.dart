import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/archive_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Safe ZIP / TAR / GZIP tool supporting archive creation, inspection,
/// and extraction guarded against Zip-Slip path traversal and zip bombs.
class ArchiveToolsView extends StatefulWidget {
  const ArchiveToolsView({super.key});

  @override
  State<ArchiveToolsView> createState() => _ArchiveToolsViewState();
}

class _ArchiveToolsViewState extends State<ArchiveToolsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _filesCtrl = Get.find<FileManagerController>();

  // Create ZIP state
  final Map<String, Uint8List> _zipInputs = {};
  final _zipNameCtrl = TextEditingController(text: 'Office360_Archive');

  // Inspect / Extract state
  String? _archiveName;
  Uint8List? _archiveBytes;
  List<ArchiveEntryInfo> _entries = [];
  final Set<String> _selectedEntries = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _tabController.index = 1;
      _loadArchiveFromItem(args['file'] as FileItem);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _zipNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadArchiveFromItem(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      _inspect(item.name, bytes);
    } catch (e) {
      Get.snackbar('Archive Error', e.toString());
    }
  }

  void _inspect(String name, Uint8List bytes) {
    try {
      final list = ArchiveEngine.inspectArchive(bytes, name);
      setState(() {
        _archiveName = name;
        _archiveBytes = bytes;
        _entries = list;
        _selectedEntries
          ..clear()
          ..addAll(list.where((e) => !e.isDirectory).map((e) => e.name));
      });
    } catch (e) {
      Get.snackbar('Cannot Open Archive', e.toString());
    }
  }

  Future<void> _createZip() async {
    if (_zipInputs.isEmpty) {
      Get.snackbar('Create ZIP', 'Add at least one file first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save ZIP Archive',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      final zipBytes = ArchiveEngine.createZip(_zipInputs);
      final name = Formatters.sanitizeFilename(_zipNameCtrl.text);
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: zipBytes,
        filename: name.endsWith('.zip') ? name : '$name.zip',
        folder: 'Archives',
        tags: const ['zip', 'archive'],
      );
      Get.snackbar(
        'ZIP Created',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
    } catch (e) {
      Get.snackbar('ZIP Failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _extractSelected() async {
    if (_archiveBytes == null || _archiveName == null) return;
    if (_selectedEntries.isEmpty) {
      Get.snackbar('Extract', 'Select at least one file inside the archive.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Extract Archive Files',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      final extracted = ArchiveEngine.extractSafe(
        _archiveBytes!,
        _archiveName!,
        selectedEntries: _selectedEntries,
      );
      final folder = 'Extracted/${_archiveName!.split('.').first}';
      for (final entry in extracted.entries) {
        await _filesCtrl.saveGeneratedFile(
          bytes: entry.value,
          filename: entry.key.split('/').last,
          folder: folder,
          tags: const ['extracted'],
        );
      }
      Get.snackbar(
        'Extraction Complete',
        'Safely extracted ${extracted.length} file(s) to $folder.',
      );
    } catch (e) {
      Get.snackbar('Security / Extraction Block', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ZIP & Archives'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.archive_rounded), text: 'Create ZIP'),
            Tab(icon: Icon(Icons.unarchive_rounded), text: 'Inspect & Extract'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [_buildCreateTab(), _buildExtractTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCreateTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _zipNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Archive Name',
            suffixText: '.zip',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: () async {
            final files = await FilePicker.pickFiles(
              dialogTitle: 'Select Files to Compress',
            );
            for (final pf in files) {
              _zipInputs[pf.name] = await pf.readAsBytes();
            }
            setState(() {});
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Files'),
        ),
        const SizedBox(height: 12),
        ..._zipInputs.entries.map(
          (e) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.insert_drive_file_rounded),
                title: Text(e.key),
                subtitle: Text(Formatters.fileSize(e.value.length)),
                trailing: IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _zipInputs.remove(e.key)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _createZip,
          icon: const Icon(Icons.folder_zip_rounded),
          label: Text('Create ZIP (${_zipInputs.length} files)'),
        ),
      ],
    );
  }

  Widget _buildExtractTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.tonalIcon(
          onPressed: () async {
            final pf = await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: const ['zip', 'tar', 'gz', 'tgz'],
              dialogTitle: 'Open Archive',
            );
            if (pf != null) {
              _inspect(pf.name, await pf.readAsBytes());
            }
          },
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('Open ZIP / TAR / GZIP'),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.security_rounded, color: Colors.green),
            title: Text('Zip-Slip & Archive-Bomb Guard Active'),
            subtitle: Text(
              'Blocks ../ path escapes, absolute paths, >5,000 entries, and >100:1 bomb ratios.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_archiveName != null) ...[
          Text(
            '$_archiveName (${_entries.length} entries)',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ..._entries.where((e) => !e.isDirectory).map(
                (entry) => CheckboxListTile(
                  value: _selectedEntries.contains(entry.name),
                  title: Text(entry.name),
                  subtitle: Text(Formatters.fileSize(entry.sizeBytes)),
                  onChanged: (val) => setState(() {
                    if (val == true) {
                      _selectedEntries.add(entry.name);
                    } else {
                      _selectedEntries.remove(entry.name);
                    }
                  }),
                ),
              ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _extractSelected,
            icon: const Icon(Icons.unarchive_rounded),
            label: Text('Extract Selected (${_selectedEntries.length})'),
          ),
        ],
      ],
    );
  }
}
