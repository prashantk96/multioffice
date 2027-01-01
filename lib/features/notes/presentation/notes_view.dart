import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/note_item.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/storage/local_db_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// Offline Notes & Notepad with color labels, pin-to-top, search, autosave,
/// and TXT/PDF export.
class NotesView extends StatefulWidget {
  const NotesView({super.key});

  @override
  State<NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends State<NotesView> {
  final _db = Get.find<LocalDbService>();
  final _filesCtrl = Get.find<FileManagerController>();
  final _uuid = const Uuid();
  String _query = '';
  List<NoteItem> _notes = [];

  static const _labelColors = [
    0xFF0D9488, // Teal
    0xFF2563EB, // Blue
    0xFF7C3AED, // Purple
    0xFFD97706, // Amber
    0xFFDC2626, // Red
    0xFF16A34A, // Green
  ];

  @override
  void initState() {
    super.initState();
    _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args = Get.arguments;
      if (args is Map && args['create'] == true && mounted) {
        _openEditor(null);
      }
    });
  }

  void _reload() => setState(() => _notes = _db.getAllNotes());

  Future<void> _openEditor(NoteItem? existing) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final bodyCtrl = TextEditingController(text: existing?.content ?? '');
    var colorHex = existing?.colorHex ?? _labelColors.first;
    var category = existing?.category ?? 'General';
    var pinned = existing?.isPinned ?? false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              8,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      existing == null ? 'New Note' : 'Edit Note',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Pin',
                      icon: Icon(
                        pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                      ),
                      onPressed: () => setModalState(() => pinned = !pinned),
                    ),
                  ],
                ),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 8,
                  minLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Write note or checklist...',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: _labelColors
                      .map(
                        (hex) => InkWell(
                          onTap: () => setModalState(() => colorHex = hex),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(hex),
                              shape: BoxShape.circle,
                              border: colorHex == hex
                                  ? Border.all(
                                      color: Theme.of(ctx).colorScheme.onSurface,
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: ['General', 'Work', 'Personal', 'Study', 'Meeting']
                      .map(
                        (c) => ChoiceChip(
                          label: Text(c),
                          selected: category == c,
                          onSelected: (_) => setModalState(() => category = c),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.save_rounded),
                    label: Text('save'.tr),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );

    if (saved == true &&
        (titleCtrl.text.trim().isNotEmpty || bodyCtrl.text.trim().isNotEmpty)) {
      final note = NoteItem(
        id: existing?.id ?? _uuid.v4(),
        title: titleCtrl.text.trim().isEmpty
            ? 'Untitled Note'
            : titleCtrl.text.trim(),
        content: bodyCtrl.text,
        colorHex: colorHex,
        isPinned: pinned,
        category: category,
        updatedAt: DateTime.now(),
      );
      await _db.upsertNote(note);
      _reload();
    }
    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _exportNotePdf(NoteItem note) async {
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export Note PDF',
    );
    if (!allowed || !mounted) return;
    final bytes = await PdfEngine.textToPdf(
      title: note.title,
      body: note.content,
      subtitle: note.category,
    );
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: bytes,
      filename: '${Formatters.sanitizeFilename(note.title)}.pdf',
      folder: 'Notes',
      tags: ['note', 'pdf'],
    );
    Get.snackbar('Exported PDF', saved.name);
  }

  Future<void> _exportNoteTxt(NoteItem note) async {
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export Note TXT',
    );
    if (!allowed || !mounted) return;
    final bytes = Uint8List.fromList(utf8.encode('${note.title}\n\n${note.content}'));
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: bytes,
      filename: '${Formatters.sanitizeFilename(note.title)}.txt',
      folder: 'Notes',
      tags: ['note', 'txt'],
    );
    Get.snackbar('Exported TXT', saved.name);
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = _notes
        .where(
          (n) =>
              q.isEmpty ||
              n.title.toLowerCase().contains(q) ||
              n.content.toLowerCase().contains(q) ||
              n.category.toLowerCase().contains(q),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Notes & Notepad')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Note'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search notes...',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? EmptyStateView(
                    icon: Icons.sticky_note_2_rounded,
                    title: 'No notes yet',
                    subtitle: 'Create offline notes and export them as PDF or TXT.',
                    actionLabel: 'New Note',
                    onAction: () => _openEditor(null),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 92),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final note = filtered[i];
                      final color = Color(note.colorHex);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: ListTile(
                            leading: Container(
                              width: 10,
                              height: 44,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: MarqueeText(
                                    note.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (note.isPinned)
                                  const Icon(Icons.push_pin_rounded, size: 14),
                              ],
                            ),
                            subtitle: Text(
                              '${note.content.replaceAll('\n', ' ')}\n${note.category} • ${Formatters.relativeDate(note.updatedAt)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            isThreeLine: true,
                            onTap: () => _openEditor(note),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) async {
                                if (v == 'pdf') await _exportNotePdf(note);
                                if (v == 'txt') await _exportNoteTxt(note);
                                if (v == 'pin') {
                                  await _db.upsertNote(
                                    note.copyWith(isPinned: !note.isPinned),
                                  );
                                  _reload();
                                }
                                if (v == 'del') {
                                  await _db.deleteNote(note.id);
                                  _reload();
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'pin',
                                  child: Text(note.isPinned ? 'Unpin' : 'Pin'),
                                ),
                                const PopupMenuItem(
                                  value: 'pdf',
                                  child: Text('Export PDF'),
                                ),
                                const PopupMenuItem(
                                  value: 'txt',
                                  child: Text('Export TXT'),
                                ),
                                const PopupMenuItem(
                                  value: 'del',
                                  child: Text(
                                    'Delete',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
        ),
      ),
    );
  }
}
