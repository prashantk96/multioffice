import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/office_fonts.dart';
import '../../../core/processing/pdf_editor_engine.dart';
import '../../../core/widgets/eager_draw_recognizer.dart';
import '../../../core/widgets/font_picker_sheet.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../../core/widgets/marquee_text.dart';

/// Modal dialogs & sheets powering Office360 PDF Editor Studio.
abstract final class PdfEditorDialogs {
  static const List<int> colorSwatches = [
    0xFF0F172A, // Black/Slate
    0xFF1D4ED8, // Blue
    0xFFDC2626, // Red
    0xFF15803D, // Green
    0xFF7C3AED, // Purple
    0xFFEA580C, // Orange
    0xFFCA8A04, // Gold
    0xFFFFFFFF, // White
  ];

  static const List<int?> bgSwatches = [
    null, // Transparent
    0xFFFFFFFF, // White-out cover
    0xFFFEF08A, // Yellow highlight
    0xFFBBF7D0, // Mint
    0xFFBAE6FD, // Sky
    0xFFFBCFE8, // Pink
  ];

  /// Opens the dialog to create or edit a [PdfTextElement].
  static Future<PdfTextElement?> showTextEditor(
    BuildContext context, {
    PdfTextElement? existing,
  }) {
    return showDialog<PdfTextElement>(
      context: context,
      builder: (_) => _TextEditorDialog(existing: existing),
    );
  }

  /// Opens a quick handwritten signature pad returning a crisp transparent PNG.
  static Future<Uint8List?> showQuickSignaturePad(BuildContext context) {
    final strokes = <List<Offset>>[];
    List<Offset>? current;
    var inkColor = const Color(0xFF1E3A8A);
    var isDrawing = false;

    return showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          scrollable: false,
          title: const Text('Draw Signature'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text('Ink:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    for (final c in const [
                      Color(0xFF1E3A8A),
                      Color(0xFF0F172A),
                      Color(0xFFB91C1C),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          onTap: () => setDlg(() => inkColor = c),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: inkColor == c ? Colors.amber : Colors.black26,
                                width: inkColor == c ? 3 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setDlg(strokes.clear),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('pdf_quick_sig_pad'),
                  height: 160,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDrawing ? const Color(0xFF1E3A8A) : Colors.grey.shade400,
                      width: isDrawing ? 1.8 : 1.0,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        Offset clampPt(Offset p) => Offset(
                              p.dx.clamp(0.0, box.maxWidth),
                              p.dy.clamp(0.0, box.maxHeight),
                            );
                        return RawGestureDetector(
                          behavior: HitTestBehavior.opaque,
                          gestures: {
                            EagerDrawGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                    EagerDrawGestureRecognizer>(
                              () => EagerDrawGestureRecognizer(),
                              (instance) {
                                instance.onStart = (pos) {
                                  setDlg(() {
                                    isDrawing = true;
                                    current = [clampPt(pos)];
                                    strokes.add(current!);
                                  });
                                };
                                instance.onUpdate = (pos) {
                                  setDlg(() {
                                    current?.add(clampPt(pos));
                                  });
                                };
                                instance.onEnd = () {
                                  setDlg(() {
                                    isDrawing = false;
                                    current = null;
                                  });
                                };
                              },
                            ),
                          },
                          child: CustomPaint(
                            painter: _SignaturePadPainter(strokes, inkColor),
                            child: const SizedBox.expand(),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: strokes.isEmpty
                  ? null
                  : () async {
                      final recorder = ui.PictureRecorder();
                      const w = 640.0;
                      const h = 320.0;
                      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));
                      final paint = Paint()
                        ..color = inkColor
                        ..strokeWidth = 6.0
                        ..strokeCap = StrokeCap.round
                        ..strokeJoin = StrokeJoin.round
                        ..style = PaintingStyle.stroke;
                      final dotPaint = Paint()..color = inkColor;
                      for (final stroke in strokes) {
                        if (stroke.isEmpty) continue;
                        if (stroke.length == 1) {
                          canvas.drawCircle(
                            Offset(stroke.first.dx * 2, stroke.first.dy * 2),
                            3.0,
                            dotPaint,
                          );
                          continue;
                        }
                        final path = Path()
                          ..moveTo(stroke.first.dx * 2, stroke.first.dy * 2);
                        for (var i = 1; i < stroke.length; i++) {
                          path.lineTo(stroke[i].dx * 2, stroke[i].dy * 2);
                        }
                        canvas.drawPath(path, paint);
                      }
                      final picture = recorder.endRecording();
                      final image = await picture.toImage(w.toInt(), h.toInt());
                      final data =
                          await image.toByteData(format: ui.ImageByteFormat.png);
                      if (ctx.mounted && data != null) {
                        Navigator.of(ctx).pop(data.buffer.asUint8List());
                      }
                    },
              child: const Text('Insert Signature'),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the Stamp chooser returning a configured [PdfStampElement].
  static Future<PdfStampElement?> showStampPicker(BuildContext context) {
    final customCtrl = TextEditingController(text: 'APPROVED');
    var colorHex = 0xFFDC2626;
    const presets = [
      ('APPROVED', 0xFF15803D),
      ('DRAFT', 0xFF64748B),
      ('CONFIDENTIAL', 0xFFDC2626),
      ('PAID', 0xFF1D4ED8),
      ('COPY', 0xFFEA580C),
      ('URGENT', 0xFFB91C1C),
      ('FINAL', 0xFF7C3AED),
      ('VOID', 0xFF0F172A),
    ];

    return showModalBottomSheet<PdfStampElement>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Add Stamp',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: presets.map((p) {
                    return ActionChip(
                      label: Text(
                        p.$1,
                        style: TextStyle(
                          color: Color(p.$2),
                          fontWeight: FontWeight.w800,
                          fontSize: 11.5,
                        ),
                      ),
                      side: BorderSide(color: Color(p.$2), width: 1.4),
                      onPressed: () => Navigator.of(ctx).pop(
                        PdfStampElement(
                          id: 'st_${DateTime.now().microsecondsSinceEpoch}',
                          x: 0.30,
                          y: 0.25,
                          text: p.$1,
                          colorHex: p.$2,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Custom Stamp Text',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final t = customCtrl.text.trim();
                        if (t.isEmpty) return;
                        Navigator.of(ctx).pop(
                          PdfStampElement(
                            id: 'st_${DateTime.now().microsecondsSinceEpoch}',
                            x: 0.30,
                            y: 0.25,
                            text: t.toUpperCase(),
                            colorHex: colorHex,
                          ),
                        );
                      },
                      child: const Text('Insert'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(customCtrl.dispose);
  }

  /// Opens the dialog to add or edit a sticky note comment.
  static Future<PdfNoteElement?> showNoteEditor(
    BuildContext context, {
    PdfNoteElement? existing,
  }) {
    final ctrl = TextEditingController(text: existing?.text ?? '');
    return showDialog<PdfNoteElement>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Comment Note' : 'Edit Comment Note'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Note Text',
            hintText: 'Write a review note or reminder...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isEmpty) return;
              if (existing != null) {
                existing.text = t;
                Navigator.of(ctx).pop(existing);
              } else {
                Navigator.of(ctx).pop(
                  PdfNoteElement(
                    id: 'n_${DateTime.now().microsecondsSinceEpoch}',
                    x: 0.58,
                    y: 0.14,
                    text: t,
                  ),
                );
              }
            },
            child: Text(existing == null ? 'Add Note' : 'Update'),
          ),
        ],
      ),
    ).whenComplete(ctrl.dispose);
  }

  /// Opens the New Page template & paper-size picker.
  static Future<PdfEditorPage?> showAddPageDialog(BuildContext context) {
    var template = PdfNewPageTemplate.blank;
    var sizePreset = PdfPageSizePreset.a4;

    return showDialog<PdfEditorPage>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add New Page'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Page Style',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: PdfNewPageTemplate.values
                    .map(
                      (t) => ChoiceChip(
                        label: Text(t.label),
                        selected: template == t,
                        onSelected: (_) => setDlg(() => template = t),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 14),
              const Text(
                'Paper Size',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: PdfPageSizePreset.values
                    .map(
                      (s) => ChoiceChip(
                        label: Text(s.label),
                        selected: sizePreset == s,
                        onSelected: (_) => setDlg(() => sizePreset = s),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(
                PdfEditorPage(
                  sourceIndex: -1,
                  template: template,
                  widthPt: sizePreset.widthPt,
                  heightPt: sizePreset.heightPt,
                ),
              ),
              icon: const Icon(Icons.note_add_rounded, size: 18),
              label: const Text('Add Page'),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the Real PDF Text Inspector & Find/Replace sheet.
  static Future<void> showEditTextSheet(
    BuildContext context, {
    required Uint8List? sourceBytes,
    required void Function(Uint8List updatedBytes, int count) onReplaced,
    required VoidCallback onAddReplacementOverlay,
  }) async {
    var currentBytes = sourceBytes;
    var extracted =
        currentBytes != null ? PdfEditorEngine.extractAllText(currentBytes) : '';
    final findCtrl = TextEditingController();
    final repCtrl = TextEditingController();
    String? statusMsg;

    List<String> buildQuickChips(String text) {
      final seen = <String>{};
      final out = <String>[];
      for (final token in text.split(RegExp(r'\s+'))) {
        final cleaned = token.trim();
        if (cleaned.length < 2) continue;
        if (seen.add(cleaned)) out.add(cleaned);
        if (out.length >= 24) break;
      }
      return out;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final chips = buildQuickChips(extracted);
          return FractionallySizedBox(
            heightFactor: 0.82,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  12,
                  18,
                  16 + MediaQuery.of(ctx).viewInsets.bottom,
                ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Edit PDF Text & Extract',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Tap any word below or type Find & Replace to edit standard PDF text streams directly. For scanned pages or subsetted fonts, tap "Add White-Out Overlay" to cover and retype.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: findCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Find text (single word works best)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: repCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Replace with',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: currentBytes == null
                            ? null
                            : () {
                                final res = PdfEditorEngine.replaceTextInPdf(
                                  currentBytes!,
                                  findCtrl.text,
                                  repCtrl.text,
                                );
                                if (res.replacementCount > 0) {
                                  currentBytes = res.bytes;
                                  final nextText =
                                      PdfEditorEngine.extractAllText(res.bytes);
                                  onReplaced(res.bytes, res.replacementCount);
                                  setSheet(() {
                                    extracted = nextText;
                                    statusMsg =
                                        'Replaced ${res.replacementCount} match(es) directly in PDF stream!';
                                  });
                                } else {
                                  setSheet(() {
                                    statusMsg = res.note ?? 'No matches found.';
                                  });
                                }
                              },
                        icon: const Icon(Icons.find_replace_rounded, size: 17),
                        label: const Text('Replace in PDF'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onAddReplacementOverlay();
                        },
                        icon: const Icon(Icons.text_fields_rounded, size: 17),
                        label: const Text('Add White-Out Overlay'),
                      ),
                    ],
                  ),
                  if (statusMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      statusMsg!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: statusMsg!.startsWith('Replaced')
                            ? Colors.green.shade700
                            : Colors.orange.shade800,
                      ),
                    ),
                  ],
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Tap a word to edit:',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: chips.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, i) => ActionChip(
                          label: Text(
                            chips[i],
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            findCtrl.text = chips[i];
                            repCtrl.text = chips[i];
                          },
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        'Extracted Text',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      const Spacer(),
                      if (extracted.isNotEmpty)
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: extracted));
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('Copied extracted text')),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copy All'),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          extracted.isEmpty
                              ? (currentBytes == null
                                  ? 'Open an existing PDF to extract or replace its text.'
                                  : 'No literal ASCII text detected on this PDF (it may be scanned or use subsetted fonts). Try OCR or Add White-Out Overlay.')
                              : extracted,
                          style: const TextStyle(fontSize: 12.5, height: 1.4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              ),
            ),
          );
        },
      ),
    );

    Future<void>.delayed(const Duration(milliseconds: 350), () {
      findCtrl.dispose();
      repCtrl.dispose();
    });
  }

  /// Opens the visual Page Organizer + Global Watermark/Page Numbers sheet.
  static Future<void> showPageManagerSheet(
    BuildContext context, {
    required List<PdfEditorPage> pages,
    required int currentIndex,
    required String watermark,
    required bool addPageNumbers,
    required ValueChanged<int> onSelectPage,
    required VoidCallback onAddPage,
    required ValueChanged<int> onDuplicatePage,
    required ValueChanged<int> onRotatePage,
    required ValueChanged<int> onDeletePage,
    required void Function(int from, int to) onMovePage,
    required void Function(String watermark, bool pageNumbers) onUpdateGlobals,
  }) async {
    final wmCtrl = TextEditingController(text: watermark);
    var pageNums = addPageNumbers;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FractionallySizedBox(
          heightFactor: 0.80,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Manage Pages (${pages.length})',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onAddPage();
                      },
                      icon: const Icon(Icons.note_add_rounded, size: 17),
                      label: const Text('New Page'),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: pages.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final pg = entry.value;
                        final isCurrent = idx == currentIndex;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            onSelectPage(idx);
                            Navigator.of(ctx).pop();
                          },
                          child: Container(
                            width: 162,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? Theme.of(ctx).colorScheme.primaryContainer.withValues(alpha: 0.5)
                                  : Theme.of(ctx).cardTheme.color,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isCurrent
                                    ? Theme.of(ctx).colorScheme.primary
                                    : Theme.of(ctx).colorScheme.outlineVariant,
                                width: isCurrent ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      pg.isNewPage
                                          ? Icons.note_add_outlined
                                          : Icons.description_rounded,
                                      size: 18,
                                      color: pg.isNewPage
                                          ? Theme.of(ctx).colorScheme.primary
                                          : Colors.red,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: MarqueeText(
                                        'Page ${idx + 1}${pg.isNewPage ? ' (${pg.template.label})' : ''}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (pg.elements.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '${pg.elements.length} edit(s) • ${pg.rotationQuarterTurns * 90}°',
                                      style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                                    ),
                                  ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    LabeledToolButton(
                                      icon: Icons.arrow_back_rounded,
                                      label: 'Left',
                                      iconSize: 15,
                                      padding: const EdgeInsets.all(3),
                                      onPressed: idx == 0
                                          ? null
                                          : () {
                                              onMovePage(idx, idx - 1);
                                              setSheet(() {});
                                            },
                                    ),
                                    LabeledToolButton(
                                      icon: Icons.rotate_right_rounded,
                                      label: 'Rotate',
                                      iconSize: 15,
                                      padding: const EdgeInsets.all(3),
                                      onPressed: () {
                                        onRotatePage(idx);
                                        setSheet(() {});
                                      },
                                    ),
                                    LabeledToolButton(
                                      icon: Icons.copy_rounded,
                                      label: 'Copy',
                                      iconSize: 15,
                                      padding: const EdgeInsets.all(3),
                                      onPressed: () {
                                        onDuplicatePage(idx);
                                        setSheet(() {});
                                      },
                                    ),
                                    LabeledToolButton(
                                      icon: Icons.delete_outline_rounded,
                                      label: 'Delete',
                                      iconSize: 15,
                                      padding: const EdgeInsets.all(3),
                                      onPressed: pages.length <= 1
                                          ? null
                                          : () {
                                              onDeletePage(idx);
                                              setSheet(() {});
                                            },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    const Divider(),
                    const Text(
                      'Global Document Overlays',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: wmCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Watermark Text (Optional)',
                        hintText: 'e.g. CONFIDENTIAL, DRAFT, APPROVED',
                        isDense: true,
                      ),
                      onChanged: (v) => onUpdateGlobals(v, pageNums),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Add Page Numbers on Export'),
                      value: pageNums,
                      onChanged: (v) {
                        setSheet(() => pageNums = v);
                        onUpdateGlobals(wmCtrl.text, v);
                      },
                    ),
                  ],
                ),
              ),
            ],
            ),
          ),
        ),
      ),
    );

    wmCtrl.dispose();
  }
}

class _SignaturePadPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  _SignaturePadPainter(this.strokes, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final dotPaint = Paint()..color = color;
    for (final s in strokes) {
      if (s.isEmpty) continue;
      if (s.length == 1) {
        canvas.drawCircle(s.first, 1.5, dotPaint);
        continue;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (var i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx, s[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePadPainter oldDelegate) => true;
}

class _TextEditorDialog extends StatefulWidget {
  final PdfTextElement? existing;
  const _TextEditorDialog({this.existing});

  @override
  State<_TextEditorDialog> createState() => _TextEditorDialogState();
}

class _TextEditorDialogState extends State<_TextEditorDialog> {
  late final TextEditingController _textCtrl;
  late String _fontFamily;
  late double _fontSize;
  late int _colorHex;
  int? _bgColorHex;
  int? _borderColorHex;
  late bool _bold;
  late bool _italic;
  late bool _underline;
  late String _textAlign;

  bool get _isNew => widget.existing == null || widget.existing!.text.isEmpty;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _textCtrl = TextEditingController(text: e?.text ?? '');
    _fontFamily = e?.fontFamily ?? 'Inter';
    _fontSize = e?.fontSize ?? 16.0;
    _colorHex = e?.colorHex ?? 0xFF0F172A;
    _bgColorHex = e?.bgColorHex;
    _borderColorHex = e?.borderColorHex;
    _bold = e?.bold ?? false;
    _italic = e?.italic ?? false;
    _underline = e?.underline ?? false;
    _textAlign = e?.textAlign ?? 'left';
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_isNew ? 'Add Text Box' : 'Edit Text Box'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _textCtrl,
              maxLines: 4,
              minLines: 2,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Text',
                hintText: 'Type text to place on page...',
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FontPickerSheet.show(
                    context,
                    selectedFont: _fontFamily,
                    title: 'PDF Text Font',
                  );
                  if (picked != null && mounted) {
                    setState(() => _fontFamily = picked);
                  }
                },
                icon: const Icon(Icons.font_download_outlined, size: 17),
                label: MarqueeText(
                  _fontFamily,
                  style: TextStyle(
                    fontFamily: OfficeFonts.byLabel(_fontFamily).flutterFamily,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                IconButton.filledTonal(
                  isSelected: _bold,
                  tooltip: 'Bold',
                  onPressed: () => setState(() => _bold = !_bold),
                  icon: const Icon(Icons.format_bold_rounded, size: 19),
                ),
                IconButton.filledTonal(
                  isSelected: _italic,
                  tooltip: 'Italic',
                  onPressed: () => setState(() => _italic = !_italic),
                  icon: const Icon(Icons.format_italic_rounded, size: 19),
                ),
                IconButton.filledTonal(
                  isSelected: _underline,
                  tooltip: 'Underline',
                  onPressed: () => setState(() => _underline = !_underline),
                  icon: const Icon(Icons.format_underlined_rounded, size: 19),
                ),
                IconButton.filledTonal(
                  isSelected: _textAlign == 'left',
                  tooltip: 'Align Left',
                  onPressed: () => setState(() => _textAlign = 'left'),
                  icon: const Icon(Icons.format_align_left_rounded, size: 19),
                ),
                IconButton.filledTonal(
                  isSelected: _textAlign == 'center',
                  tooltip: 'Align Center',
                  onPressed: () => setState(() => _textAlign = 'center'),
                  icon: const Icon(Icons.format_align_center_rounded, size: 19),
                ),
                IconButton.filledTonal(
                  isSelected: _textAlign == 'right',
                  tooltip: 'Align Right',
                  onPressed: () => setState(() => _textAlign = 'right'),
                  icon: const Icon(Icons.format_align_right_rounded, size: 19),
                ),
                FilterChip(
                  label: const Text('Border', style: TextStyle(fontSize: 11.5)),
                  selected: _borderColorHex != null,
                  onSelected: (v) => setState(
                    () => _borderColorHex = v ? _colorHex : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Font Size: ${_fontSize.round()} pt',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Slider(
              value: _fontSize,
              min: 8,
              max: 48,
              divisions: 40,
              onChanged: (v) => setState(() => _fontSize = v),
            ),
            const Text(
              'Text Color',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: PdfEditorDialogs.colorSwatches
                  .map(
                    (c) => InkWell(
                      onTap: () => setState(() {
                        _colorHex = c;
                        if (_borderColorHex != null) _borderColorHex = c;
                      }),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _colorHex == c ? scheme.primary : Colors.black26,
                            width: _colorHex == c ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 10),
            const Text(
              'Background (Use White to cover old text)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: PdfEditorDialogs.bgSwatches
                  .map(
                    (c) => InkWell(
                      onTap: () => setState(() => _bgColorHex = c),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c == null ? Colors.transparent : Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _bgColorHex == c ? scheme.primary : Colors.black26,
                            width: _bgColorHex == c ? 3 : 1,
                          ),
                        ),
                        child: c == null
                            ? const Icon(Icons.block_rounded, size: 15, color: Colors.grey)
                            : null,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final t = _textCtrl.text.trim();
            if (t.isEmpty) return;
            final existing = widget.existing;
            if (existing != null) {
              existing
                ..text = t
                ..fontFamily = _fontFamily
                ..fontSize = _fontSize
                ..colorHex = _colorHex
                ..bgColorHex = _bgColorHex
                ..borderColorHex = _borderColorHex
                ..bold = _bold
                ..italic = _italic
                ..underline = _underline
                ..textAlign = _textAlign;
              Navigator.of(context).pop(existing);
            } else {
              Navigator.of(context).pop(
                PdfTextElement(
                  id: 't_${DateTime.now().microsecondsSinceEpoch}',
                  x: 0.12,
                  y: 0.16,
                  w: 0.56,
                  h: 0.09,
                  text: t,
                  fontFamily: _fontFamily,
                  fontSize: _fontSize,
                  colorHex: _colorHex,
                  bgColorHex: _bgColorHex,
                  borderColorHex: _borderColorHex,
                  bold: _bold,
                  italic: _italic,
                  underline: _underline,
                  textAlign: _textAlign,
                ),
              );
            }
          },
          child: Text(_isNew ? 'Add to Page' : 'Update'),
        ),
      ],
    );
  }
}

