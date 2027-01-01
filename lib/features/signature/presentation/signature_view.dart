import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/constants/office_fonts.dart';
import '../../../core/models/file_item.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/eager_draw_recognizer.dart';
import '../../../core/widgets/font_picker_sheet.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// Digital Signature & E-Sign Studio: draw/type/import signatures with
/// background removal, save reusable transparent PNGs, and generate signed
/// attestation PDF pages (clearly distinguishing handwritten e-signatures
/// from certificate-based cryptographic digital signatures).
class SignatureView extends StatefulWidget {
  const SignatureView({super.key});

  @override
  State<SignatureView> createState() => _SignatureViewState();
}

class _SignatureViewState extends State<SignatureView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _filesCtrl = Get.find<FileManagerController>();

  // Draw canvas
  final List<List<Offset>> _strokes = [];
  List<Offset>? _activeStroke;
  bool _isDrawing = false;
  Color _inkColor = const Color(0xFF1E3A8A);
  double _strokeWidth = 3.2;

  // Type / Stamp metadata
  final _nameCtrl = TextEditingController();
  final _roleCtrl = TextEditingController();
  String _typedFont = 'Dancing Script';
  bool _includeDate = true;

  // Imported image
  Uint8List? _importedPng;
  double _bgThreshold = 205;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameCtrl.dispose();
    _roleCtrl.dispose();
    super.dispose();
  }

  Future<Uint8List> _renderCanvasPng() async {
    const width = 900.0;
    const height = 320.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));
    final paint = Paint()
      ..color = _inkColor
      ..strokeWidth = _strokeWidth * 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final dotPaint = Paint()..color = _inkColor;

    for (final stroke in _strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(
          Offset(stroke.first.dx * 2, stroke.first.dy * 2),
          _strokeWidth * 1.1,
          dotPaint,
        );
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx * 2, stroke.first.dy * 2);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx * 2, stroke[i].dy * 2);
      }
      canvas.drawPath(path, paint);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _renderTypedPng() async {
    const width = 900.0;
    const height = 260.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

    final tp = TextPainter(
      text: TextSpan(
        text: _nameCtrl.text.trim().isEmpty ? 'Signature' : _nameCtrl.text.trim(),
        style: TextStyle(
          fontFamily: OfficeFonts.byLabel(_typedFont).flutterFamily,
          color: _inkColor,
          fontSize: 78,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: width - 40);
    tp.paint(canvas, Offset(20, (height - tp.height) / 2 - 10));

    canvas.drawLine(
      const Offset(20, 200),
      Offset(width - 20, 200),
      Paint()
        ..color = _inkColor.withValues(alpha: 0.35)
        ..strokeWidth = 2,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<Uint8List?> _currentSignaturePng() async {
    if (_tabController.index == 0) {
      if (_strokes.isEmpty) {
        Get.snackbar('Empty Signature', 'Draw your signature first.');
        return null;
      }
      return _renderCanvasPng();
    } else if (_tabController.index == 1) {
      if (_nameCtrl.text.trim().isEmpty) {
        Get.snackbar('Empty Name', 'Type your name first.');
        return null;
      }
      return _renderTypedPng();
    } else {
      if (_importedPng == null) {
        Get.snackbar('No Image', 'Import a signature image first.');
        return null;
      }
      return _importedPng;
    }
  }

  Future<void> _importAndCleanSignature() async {
    final pf = await FilePicker.pickFile(
      type: FileType.image,
      dialogTitle: 'Import Signature Image',
    );
    if (pf == null) return;
    setState(() => _busy = true);
    try {
      final raw = await pf.readAsBytes();
      final cleaned = _removeWhiteBackground(raw, _bgThreshold.round());
      setState(() => _importedPng = cleaned);
    } catch (e) {
      Get.snackbar('Image Error', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Replaces light paper pixels with full alpha transparency for clean overlays.
  Uint8List _removeWhiteBackground(Uint8List rawBytes, int threshold) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) throw Exception('Unsupported image format');
    final rgba = decoded.convert(numChannels: 4);
    for (final p in rgba) {
      final luma = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b);
      if (luma >= threshold) {
        p.a = 0;
      } else {
        p.r = _inkColor.r * 255;
        p.g = _inkColor.g * 255;
        p.b = _inkColor.b * 255;
      }
    }
    return img.encodePng(rgba);
  }

  Future<void> _savePng() async {
    final png = await _currentSignaturePng();
    if (png == null || !mounted) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Signature PNG',
    );
    if (!allowed || !mounted) return;
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: png,
      filename: 'Signature_${DateTime.now().millisecondsSinceEpoch}.png',
      folder: 'Signatures',
      tags: const ['signature', 'png'],
    );
    Get.snackbar(
      'Signature Saved',
      '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
    );
  }

  Future<void> _exportSignedPdfSheet() async {
    final png = await _currentSignaturePng();
    if (png == null || !mounted) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export Signed PDF',
    );
    if (!allowed || !mounted) return;
    final doc = pw.Document(title: 'Electronic Signature Sheet', creator: 'Office360');
    final dateStr = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(44),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'Electronic Signature Record',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'Note: This is a handwritten/typed electronic signature image, not a certificate-based cryptographic digital signature (PKI/DSC).',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 30),
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Image(pw.MemoryImage(png), height: 90, fit: pw.BoxFit.contain),
                  pw.SizedBox(height: 8),
                  pw.Divider(color: PdfColors.grey400),
                  if (_nameCtrl.text.trim().isNotEmpty)
                    pw.Text(
                      'Signed by: ${_nameCtrl.text.trim()}',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                  if (_roleCtrl.text.trim().isNotEmpty)
                    pw.Text('Title / Role: ${_roleCtrl.text.trim()}'),
                  if (_includeDate) pw.Text('Date: $dateStr'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final bytes = await doc.save();
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: bytes,
      filename: 'Signed_Record_${DateTime.now().millisecondsSinceEpoch}.pdf',
      folder: 'Signatures',
      tags: const ['signature', 'pdf'],
    );
    Get.snackbar('Signed PDF Saved', saved.name);
  }

  @override
  Widget build(BuildContext context) {
    final savedSigs = _filesCtrl.activeFiles
        .where((f) => f.folder == 'Signatures' && f.isImage)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Signature & E-Sign'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.draw_rounded), text: 'Draw'),
            Tab(icon: Icon(Icons.title_rounded), text: 'Type'),
            Tab(icon: Icon(Icons.image_rounded), text: 'Import'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Colors.amber.withValues(alpha: 0.14),
            child: const Text(
              'Creates reusable handwritten/typed electronic signatures (transparent PNG). Separate from PKI/certificate-based digital signatures.',
              style: TextStyle(fontSize: 11.5),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildDrawTab(),
                _buildTypeTab(),
                _buildImportTab(),
              ],
            ),
          ),
          if (savedSigs.isNotEmpty)
            SizedBox(
              height: 60,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: savedSigs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _SavedSigChip(file: savedSigs[i]),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _savePng,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: const Text('Save Transparent PNG'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _exportSignedPdfSheet,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('Export Signed PDF'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawTab() {
    final inks = [
      const Color(0xFF1E3A8A),
      Colors.black,
      const Color(0xFFB91C1C),
      const Color(0xFF047857),
    ];

    return ListView(
      physics: _isDrawing
          ? const NeverScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          key: const ValueKey('signature_draw_pad'),
          height: 180,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isDrawing
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey.shade400,
              width: _isDrawing ? 1.8 : 1.0,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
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
                        instance
                          ..onStart = (pos) {
                            setState(() {
                              _isDrawing = true;
                              _activeStroke = [clampPt(pos)];
                              _strokes.add(_activeStroke!);
                            });
                          }
                          ..onUpdate = (pos) {
                            setState(() => _activeStroke?.add(clampPt(pos)));
                          }
                          ..onEnd = () {
                            setState(() {
                              _isDrawing = false;
                              _activeStroke = null;
                            });
                          };
                      },
                    ),
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_strokes.isEmpty)
                        IgnorePointer(
                          child: Center(
                            child: Text(
                              'Sign here',
                              style: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      CustomPaint(
                        painter: _SigCanvasPainter(
                          strokes: _strokes,
                          color: _inkColor,
                          strokeWidth: _strokeWidth,
                        ),
                        size: Size.infinite,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            ...inks.map(
              (c) => Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _inkColor = c),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: _inkColor == c
                          ? Border.all(color: Colors.amber, width: 3)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 34),
              ),
              onPressed: _strokes.isEmpty
                  ? null
                  : () => setState(() => _strokes.removeLast()),
              icon: const Icon(Icons.undo_rounded, size: 17),
              label: const Text('Undo', style: TextStyle(fontSize: 12.5)),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 34),
              ),
              onPressed: _strokes.isEmpty
                  ? null
                  : () => setState(() => _strokes.clear()),
              icon: const Icon(Icons.clear_rounded, size: 17),
              label: const Text('Clear', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        Slider(
          value: _strokeWidth,
          min: 1.5,
          max: 6.5,
          onChanged: (v) => setState(() => _strokeWidth = v),
        ),
        _metadataFields(),
      ],
    );
  }

  Widget _buildTypeTab() {
    final fontSpec = OfficeFonts.byLabel(_typedFont);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _metadataFields(),
        const SizedBox(height: 14),
        const Text(
          'Signature Font Style',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...OfficeFonts.signatureFonts.map(
              (f) => ChoiceChip(
                label: Text(
                  f.label,
                  style: TextStyle(fontFamily: f.flutterFamily, fontSize: 14),
                ),
                selected: _typedFont == f.label,
                onSelected: (_) => setState(() => _typedFont = f.label),
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.font_download_outlined, size: 16),
              label: const Text('More Fonts'),
              onPressed: () async {
                final picked = await FontPickerSheet.show(
                  context,
                  selectedFont: _typedFont,
                  title: 'Signature Font',
                );
                if (picked != null) setState(() => _typedFont = picked);
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          height: 136,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade400),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _nameCtrl.text.trim().isEmpty
                  ? 'Your Signature'
                  : _nameCtrl.text.trim(),
              style: TextStyle(
                fontFamily: fontSpec.flutterFamily,
                color: _inkColor,
                fontSize: 44,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildImportTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.tonalIcon(
          onPressed: _importAndCleanSignature,
          icon: const Icon(Icons.upload_rounded),
          label: const Text('Import Photo & Remove Background'),
        ),
        const SizedBox(height: 10),
        Text(
          'Background Threshold: ${_bgThreshold.round()}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Slider(
          value: _bgThreshold,
          min: 110,
          max: 245,
          onChanged: (v) => setState(() => _bgThreshold = v),
        ),
        if (_importedPng != null)
          Container(
            height: 150,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Image.memory(_importedPng!, fit: BoxFit.contain),
          ),
        const SizedBox(height: 12),
        _metadataFields(),
      ],
    );
  }

  Widget _metadataFields() => Column(
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Signer Name / Initials'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _roleCtrl,
            decoration: const InputDecoration(labelText: 'Role / Designation (optional)'),
          ),
          SwitchListTile(
            title: const Text('Include Date Stamp'),
            value: _includeDate,
            onChanged: (v) => setState(() => _includeDate = v),
          ),
        ],
      );
}

class _SigCanvasPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  final double strokeWidth;

  _SigCanvasPainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final dotPaint = Paint()..color = color;

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, strokeWidth / 2, dotPaint);
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SigCanvasPainter oldDelegate) => true;
}

class _SavedSigChip extends StatelessWidget {
  final FileItem file;
  const _SavedSigChip({required this.file});

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: const Icon(Icons.draw_rounded, size: 16),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: MarqueeText(file.name),
      ),
    );
  }
}
