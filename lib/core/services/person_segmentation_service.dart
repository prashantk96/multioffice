import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart'
    as subj;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Result returned by [PersonSegmentationService.segmentSubjectMask].
class SegmentationMaskResult {
  final Float32List confidences;
  final bool isHighDef;
  final String engineLabel;
  final String? fallbackNote;

  const SegmentationMaskResult({
    required this.confidences,
    required this.isHighDef,
    required this.engineLabel,
    this.fallbackNote,
  });
}

/// On-device AI subject & person segmentation for Office360:
///
/// 1. On Android (API 24+), tries **Google ML Kit Subject Segmentation**
///    (`play-services-mlkit-subject-segmentation`) first. It runs a modern
///    high-resolution multi-subject model covering people, hair, pets, and
///    objects.
/// 2. Automatically falls back to **Google ML Kit Selfie Segmentation** (bundled
///    100% offline inside the app) on iOS, when offline before the Play Services
///    model finishes downloading, or if Subject Segmentation finds nothing.
abstract final class PersonSegmentationService {
  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static bool get supportsSubjectSegmentation => !kIsWeb && Platform.isAndroid;

  /// Runs the strongest available on-device segmentation model against the
  /// exact oriented working RGB buffer so coordinates match pixel-for-pixel.
  static Future<SegmentationMaskResult?> segmentSubjectMask({
    required int width,
    required int height,
    required Uint8List rgbBytes,
    bool preferHighDef = true,
  }) async {
    if (!isSupported) return null;

    File? tempFile;
    try {
      final image = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgbBytes.buffer,
        bytesOffset: rgbBytes.offsetInBytes,
        numChannels: 3,
      );
      // Higher JPEG quality preserves fine hair edge contrast for the model.
      final jpgBytes = img.encodeJpg(image, quality: 95);
      final dir = await getTemporaryDirectory();
      tempFile = File(
        '${dir.path}/office360_seg_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(jpgBytes, flush: true);

      String? fallbackNote;

      if (preferHighDef && supportsSubjectSegmentation) {
        try {
          final hd = await _runSubjectSegmenter(
            filePath: tempFile.path,
            width: width,
            height: height,
          );
          if (hd != null) {
            return SegmentationMaskResult(
              confidences: hd,
              isHighDef: true,
              engineLabel: 'AI HD Subject',
            );
          }
        } catch (e) {
          final msg = e.toString().toLowerCase();
          if (msg.contains('download') ||
              msg.contains('module') ||
              msg.contains('waiting') ||
              msg.contains('unavailable')) {
            fallbackNote =
                'HD model is downloading via Play Services; using offline AI Selfie for now.';
          }
          debugPrint('SubjectSegmenter fallback to SelfieSegmenter: $e');
        }
      }

      final selfie = await _runSelfieSegmenter(
        filePath: tempFile.path,
        width: width,
        height: height,
      );
      if (selfie != null) {
        return SegmentationMaskResult(
          confidences: selfie,
          isHighDef: false,
          engineLabel: 'AI Selfie',
          fallbackNote: fallbackNote,
        );
      }

      return null;
    } catch (e) {
      debugPrint('PersonSegmentationService warning: $e');
      return null;
    } finally {
      try {
        if (tempFile != null && await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Backward-compatible helper returning only the confidence buffer.
  static Future<Float32List?> segmentPersonMask({
    required int width,
    required int height,
    required Uint8List rgbBytes,
  }) async {
    final res = await segmentSubjectMask(
      width: width,
      height: height,
      rgbBytes: rgbBytes,
    );
    return res?.confidences;
  }

  static Future<Float32List?> _runSubjectSegmenter({
    required String filePath,
    required int width,
    required int height,
  }) async {
    final options = subj.SubjectSegmenterOptions(
      enableForegroundBitmap: false,
      enableForegroundConfidenceMask: true,
      enableMultipleSubjects: subj.SubjectResultOptions(
        enableConfidenceMask: false,
        enableSubjectBitmap: false,
      ),
    );
    final segmenter = subj.SubjectSegmenter(options: options);
    try {
      final input = subj.InputImage.fromFilePath(filePath);
      final result = await segmenter.processImage(input);
      final raw = result.foregroundConfidenceMask;
      if (raw == null || raw.isEmpty) return null;

      final expected = width * height;
      if (raw.length == expected) {
        return _validateAndCopy(raw, expected);
      }

      // If ML Kit returned a mask with slightly different dimensions that
      // share the same aspect ratio, infer (mw, mh) and bilinearly resample.
      final ratio = width / math.max(1, height);
      final mh = math.sqrt(raw.length / ratio).round();
      final mw = mh > 0 ? (raw.length / mh).round() : 0;
      if (mw > 0 && mh > 0 && mw * mh == raw.length) {
        return _resampleMask(raw, mw, mh, width, height);
      }
      return null;
    } finally {
      try {
        await segmenter.close();
      } catch (_) {}
    }
  }

  static Future<Float32List?> _runSelfieSegmenter({
    required String filePath,
    required int width,
    required int height,
  }) async {
    final segmenter = SelfieSegmenter(
      mode: SegmenterMode.single,
      enableRawSizeMask: false,
    );
    try {
      final input = InputImage.fromFilePath(filePath);
      final mask = await segmenter.processImage(input);
      if (mask == null || mask.width <= 0 || mask.height <= 0) {
        return null;
      }
      final mw = mask.width;
      final mh = mask.height;
      final conf = mask.confidences;
      if (conf.length < mw * mh) return null;

      if (mw == width && mh == height) {
        return _validateAndCopy(conf, width * height);
      }
      return _resampleMask(conf, mw, mh, width, height);
    } finally {
      try {
        await segmenter.close();
      } catch (_) {}
    }
  }

  static Float32List? _validateAndCopy(List<double> raw, int n) {
    final out = Float32List(n);
    var maxConf = 0.0;
    var fgPixels = 0;
    for (var i = 0; i < n; i++) {
      final v = raw[i].clamp(0.0, 1.0);
      out[i] = v;
      if (v > maxConf) maxConf = v;
      if (v >= 0.45) fgPixels++;
    }
    if (maxConf < 0.35 || fgPixels < (n * 0.005)) {
      return null;
    }
    return out;
  }

  static Float32List? _resampleMask(
    List<double> conf,
    int mw,
    int mh,
    int width,
    int height,
  ) {
    final out = Float32List(width * height);
    var maxConf = 0.0;
    var fgPixels = 0;
    for (var y = 0; y < height; y++) {
      final sy = (y / math.max(1, height - 1)) * (mh - 1);
      final y0 = sy.floor().clamp(0, mh - 1);
      final y1 = math.min(mh - 1, y0 + 1);
      final fy = sy - y0;
      for (var x = 0; x < width; x++) {
        final sx = (x / math.max(1, width - 1)) * (mw - 1);
        final x0 = sx.floor().clamp(0, mw - 1);
        final x1 = math.min(mw - 1, x0 + 1);
        final fx = sx - x0;

        final v00 = conf[y0 * mw + x0];
        final v10 = conf[y0 * mw + x1];
        final v01 = conf[y1 * mw + x0];
        final v11 = conf[y1 * mw + x1];
        final top = v00 + (v10 - v00) * fx;
        final bot = v01 + (v11 - v01) * fx;
        final v = (top + (bot - top) * fy).clamp(0.0, 1.0);
        out[y * width + x] = v;
        if (v > maxConf) maxConf = v;
        if (v >= 0.45) fgPixels++;
      }
    }
    if (maxConf < 0.35 || fgPixels < (width * height * 0.005)) {
      return null;
    }
    return out;
  }
}
