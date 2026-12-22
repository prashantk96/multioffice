import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../errors/app_exceptions.dart';

enum ImageResizeMode {
  fit('Fit (preserve ratio)'),
  cropToFit('Crop to fit'),
  fitWithPadding('Fit with white padding'),
  stretch('Exact stretch');

  final String label;
  const ImageResizeMode(this.label);
}

enum ImageOutputFormat {
  jpg('JPG', 'jpg'),
  png('PNG', 'png'),
  bmp('BMP', 'bmp'),
  tiff('TIFF', 'tiff');

  final String label;
  final String ext;
  const ImageOutputFormat(this.label, this.ext);
}

enum DocumentFilter {
  original('Original'),
  autoEnhance('Auto Enhance'),
  magicColor('Magic Color'),
  cleanDocument('Clean Doc'),
  grayscale('Grayscale'),
  blackWhite('B&W'),
  highContrast('High Contrast');

  final String label;
  const DocumentFilter(this.label);
}

class ImageResizeRequest {
  final Uint8List bytes;
  final int? targetWidth;
  final int? targetHeight;
  final double? scalePercent;
  final ImageResizeMode mode;
  final ImageOutputFormat format;
  final int quality;

  const ImageResizeRequest({
    required this.bytes,
    this.targetWidth,
    this.targetHeight,
    this.scalePercent,
    this.mode = ImageResizeMode.fit,
    this.format = ImageOutputFormat.jpg,
    this.quality = 90,
  });
}

class ImageCompressRequest {
  final Uint8List bytes;
  final int targetBytes;
  final int maxDimension;
  final bool allowDownscale;

  const ImageCompressRequest({
    required this.bytes,
    required this.targetBytes,
    this.maxDimension = 2400,
    this.allowDownscale = true,
  });
}

class ImageProcessResult {
  final Uint8List bytes;
  final int width;
  final int height;
  final int originalBytes;
  final int outputBytes;
  final int qualityUsed;
  final bool wasDownscaled;
  final bool targetMet;
  final String? warning;

  const ImageProcessResult({
    required this.bytes,
    required this.width,
    required this.height,
    required this.originalBytes,
    required this.outputBytes,
    required this.qualityUsed,
    this.wasDownscaled = false,
    this.targetMet = true,
    this.warning,
  });
}

/// Normalized corner point in [0..1] image coordinates.
class NormalizedPoint {
  final double x;
  final double y;
  const NormalizedPoint(this.x, this.y);
}

class DocumentEnhanceRequest {
  final Uint8List bytes;
  final List<NormalizedPoint> corners; // TL, TR, BR, BL
  final DocumentFilter filter;
  final double brightness; // -1.0 .. 1.0
  final double contrast; // 0.5 .. 2.0
  final int rotateTurns; // 0, 1, 2, 3

  const DocumentEnhanceRequest({
    required this.bytes,
    this.corners = const [
      NormalizedPoint(0, 0),
      NormalizedPoint(1, 0),
      NormalizedPoint(1, 1),
      NormalizedPoint(0, 1),
    ],
    this.filter = DocumentFilter.autoEnhance,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.rotateTurns = 0,
  });
}

class DocumentDetectResult {
  /// Normalized corners in clockwise order: TL, TR, BR, BL.
  final List<NormalizedPoint> corners;
  final bool detected;
  final double areaRatio;

  const DocumentDetectResult({
    required this.corners,
    required this.detected,
    required this.areaRatio,
  });

  static const fullFrame = DocumentDetectResult(
    corners: [
      NormalizedPoint(0, 0),
      NormalizedPoint(1, 0),
      NormalizedPoint(1, 1),
      NormalizedPoint(0, 1),
    ],
    detected: false,
    areaRatio: 1.0,
  );
}

/// Pure-Dart, isolate-friendly image processing engine for resizing,
/// target-KB compression, automatic document detection, 4-corner perspective
/// warp, and document filters.
abstract final class ImageEngine {
  static img.Image _decodeOrThrow(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const InvalidFileException('Image file is empty.');
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const InvalidFileException(
        'Unsupported or corrupted image format.',
      );
    }
    return img.bakeOrientation(decoded);
  }

  /// Automatically detects the 4 corners (`TL, TR, BR, BL`) of a document
  /// sheet against a contrasting background (runs in background isolate).
  static Future<DocumentDetectResult> detectDocumentCorners(
    Uint8List bytes,
  ) async {
    if (kIsWeb) return _detectDocumentCornersSync(bytes);
    return compute(_detectDocumentCornersSync, bytes);
  }

  static DocumentDetectResult _detectDocumentCornersSync(Uint8List bytes) {
    final src = _decodeOrThrow(bytes);
    const maxDim = 240;
    final scale = maxDim / math.max(src.width, src.height);
    final work = scale < 1.0
        ? img.copyResize(
            src,
            width: math.max(24, (src.width * scale).round()),
            height: math.max(24, (src.height * scale).round()),
            interpolation: img.Interpolation.average,
          )
        : src;

    final w = work.width;
    final h = work.height;
    final n = w * h;
    final luma = Float32List(n);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = work.getPixel(x, y);
        luma[y * w + x] = 0.299 * px.r + 0.587 * px.g + 0.114 * px.b;
      }
    }

    // Light 3x3 box blur to suppress paper grain and table texture noise.
    final smooth = Float32List(n);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var sum = 0.0;
        var cnt = 0;
        for (var dy = -1; dy <= 1; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= w) continue;
            sum += luma[ny * w + nx];
            cnt++;
          }
        }
        smooth[y * w + x] = sum / cnt;
      }
    }

    // Estimate outer border background luminance vs center document luminance.
    final bx = math.max(2, (w * 0.04).round());
    final by = math.max(2, (h * 0.04).round());
    var borderSum = 0.0;
    var borderCnt = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (x < bx || x >= w - bx || y < by || y >= h - by) {
          borderSum += smooth[y * w + x];
          borderCnt++;
        }
      }
    }
    final borderMean = borderCnt > 0 ? borderSum / borderCnt : 0.0;

    final cx0 = (w * 0.30).round();
    final cx1 = (w * 0.70).round();
    final cy0 = (h * 0.30).round();
    final cy1 = (h * 0.70).round();
    var centerSum = 0.0;
    var centerCnt = 0;
    for (var y = cy0; y < cy1; y++) {
      for (var x = cx0; x < cx1; x++) {
        centerSum += smooth[y * w + x];
        centerCnt++;
      }
    }
    final centerMean = centerCnt > 0 ? centerSum / centerCnt : borderMean;

    // Strategy A: Foreground luminance segmentation (white page on dark desk or dark card on white table).
    final diff = centerMean - borderMean;
    if (diff.abs() >= 22) {
      final isBrightDoc = diff > 0;
      final threshold = borderMean + diff * 0.45;
      final mask = Uint8List(n);
      for (var i = 0; i < n; i++) {
        mask[i] = isBrightDoc
            ? (smooth[i] >= threshold ? 1 : 0)
            : (smooth[i] <= threshold ? 1 : 0);
      }

      // BFS from the center-most foreground pixel to isolate the main sheet.
      var seed = (h ~/ 2) * w + (w ~/ 2);
      if (mask[seed] == 0) {
        var found = false;
        for (var y = cy0; y < cy1 && !found; y++) {
          for (var x = cx0; x < cx1 && !found; x++) {
            if (mask[y * w + x] == 1) {
              seed = y * w + x;
              found = true;
            }
          }
        }
      }

      if (mask[seed] == 1) {
        final visited = Uint8List(n);
        final queue = <int>[seed];
        visited[seed] = 1;
        final boundary = <(int, int)>[];
        var area = 0;

        for (var qi = 0; qi < queue.length; qi++) {
          final cur = queue[qi];
          final x = cur % w;
          final y = cur ~/ w;
          area++;

          var isEdge = false;
          void visit(int nx, int ny) {
            if (nx < 0 || nx >= w || ny < 0 || ny >= h) {
              isEdge = true;
              return;
            }
            final ni = ny * w + nx;
            if (mask[ni] == 0) {
              isEdge = true;
            } else if (visited[ni] == 0) {
              visited[ni] = 1;
              queue.add(ni);
            }
          }

          visit(x - 1, y);
          visit(x + 1, y);
          visit(x, y - 1);
          visit(x, y + 1);
          if (isEdge) boundary.add((x, y));
        }

        final blobRatio = area / n;
        if (blobRatio >= 0.14 && blobRatio <= 0.96 && boundary.length >= 24) {
          final quad = _extremalQuad(boundary, w, h);
          if (quad != null) return quad;
        }
      }
    }

    // Strategy B: Sobel strong-edge fallback when luminance contrast is subtle.
    final edgePts = <(int, int)>[];
    final mags = Float32List(n);
    var magSum = 0.0;
    var magCnt = 0;
    for (var y = 2; y < h - 2; y++) {
      for (var x = 2; x < w - 2; x++) {
        final gx = -smooth[(y - 1) * w + (x - 1)] +
            smooth[(y - 1) * w + (x + 1)] -
            2 * smooth[y * w + (x - 1)] +
            2 * smooth[y * w + (x + 1)] -
            smooth[(y + 1) * w + (x - 1)] +
            smooth[(y + 1) * w + (x + 1)];
        final gy = -smooth[(y - 1) * w + (x - 1)] -
            2 * smooth[(y - 1) * w + x] -
            smooth[(y - 1) * w + (x + 1)] +
            smooth[(y + 1) * w + (x - 1)] +
            2 * smooth[(y + 1) * w + x] +
            smooth[(y + 1) * w + (x + 1)];
        final m = gx.abs() + gy.abs();
        mags[y * w + x] = m;
        magSum += m;
        magCnt++;
      }
    }
    final avgMag = magCnt > 0 ? magSum / magCnt : 0.0;
    final edgeThresh = math.max(55.0, avgMag * 3.2);
    for (var y = 2; y < h - 2; y++) {
      for (var x = 2; x < w - 2; x++) {
        if (mags[y * w + x] >= edgeThresh) {
          edgePts.add((x, y));
        }
      }
    }
    if (edgePts.length >= 40) {
      final quad = _extremalQuad(edgePts, w, h);
      if (quad != null) return quad;
    }

    return DocumentDetectResult.fullFrame;
  }

  static DocumentDetectResult? _extremalQuad(
    List<(int, int)> pts,
    int w,
    int h,
  ) {
    var tl = pts.first;
    var tr = pts.first;
    var br = pts.first;
    var bl = pts.first;
    var minSum = tl.$1 + tl.$2;
    var maxSum = minSum;
    var maxDiff = tl.$1 - tl.$2;
    var minDiff = maxDiff;

    for (final p in pts) {
      final s = p.$1 + p.$2;
      final d = p.$1 - p.$2;
      if (s < minSum) {
        minSum = s;
        tl = p;
      }
      if (s > maxSum) {
        maxSum = s;
        br = p;
      }
      if (d > maxDiff) {
        maxDiff = d;
        tr = p;
      }
      if (d < minDiff) {
        minDiff = d;
        bl = p;
      }
    }

    final norm = [
      NormalizedPoint((tl.$1 / (w - 1)).clamp(0.0, 1.0), (tl.$2 / (h - 1)).clamp(0.0, 1.0)),
      NormalizedPoint((tr.$1 / (w - 1)).clamp(0.0, 1.0), (tr.$2 / (h - 1)).clamp(0.0, 1.0)),
      NormalizedPoint((br.$1 / (w - 1)).clamp(0.0, 1.0), (br.$2 / (h - 1)).clamp(0.0, 1.0)),
      NormalizedPoint((bl.$1 / (w - 1)).clamp(0.0, 1.0), (bl.$2 / (h - 1)).clamp(0.0, 1.0)),
    ];

    final area = _polygonArea(norm);
    if (area < 0.14 || area > 0.96) return null;

    final topSpan = (norm[1].x - norm[0].x).abs();
    final botSpan = (norm[2].x - norm[3].x).abs();
    final leftSpan = (norm[3].y - norm[0].y).abs();
    final rightSpan = (norm[2].y - norm[1].y).abs();
    if (topSpan < 0.25 || botSpan < 0.25 || leftSpan < 0.25 || rightSpan < 0.25) {
      return null;
    }

    return DocumentDetectResult(
      corners: norm,
      detected: true,
      areaRatio: area,
    );
  }

  static double _polygonArea(List<NormalizedPoint> pts) {
    var sum = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum.abs() * 0.5;
  }

  /// Reads image dimensions without re-encoding.
  static Future<({int width, int height})> readDimensions(
    Uint8List bytes,
  ) async {
    if (kIsWeb) return _readDimensionsSync(bytes);
    return compute(_readDimensionsSync, bytes);
  }

  static ({int width, int height}) _readDimensionsSync(Uint8List bytes) {
    final decoded = _decodeOrThrow(bytes);
    return (width: decoded.width, height: decoded.height);
  }

  /// Resizes and re-encodes an image inside a background isolate.
  static Future<ImageProcessResult> resize(ImageResizeRequest req) async {
    if (kIsWeb) return _resizeSync(req);
    return compute(_resizeSync, req);
  }

  static ImageProcessResult _resizeSync(ImageResizeRequest req) {
    final src = _decodeOrThrow(req.bytes);
    int w = src.width;
    int h = src.height;

    if (req.scalePercent != null && req.scalePercent! > 0) {
      final scale = (req.scalePercent! / 100.0).clamp(0.05, 4.0);
      w = math.max(1, (src.width * scale).round());
      h = math.max(1, (src.height * scale).round());
    } else if (req.targetWidth != null && req.targetHeight != null) {
      w = math.max(1, req.targetWidth!);
      h = math.max(1, req.targetHeight!);
    } else if (req.targetWidth != null) {
      w = math.max(1, req.targetWidth!);
      h = math.max(1, (src.height * (w / src.width)).round());
    } else if (req.targetHeight != null) {
      h = math.max(1, req.targetHeight!);
      w = math.max(1, (src.width * (h / src.height)).round());
    }

    img.Image out;
    switch (req.mode) {
      case ImageResizeMode.stretch:
        out = img.copyResize(
          src,
          width: w,
          height: h,
          interpolation: img.Interpolation.average,
        );
      case ImageResizeMode.fit:
        final ratio = math.min(w / src.width, h / src.height);
        final fw = math.max(1, (src.width * ratio).round());
        final fh = math.max(1, (src.height * ratio).round());
        out = img.copyResize(
          src,
          width: fw,
          height: fh,
          interpolation: img.Interpolation.average,
        );
      case ImageResizeMode.cropToFit:
        final scale = math.max(w / src.width, h / src.height);
        final sw = math.max(w, (src.width * scale).round());
        final sh = math.max(h, (src.height * scale).round());
        final scaled = img.copyResize(
          src,
          width: sw,
          height: sh,
          interpolation: img.Interpolation.average,
        );
        final ox = ((sw - w) / 2).round().clamp(0, sw - w);
        final oy = ((sh - h) / 2).round().clamp(0, sh - h);
        out = img.copyCrop(scaled, x: ox, y: oy, width: w, height: h);
      case ImageResizeMode.fitWithPadding:
        final ratio = math.min(w / src.width, h / src.height);
        final fw = math.max(1, (src.width * ratio).round());
        final fh = math.max(1, (src.height * ratio).round());
        final fitted = img.copyResize(
          src,
          width: fw,
          height: fh,
          interpolation: img.Interpolation.average,
        );
        out = img.Image(width: w, height: h);
        img.fill(out, color: img.ColorRgb8(255, 255, 255));
        img.compositeImage(
          out,
          fitted,
          dstX: ((w - fw) / 2).round(),
          dstY: ((h - fh) / 2).round(),
        );
    }

    final encoded = _encode(out, req.format, req.quality);
    return ImageProcessResult(
      bytes: encoded,
      width: out.width,
      height: out.height,
      originalBytes: req.bytes.length,
      outputBytes: encoded.length,
      qualityUsed: req.quality,
    );
  }

  /// Compresses an image to meet [ImageCompressRequest.targetBytes] using
  /// binary search on JPEG quality, with progressive downscaling fallback.
  static Future<ImageProcessResult> compressToTarget(
    ImageCompressRequest req,
  ) async {
    if (kIsWeb) return _compressToTargetSync(req);
    return compute(_compressToTargetSync, req);
  }

  static ImageProcessResult _compressToTargetSync(ImageCompressRequest req) {
    final original = _decodeOrThrow(req.bytes);
    img.Image working = original;
    bool downscaled = false;

    if (req.maxDimension > 0 &&
        (working.width > req.maxDimension ||
            working.height > req.maxDimension)) {
      final ratio =
          req.maxDimension / math.max(working.width, working.height);
      working = img.copyResize(
        working,
        width: math.max(1, (working.width * ratio).round()),
        height: math.max(1, (working.height * ratio).round()),
        interpolation: img.Interpolation.average,
      );
      downscaled = true;
    }

    final target = math.max(2048, req.targetBytes);
    Uint8List? bestBytes;
    int bestQuality = 10;

    for (var pass = 0; pass < 7; pass++) {
      var low = 12;
      var high = 95;
      Uint8List? passMatch;
      int passQuality = low;

      while (low <= high) {
        final mid = (low + high) ~/ 2;
        final candidate = img.encodeJpg(working, quality: mid);
        if (candidate.length <= target) {
          passMatch = candidate;
          passQuality = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }

      if (passMatch != null) {
        return ImageProcessResult(
          bytes: passMatch,
          width: working.width,
          height: working.height,
          originalBytes: req.bytes.length,
          outputBytes: passMatch.length,
          qualityUsed: passQuality,
          wasDownscaled: downscaled,
          targetMet: true,
        );
      }

      // Track smallest attempt so far.
      final smallest = img.encodeJpg(working, quality: 12);
      bestBytes = smallest;
      bestQuality = 12;

      if (!req.allowDownscale || math.max(working.width, working.height) <= 240) {
        break;
      }
      working = img.copyResize(
        working,
        width: math.max(1, (working.width * 0.78).round()),
        height: math.max(1, (working.height * 0.78).round()),
        interpolation: img.Interpolation.average,
      );
      downscaled = true;
    }

    final fallbackBytes = bestBytes ?? img.encodeJpg(working, quality: 12);
    final met = fallbackBytes.length <= target;
    return ImageProcessResult(
      bytes: fallbackBytes,
      width: working.width,
      height: working.height,
      originalBytes: req.bytes.length,
      outputBytes: fallbackBytes.length,
      qualityUsed: bestQuality,
      wasDownscaled: downscaled,
      targetMet: met,
      warning: met
          ? null
          : 'Target size could not be reached without severe quality loss. Saved smallest balanced result.',
    );
  }

  /// Applies optional rotation, 4-corner perspective correction,
  /// brightness/contrast, and document enhancement filter.
  static Future<ImageProcessResult> enhanceDocument(
    DocumentEnhanceRequest req,
  ) async {
    if (kIsWeb) return _enhanceDocumentSync(req);
    return compute(_enhanceDocumentSync, req);
  }

  static ImageProcessResult _enhanceDocumentSync(DocumentEnhanceRequest req) {
    var working = _decodeOrThrow(req.bytes);

    final turns = req.rotateTurns % 4;
    if (turns != 0) {
      working = img.copyRotate(working, angle: turns * 90);
    }

    if (req.corners.length == 4 && !_isFullRect(req.corners)) {
      working = _perspectiveWarp(working, req.corners);
    }

    working = _applyFilter(working, req.filter);

    if (req.brightness.abs() > 0.01 || (req.contrast - 1.0).abs() > 0.01) {
      working = img.adjustColor(
        working,
        brightness: 1.0 + req.brightness.clamp(-0.8, 0.8),
        contrast: req.contrast.clamp(0.4, 2.2),
      );
    }

    final encoded = img.encodeJpg(working, quality: 90);
    return ImageProcessResult(
      bytes: encoded,
      width: working.width,
      height: working.height,
      originalBytes: req.bytes.length,
      outputBytes: encoded.length,
      qualityUsed: 90,
    );
  }

  static bool _isFullRect(List<NormalizedPoint> c) {
    const eps = 0.008;
    return (c[0].x).abs() < eps &&
        (c[0].y).abs() < eps &&
        (c[1].x - 1).abs() < eps &&
        (c[1].y).abs() < eps &&
        (c[2].x - 1).abs() < eps &&
        (c[2].y - 1).abs() < eps &&
        (c[3].x).abs() < eps &&
        (c[3].y - 1).abs() < eps;
  }

  /// Bilinear quadrilateral-to-rectangle projection for 4-corner document crop.
  static img.Image _perspectiveWarp(
    img.Image src,
    List<NormalizedPoint> corners,
  ) {
    final sw = (src.width - 1).toDouble();
    final sh = (src.height - 1).toDouble();

    final tl = (corners[0].x.clamp(0.0, 1.0) * sw, corners[0].y.clamp(0.0, 1.0) * sh);
    final tr = (corners[1].x.clamp(0.0, 1.0) * sw, corners[1].y.clamp(0.0, 1.0) * sh);
    final br = (corners[2].x.clamp(0.0, 1.0) * sw, corners[2].y.clamp(0.0, 1.0) * sh);
    final bl = (corners[3].x.clamp(0.0, 1.0) * sw, corners[3].y.clamp(0.0, 1.0) * sh);

    double dist((double, double) a, (double, double) b) =>
        math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));

    final outW = math.max(16, math.max(dist(tl, tr), dist(bl, br)).round());
    final outH = math.max(16, math.max(dist(tl, bl), dist(tr, br)).round());

    final dst = img.Image(width: outW, height: outH);
    final maxW = outW > 1 ? outW - 1 : 1;
    final maxH = outH > 1 ? outH - 1 : 1;

    for (var y = 0; y < outH; y++) {
      final v = y / maxH;
      final lx = tl.$1 + (bl.$1 - tl.$1) * v;
      final ly = tl.$2 + (bl.$2 - tl.$2) * v;
      final rx = tr.$1 + (br.$1 - tr.$1) * v;
      final ry = tr.$2 + (br.$2 - tr.$2) * v;

      for (var x = 0; x < outW; x++) {
        final u = x / maxW;
        final sx = (lx + (rx - lx) * u).round().clamp(0, src.width - 1);
        final sy = (ly + (ry - ly) * u).round().clamp(0, src.height - 1);
        final px = src.getPixel(sx, sy);
        dst.setPixelRgb(x, y, px.r, px.g, px.b);
      }
    }
    return dst;
  }

  static img.Image _applyFilter(img.Image src, DocumentFilter filter) {
    switch (filter) {
      case DocumentFilter.original:
        return src;
      case DocumentFilter.autoEnhance:
        final stretched = img.adjustColor(
          img.Image.from(src),
          contrast: 1.25,
          brightness: 1.06,
          saturation: 1.08,
        );
        return img.convolution(stretched, filter: [
          0, -0.25, 0,
          -0.25, 2.0, -0.25,
          0, -0.25, 0,
        ]);
      case DocumentFilter.magicColor:
        final copy = img.Image.from(src);
        for (final p in copy) {
          final luma = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b);
          if (luma > 185) {
            p
              ..r = ((p.r + 255) * 0.5).clamp(0, 255)
              ..g = ((p.g + 255) * 0.5).clamp(0, 255)
              ..b = ((p.b + 255) * 0.5).clamp(0, 255);
          } else {
            p
              ..r = ((p.r - 128) * 1.28 + 128).clamp(0, 255)
              ..g = ((p.g - 128) * 1.28 + 128).clamp(0, 255)
              ..b = ((p.b - 128) * 1.28 + 128).clamp(0, 255);
          }
        }
        return img.adjustColor(copy, saturation: 1.25);
      case DocumentFilter.cleanDocument:
        final copy = img.Image.from(src);
        for (final p in copy) {
          final luma = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
          final lift = luma > 145 ? 1.18 : 0.92;
          p
            ..r = (p.r * lift).clamp(0, 255)
            ..g = (p.g * lift).clamp(0, 255)
            ..b = (p.b * lift).clamp(0, 255);
        }
        return img.adjustColor(copy, contrast: 1.35, brightness: 1.08);
      case DocumentFilter.grayscale:
        return img.grayscale(img.Image.from(src));
      case DocumentFilter.blackWhite:
        final gray = img.grayscale(img.Image.from(src));
        // Simple luminance threshold tuned for text documents.
        var sum = 0;
        var count = 0;
        for (var y = 0; y < gray.height; y += 2) {
          for (var x = 0; x < gray.width; x += 2) {
            sum += gray.getPixel(x, y).r.toInt();
            count++;
          }
        }
        final thresh = count > 0 ? ((sum / count) * 0.88).round() : 140;
        for (final p in gray) {
          final v = p.r > thresh ? 255 : 0;
          p
            ..r = v
            ..g = v
            ..b = v;
        }
        return gray;
      case DocumentFilter.highContrast:
        final gray = img.grayscale(img.Image.from(src));
        return img.adjustColor(gray, contrast: 1.85, brightness: 1.08);
    }
  }

  static Uint8List _encode(
    img.Image image,
    ImageOutputFormat format,
    int quality,
  ) {
    switch (format) {
      case ImageOutputFormat.jpg:
        return img.encodeJpg(image, quality: quality.clamp(1, 100));
      case ImageOutputFormat.png:
        return img.encodePng(image);
      case ImageOutputFormat.bmp:
        return img.encodeBmp(image);
      case ImageOutputFormat.tiff:
        return img.encodeTiff(image);
    }
  }
}
