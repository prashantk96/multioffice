import 'dart:convert';
import 'dart:ui' as ui;
import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/qr_history_item.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/share_service.dart';
import '../../../core/storage/local_db_service.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';
import '../domain/qr_payload_parser.dart';
import 'qr_scanner_view.dart';

enum QrType {
  url('Website'),
  text('Text'),
  wifi('Wi-Fi'),
  upi('UPI Pay'),
  email('Email'),
  phone('Phone'),
  whatsapp('WhatsApp'),
  vcard('Contact');

  final String label;
  const QrType(this.label);
}

/// QR Code & Barcode Scanner + Generator with custom colors, PNG/SVG/PDF
/// export, persistent history, and user-confirmed link/UPI actions.
class QrBarcodeView extends StatefulWidget {
  final int initialTab;

  const QrBarcodeView({super.key, this.initialTab = 0});

  @override
  State<QrBarcodeView> createState() => _QrBarcodeViewState();
}

class _QrBarcodeViewState extends State<QrBarcodeView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _db = Get.find<LocalDbService>();
  final _filesCtrl = Get.find<FileManagerController>();
  final _uuid = const Uuid();
  int _activeTab = 0;

  QrType _type = QrType.url;
  final _field1 = TextEditingController(text: 'https://office360.local');
  final _field2 = TextEditingController();
  final _field3 = TextEditingController();
  Color _fgColor = Colors.black;
  final Color _bgColor = Colors.white;

  // Barcode tab
  final _barcodeCtrl = TextEditingController(text: 'OFFICE360-2026');
  String _barcodeKind = 'Code128';

  List<QrHistoryItem> _history = [];

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    final argTab = (args is Map && args['tab'] is int) ? args['tab'] as int : widget.initialTab;
    _activeTab = argTab.clamp(0, 3);
    _tabController = TabController(
      length: 4,
      initialIndex: _activeTab,
      vsync: this,
    );
    _tabController.addListener(() {
      if (_activeTab != _tabController.index && mounted) {
        setState(() => _activeTab = _tabController.index);
      }
    });
    _loadHistory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _field1.dispose();
    _field2.dispose();
    _field3.dispose();
    _barcodeCtrl.dispose();
    super.dispose();
  }

  void _loadHistory() {
    setState(() => _history = _db.getQrHistory());
  }

  Future<void> _recordScanned(ParsedQrPayload parsed) async {
    await _db.addQrHistory(
      QrHistoryItem(
        id: _uuid.v4(),
        type: parsed.historyType,
        label: parsed.title,
        payload: parsed.raw,
        isGenerated: false,
        createdAt: DateTime.now(),
      ),
    );
    if (mounted) _loadHistory();
  }

  String _buildPayload() {
    final a = _field1.text.trim();
    final b = _field2.text.trim();
    final c = _field3.text.trim();
    return switch (_type) {
      QrType.url => a.startsWith('http') || a.isEmpty ? a : 'https://$a',
      QrType.text => a,
      QrType.wifi => 'WIFI:T:${c.isEmpty ? 'WPA' : c};S:$a;P:$b;;',
      QrType.upi =>
        'upi://pay?pa=$a&pn=${Uri.encodeComponent(b)}${c.isNotEmpty ? '&am=$c' : ''}&cu=INR',
      QrType.email =>
        'mailto:$a${b.isNotEmpty ? '?subject=${Uri.encodeComponent(b)}' : ''}',
      QrType.phone => 'tel:$a',
      QrType.whatsapp =>
        'https://wa.me/${a.replaceAll(RegExp(r'\D'), '')}${b.isNotEmpty ? '?text=${Uri.encodeComponent(b)}' : ''}',
      QrType.vcard =>
        'BEGIN:VCARD\nVERSION:3.0\nFN:$a\nTEL:$b\nEMAIL:$c\nEND:VCARD',
    };
  }

  Future<Uint8List> _renderQrPng(String payload) async {
    final painter = QrPainter(
      data: payload,
      version: QrVersions.auto,
      eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: _fgColor),
      dataModuleStyle: QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: _fgColor,
      ),
    );
    final imgData = await painter.toImageData(
      1024,
      format: ui.ImageByteFormat.png,
    );
    return imgData!.buffer.asUint8List();
  }

  Future<void> _saveQrHistory(String type, String label, String payload) async {
    await _db.addQrHistory(
      QrHistoryItem(
        id: _uuid.v4(),
        type: type,
        label: label,
        payload: payload,
        isGenerated: true,
        createdAt: DateTime.now(),
      ),
    );
    _loadHistory();
  }

  Future<void> _exportQrPng() async {
    final payload = _buildPayload();
    if (payload.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save QR PNG',
    );
    if (!allowed || !mounted) return;
    final png = await _renderQrPng(payload);
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: png,
      filename: 'QR_${_type.name}_${DateTime.now().millisecondsSinceEpoch}.png',
      folder: 'QR & Barcodes',
      tags: ['qr', _type.name],
    );
    await _saveQrHistory(_type.name, _field1.text.trim(), payload);
    Get.snackbar('QR Saved', '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})');
  }

  Future<void> _exportQrPdf() async {
    final payload = _buildPayload();
    if (payload.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export QR PDF',
    );
    if (!allowed || !mounted) return;
    final png = await _renderQrPng(payload);
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Center(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Text(
                '${_type.label} QR Code',
                style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 20),
              pw.Image(pw.MemoryImage(png), width: 260, height: 260),
              pw.SizedBox(height: 16),
              pw.Text(payload, textAlign: pw.TextAlign.center),
            ],
          ),
        ),
      ),
    );
    final pdfBytes = await doc.save();
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: pdfBytes,
      filename: 'QR_${_type.name}_${DateTime.now().millisecondsSinceEpoch}.pdf',
      folder: 'QR & Barcodes',
      tags: ['qr', 'pdf'],
    );
    await _saveQrHistory(_type.name, _field1.text.trim(), payload);
    Get.snackbar('PDF Saved', saved.name);
  }

  Future<void> _exportBarcodeSvg() async {
    final data = _barcodeCtrl.text.trim();
    if (data.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Barcode SVG',
    );
    if (!allowed || !mounted) return;
    try {
      final barcode = _barcodeKind == 'EAN13'
          ? bc.Barcode.ean13()
          : _barcodeKind == 'Code39'
              ? bc.Barcode.code39()
              : bc.Barcode.code128();
      final svg = barcode.toSvg(data, width: 420, height: 140);
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: Uint8List.fromList(utf8.encode(svg)),
        filename: 'Barcode_${_barcodeKind}_${DateTime.now().millisecondsSinceEpoch}.svg',
        folder: 'QR & Barcodes',
        tags: ['barcode', 'svg'],
      );
      await _db.addQrHistory(
        QrHistoryItem(
          id: _uuid.v4(),
          type: 'barcode',
          label: '$_barcodeKind: $data',
          payload: data,
          isGenerated: true,
          createdAt: DateTime.now(),
        ),
      );
      _loadHistory();
      Get.snackbar('Barcode Saved', saved.name);
    } catch (e) {
      Get.snackbar('Invalid Barcode Data', e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const MarqueeText('QR & Barcode Tools'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.qr_code_scanner_rounded), text: 'Scan'),
            Tab(icon: Icon(Icons.qr_code_2_rounded), text: 'QR Maker'),
            Tab(icon: Icon(Icons.view_week_rounded), text: 'Barcode'),
            Tab(icon: Icon(Icons.history_rounded), text: 'History'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabController,
          children: [
            QrScannerView(
              isActive: _activeTab == 0,
              onScanned: _recordScanned,
            ),
            _buildQrTab(),
            _buildBarcodeTab(),
            _buildHistoryTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildQrTab() {
    final payload = _buildPayload();
    final (l1, l2, l3) = switch (_type) {
      QrType.url => ('Website URL', null, null),
      QrType.text => ('Text Content', null, null),
      QrType.wifi => ('Network Name (SSID)', 'Password', 'Encryption (WPA/WEP)'),
      QrType.upi => ('UPI ID (name@bank)', 'Payee Name', 'Amount INR (optional)'),
      QrType.email => ('Email Address', 'Subject (optional)', null),
      QrType.phone => ('Phone Number', null, null),
      QrType.whatsapp => ('Phone w/ Country Code', 'Pre-filled Message', null),
      QrType.vcard => ('Full Name', 'Phone Number', 'Email Address'),
    };

    final colorSwatches = [
      Colors.black,
      const Color(0xFF3F51B5),
      const Color(0xFF0D9488),
      const Color(0xFFDC2626),
      const Color(0xFF7C3AED),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: QrType.values
              .map(
                (t) => ChoiceChip(
                  label: Text(t.label),
                  selected: _type == t,
                  onSelected: (_) => setState(() {
                    _type = t;
                    _field1.clear();
                    _field2.clear();
                    _field3.clear();
                  }),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _field1,
          decoration: InputDecoration(labelText: l1),
          onChanged: (_) => setState(() {}),
        ),
        if (l2 != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _field2,
            decoration: InputDecoration(labelText: l2),
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (l3 != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _field3,
            decoration: InputDecoration(labelText: l3),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            const Text('Color:', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            ...colorSwatches.map(
              (c) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () => setState(() => _fgColor = c),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: _fgColor == c
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 3,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (payload.isNotEmpty)
          Center(
            child: Card(
              color: _bgColor,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: QrImageView(
                  data: payload,
                  size: 210,
                  backgroundColor: _bgColor,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: _fgColor,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: _fgColor,
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: payload.isEmpty ? null : _exportQrPng,
              icon: const Icon(Icons.image_rounded, size: 18),
              label: const Text('Save PNG'),
            ),
            FilledButton.tonalIcon(
              onPressed: payload.isEmpty ? null : _exportQrPdf,
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
              label: const Text('Save PDF'),
            ),
            if (_type == QrType.url ||
                _type == QrType.upi ||
                _type == QrType.email ||
                _type == QrType.phone ||
                _type == QrType.whatsapp)
              OutlinedButton.icon(
                onPressed: payload.isEmpty
                    ? null
                    : () => ShareService.confirmAndLaunchUri(context, payload),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Test Action'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBarcodeTab() {
    final data = _barcodeCtrl.text.trim();
    final barcode = _barcodeKind == 'EAN13'
        ? bc.Barcode.ean13()
        : _barcodeKind == 'Code39'
            ? bc.Barcode.code39()
            : bc.Barcode.code128();
    final isValid = data.isNotEmpty && barcode.isValid(data);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Code128', label: Text('Code128')),
            ButtonSegment(value: 'Code39', label: Text('Code39')),
            ButtonSegment(value: 'EAN13', label: Text('EAN-13')),
          ],
          selected: {_barcodeKind},
          onSelectionChanged: (s) => setState(() => _barcodeKind = s.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _barcodeCtrl,
          decoration: InputDecoration(
            labelText: 'Barcode Value',
            helperText: _barcodeKind == 'EAN13'
                ? 'Enter 12 or 13 numeric digits'
                : 'Alphanumeric identifier',
            errorText: data.isNotEmpty && !isValid
                ? 'Invalid value for $_barcodeKind'
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 18),
        if (isValid)
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(
                    Icons.view_week_rounded,
                    size: 46,
                    color: Colors.black87,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    data,
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Valid $_barcodeKind — export crisp vector SVG below.',
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: isValid ? _exportBarcodeSvg : null,
          icon: const Icon(Icons.download_rounded),
          label: const Text('Export Vector SVG'),
        ),
      ],
    );
  }

  Widget _buildHistoryTab() {
    if (_history.isEmpty) {
      return const Center(
        child: Text('Scanned and generated QR codes / barcodes will appear here.'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _history.length,
      itemBuilder: (_, i) {
        final item = _history[i];
        final parsed = QrPayloadParser.parse(
          item.payload,
          isBarcode: item.type == 'barcode',
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(
                  item.type == 'barcode'
                      ? Icons.view_week_rounded
                      : (item.isGenerated
                          ? Icons.qr_code_2_rounded
                          : Icons.qr_code_scanner_rounded),
                ),
              ),
              title: MarqueeText(
                item.label.isEmpty ? item.payload : item.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${item.isGenerated ? 'CREATED' : 'SCANNED'} • ${item.type.toUpperCase()} • ${Formatters.relativeDate(item.createdAt)}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (parsed.isLaunchable)
                    IconButton(
                      tooltip: 'Open',
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      onPressed: () =>
                          ShareService.confirmAndLaunchUri(context, item.payload),
                    ),
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: item.payload));
                      Get.snackbar('Copied', 'Payload copied to clipboard.');
                    },
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    onPressed: () async {
                      await _db.deleteQrHistory(item.id);
                      _loadHistory();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
