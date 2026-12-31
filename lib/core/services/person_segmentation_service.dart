import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// On-device offline AI person segmentation powered by Google ML Kit Selfie
/// Segmentation (Android & iOS). Returns a `0.0..1.0` foreground confidence
/// mask matching the provided oriented RGB buffer, or `null` when unavailable
/// or when no person is detected.
abstract final class PersonSegmentationService {
  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<Float32List?> segmentPersonMask({
    required int width,
    required int height,
    required Uint8List rgbBytes,
  }) async {
    if (!isSupported) return null;

    File? tempFile;
    SelfieSegmenter? segmenter;
    try {
      // Encode the exact oriented working RGB buffer so ML Kit mask coordinates
      // align pixel-for-pixel with our preview and compositing buffer.
      final image = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgbBytes.buffer,
        bytesOffset: rgbBytes.offsetInBytes,
        numChannels: 3,
      );
      final jpgBytes = img.encodeJpg(image, quality: 92);
      final dir = await getTemporaryDirectory();
      tempFile = File(
        '${dir.path}/office360_seg_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tempFile.writeAsBytes(jpgBytes, flush: true);

      segmenter = SelfieSegmenter(
        mode: SegmenterMode.single,
        enableRawSizeMask: false,
      );
      final input = InputImage.fromFilePath(tempFile.path);
      final mask = await segmenter.processImage(input);
      if (mask == null || mask.width <= 0 || mask.height <= 0) {
        return null;
      }

      final mw = mask.width;
      final mh = mask.height;
      final conf = mask.confidences;
      if (conf.length < mw * mh) return null;

      // Resample smoothly if ML Kit returned a different mask resolution.
      final out = Float32List(width * height);
      var maxConf = 0.0;
      var personPixels = 0;

      if (mw == width && mh == height) {
        for (var i = 0; i < out.length; i++) {
          final v = conf[i].clamp(0.0, 1.0);
          out[i] = v;
          if (v > maxConf) maxConf = v;
          if (v >= 0.5) personPixels++;
        }
      } else {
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
            if (v >= 0.5) personPixels++;
          }
        }
      }

      // If almost no foreground pixels were detected, report no person found
      // so the UI can cleanly fall back to Smart Auto color removal.
      if (maxConf < 0.35 || personPixels < (width * height * 0.005)) {
        return null;
      }

      return out;
    } catch (e) {
      debugPrint('PersonSegmentationService warning: $e');
      return null;
    } finally {
      try {
        await segmenter?.close();
      } catch (_) {}
      try {
        if (tempFile != null && await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }
}
