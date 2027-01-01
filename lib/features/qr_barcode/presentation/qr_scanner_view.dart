import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/services/share_service.dart';
import '../domain/qr_payload_parser.dart';

/// Offline camera & gallery QR/Barcode scanner powered by `mobile_scanner`.
/// Gracefully falls back to image picking on unsupported desktop/test hosts.
class QrScannerView extends StatefulWidget {
  final bool isActive;
  final Future<void> Function(ParsedQrPayload parsed) onScanned;

  const QrScannerView({
    super.key,
    required this.isActive,
    required this.onScanned,
  });

  @override
  State<QrScannerView> createState() => _QrScannerViewState();
}

class _QrScannerViewState extends State<QrScannerView> {
  final _picker = ImagePicker();
  MobileScannerController? _controller;
  bool _paused = false;
  bool _torchOn = false;
  bool _handlingResult = false;
  String? _statusMessage;

  bool get _supportsLiveCamera {
    if (kIsWeb) return true;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    if (_supportsLiveCamera && !_isFlutterTest && widget.isActive) {
      _initController();
    }
  }

  @override
  void didUpdateWidget(covariant QrScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_supportsLiveCamera || _isFlutterTest) return;
    if (widget.isActive && !oldWidget.isActive) {
      if (_controller == null) {
        _initController();
      } else if (!_paused) {
        _controller!.start();
      }
    } else if (!widget.isActive && oldWidget.isActive) {
      _controller?.stop();
    }
  }

  void _initController() {
    _controller?.dispose();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      torchEnabled: false,
      autoStart: true,
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _handleDetection(BarcodeCapture capture) async {
    if (_handlingResult || _paused || !mounted) return;
    final code = capture.barcodes.where((b) => (b.rawValue ?? '').trim().isNotEmpty).firstOrNull;
    if (code == null) return;
    final raw = code.rawValue!.trim();
    final isBarcode = code.format != BarcodeFormat.qrCode &&
        code.format != BarcodeFormat.dataMatrix &&
        code.format != BarcodeFormat.aztec &&
        code.format != BarcodeFormat.pdf417;

    await _showScanResult(raw, isBarcode: isBarcode, formatLabel: code.format.name.toUpperCase());
  }

  Future<void> _scanFromGallery() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;

      if (!_supportsLiveCamera || _isFlutterTest) {
        Get.snackbar(
          'Scanner Unavailable',
          'Image QR decoding requires Android, iOS, macOS, or Web.',
        );
        return;
      }

      _controller ??= MobileScannerController(autoStart: false);
      final capture = await _controller!.analyzeImage(picked.path);
      if (!mounted) return;
      final code = capture?.barcodes
          .where((b) => (b.rawValue ?? '').trim().isNotEmpty)
          .firstOrNull;
      if (code == null) {
        setState(() => _statusMessage = 'No QR code or barcode found in that image.');
        return;
      }
      setState(() => _statusMessage = null);
      final isBarcode = code.format != BarcodeFormat.qrCode;
      await _showScanResult(
        code.rawValue!.trim(),
        isBarcode: isBarcode,
        formatLabel: code.format.name.toUpperCase(),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Could not scan image: $e');
      }
    }
  }

  Future<void> _showScanResult(
    String raw, {
    required bool isBarcode,
    required String formatLabel,
  }) async {
    _handlingResult = true;
    await _controller?.stop();
    final parsed = QrPayloadParser.parse(raw, isBarcode: isBarcode);
    await widget.onScanned(parsed);
    if (!mounted) {
      _handlingResult = false;
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isBarcode ? Icons.view_week_rounded : Icons.qr_code_2_rounded,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            parsed.kind.label,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Detected • $formatLabel',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (parsed.details.isNotEmpty)
                        ...parsed.details.entries.map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 108,
                                  child: Text(
                                    '${e.key}:',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: SelectableText(
                                    e.value,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        SelectableText(parsed.raw),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: parsed.raw));
                        Get.snackbar('Copied', 'Scanned value copied to clipboard.');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(text: parsed.raw),
                      ),
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: const Text('Share'),
                    ),
                    if (parsed.isLaunchable)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          ShareService.confirmAndLaunchUri(context, parsed.raw);
                        },
                        icon: Icon(
                          parsed.kind == ScannedPayloadKind.upi
                              ? Icons.currency_rupee_rounded
                              : Icons.open_in_new_rounded,
                          size: 18,
                        ),
                        label: Text(
                          parsed.kind == ScannedPayloadKind.upi
                              ? 'Pay via UPI'
                              : 'Open Action',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    _handlingResult = false;
    if (mounted && widget.isActive && !_paused) {
      await _controller?.start();
    }
  }

  Future<void> _toggleTorch() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    try {
      await ctrl.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  Future<void> _togglePause() async {
    final ctrl = _controller;
    setState(() => _paused = !_paused);
    if (ctrl == null) return;
    if (_paused) {
      await ctrl.stop();
    } else {
      await ctrl.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (!_supportsLiveCamera || _isFlutterTest) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 40,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'QR & Barcode Scanner',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Point your camera at any QR code (Website, UPI, Wi-Fi, Contact) or Barcode to scan offline, or pick an image from your gallery.',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error, fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _scanFromGallery,
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('Scan from Gallery'),
              ),
            ],
          ),
        ),
      );
    }

    final ctrl = _controller;
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ctrl != null)
                MobileScanner(
                  controller: ctrl,
                  onDetect: _handleDetection,
                  errorBuilder: (ctx, error) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.videocam_off_rounded,
                            size: 48,
                            color: scheme.error,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            error.errorCode == MobileScannerErrorCode.permissionDenied
                                ? 'Camera permission is required to scan QR codes live.'
                                : 'Camera unavailable (${error.errorCode.name}).',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: _scanFromGallery,
                            icon: const Icon(Icons.photo_library_rounded),
                            label: const Text('Scan from Gallery'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // Subtle viewfinder overlay
              IgnorePointer(
                child: Center(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.92),
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 14,
                left: 16,
                right: 16,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _paused
                          ? 'Scanner paused — tap Resume'
                          : 'Point camera at QR code or barcode',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              if (_statusMessage != null)
                Positioned(
                  bottom: 14,
                  left: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _statusMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Bottom action strip
        Material(
          color: Theme.of(context).cardTheme.color,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _toggleTorch,
                    icon: Icon(
                      _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      size: 18,
                    ),
                    label: Text(_torchOn ? 'Flash On' : 'Flash'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Switch Camera',
                  onPressed: () => _controller?.switchCamera(),
                  icon: const Icon(Icons.cameraswitch_rounded, size: 20),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: _paused ? 'Resume' : 'Pause',
                  onPressed: _togglePause,
                  icon: Icon(
                    _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _scanFromGallery,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('Gallery'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
