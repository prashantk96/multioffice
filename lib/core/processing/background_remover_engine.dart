import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../errors/app_exceptions.dart';
import 'image_engine.dart';

enum BgRemovalMode {
  aiPerson('AI Subject'),
  autoBorder('Smart Auto'),
  colorKey('Tap Color'),
  greenScreen('Green Screen');

  final String label;
  const BgRemovalMode(this.label);
}

enum BgCategory {
  solid('Colors'),
  gradient('Gradients'),
  landscape('Landscapes'),
  apartment('Apartments');

  final String label;
  const BgCategory(this.label);
}

enum BgReplacementKind {
  transparent,
  solid,
  gradient,
  assetImage,
  customImage,
}

class BgBackdropPreset {
  final String id;
  final String label;
  final BgCategory category;
  final BgReplacementKind kind;
  final int? colorHex;
  final List<int>? gradientHexes;
  final String? assetPath;

  const BgBackdropPreset({
    required this.id,
    required this.label,
    required this.category,
    required this.kind,
    this.colorHex,
    this.gradientHexes,
    this.assetPath,
  });

  static const transparentPreset = BgBackdropPreset(
    id: 'transparent',
    label: 'Transparent',
    category: BgCategory.solid,
    kind: BgReplacementKind.transparent,
  );

  static const List<BgBackdropPreset> solids = [
    transparentPreset,
    BgBackdropPreset(
      id: 'white',
      label: 'White',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFFFFFFF,
    ),
    BgBackdropPreset(
      id: 'red',
      label: 'Red',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFDC2626,
    ),
    BgBackdropPreset(
      id: 'green',
      label: 'Green',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFF16A34A,
    ),
    BgBackdropPreset(
      id: 'blue',
      label: 'Blue',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFF2563EB,
    ),
    BgBackdropPreset(
      id: 'sky_blue',
      label: 'Passport Blue',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFF38BDF8,
    ),
    BgBackdropPreset(
      id: 'black',
      label: 'Black',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFF0F172A,
    ),
    BgBackdropPreset(
      id: 'gray',
      label: 'Studio Gray',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFE2E8F0,
    ),
    BgBackdropPreset(
      id: 'yellow',
      label: 'Yellow',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFFACC15,
    ),
    BgBackdropPreset(
      id: 'pink',
      label: 'Rose Pink',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFF472B6,
    ),
    BgBackdropPreset(
      id: 'teal',
      label: 'Teal',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFF0D9488,
    ),
    BgBackdropPreset(
      id: 'orange',
      label: 'Orange',
      category: BgCategory.solid,
      kind: BgReplacementKind.solid,
      colorHex: 0xFFEA580C,
    ),
  ];

  static const List<BgBackdropPreset> gradients = [
    BgBackdropPreset(
      id: 'grad_studio',
      label: 'Studio Soft',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFFF8FAFC, 0xFFCBD5E1],
    ),
    BgBackdropPreset(
      id: 'grad_sunset',
      label: 'Sunset Glow',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFFFB7185, 0xFFFBBF24],
    ),
    BgBackdropPreset(
      id: 'grad_ocean',
      label: 'Ocean Breeze',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFF0EA5E9, 0xFF1E3A8A],
    ),
    BgBackdropPreset(
      id: 'grad_emerald',
      label: 'Emerald Mist',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFF34D399, 0xFF065F46],
    ),
    BgBackdropPreset(
      id: 'grad_indigo',
      label: 'Royal Indigo',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFF818CF8, 0xFF312E81],
    ),
    BgBackdropPreset(
      id: 'grad_cream',
      label: 'Warm Cream',
      category: BgCategory.gradient,
      kind: BgReplacementKind.gradient,
      gradientHexes: [0xFFFFFBEB, 0xFFFDE68A],
    ),
  ];

  static const List<BgBackdropPreset> landscapes = [
    BgBackdropPreset(
      id: 'bg_mountain_sunset',
      label: 'Mountain',
      category: BgCategory.landscape,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/mountain_sunset.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_beach_ocean',
      label: 'Beach',
      category: BgCategory.landscape,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/beach_ocean.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_city_skyline',
      label: 'City',
      category: BgCategory.landscape,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/city_skyline.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_nature_park',
      label: 'Park',
      category: BgCategory.landscape,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/nature_park.jpg',
    ),
  ];

  static const List<BgBackdropPreset> apartments = [
    BgBackdropPreset(
      id: 'bg_modern_living',
      label: 'Living Room',
      category: BgCategory.apartment,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/modern_living.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_minimal_apartment',
      label: 'Minimal Apt',
      category: BgCategory.apartment,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/minimal_apartment.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_home_office',
      label: 'Home Office',
      category: BgCategory.apartment,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/home_office.jpg',
    ),
    BgBackdropPreset(
      id: 'bg_luxury_loft',
      label: 'Luxury Loft',
      category: BgCategory.apartment,
      kind: BgReplacementKind.assetImage,
      assetPath: 'assets/backgrounds/luxury_loft.jpg',
    ),
  ];

  static List<BgBackdropPreset> byCategory(BgCategory category) =>
      switch (category) {
        BgCategory.solid => solids,
        BgCategory.gradient => gradients,
        BgCategory.landscape => landscapes,
        BgCategory.apartment => apartments,
      };
}

class BgRemoveRequest {
  final Uint8List bytes;
  final BgRemovalMode mode;
  final double tolerance; // 8 .. 90 perceptual color distance
  final int featherRadius; // 0 .. 4 px
  final bool removeInteriorGaps;
  final int maxWorkingDim;
  final int? targetColorHex; // Used in colorKey mode (0xFFRRGGBB)
  final bool connectedOnly; // For colorKey: flood-fill from borders vs global

  const BgRemoveRequest({
    required this.bytes,
    this.mode = BgRemovalMode.autoBorder,
    this.tolerance = 34,
    this.featherRadius = 2,
    this.removeInteriorGaps = true,
    this.maxWorkingDim = 960,
    this.targetColorHex,
    this.connectedOnly = false,
  });
}

class BgCutoutData {
  final int width;
  final int height;
  /// Raw RGB bytes (`width * height * 3`) of the oriented working image.
  final Uint8List rgbBytes;
  /// Mutable alpha mask (`width * height`, 0 = transparent, 255 = foreground).
  final Uint8List alphaMask;
  /// Dominant removed background color (RGB 0..255) used for edge spill removal.
  final List<int> removedRgb;
  /// Percentage of pixels removed (`0..100`).
  final double removedPercent;

  const BgCutoutData({
    required this.width,
    required this.height,
    required this.rgbBytes,
    required this.alphaMask,
    required this.removedRgb,
    required this.removedPercent,
  });
}

class BgComposeRequest {
  final int width;
  final int height;
  final Uint8List rgbBytes;
  final Uint8List alphaMask;
  final List<int> spillRgb;
  final BgReplacementKind kind;
  final int? solidColorHex;
  final List<int>? gradientHexes;
  final Uint8List? backgroundImageBytes;
  final int backgroundBlurRadius; // 0 .. 18
  final bool addDropShadow;
  final double subjectScale; // 0.45 .. 1.8
  final double offsetXNorm; // -0.5 .. 0.5
  final double offsetYNorm; // -0.5 .. 0.5
  final bool outputAsJpg;

  const BgComposeRequest({
    required this.width,
    required this.height,
    required this.rgbBytes,
    required this.alphaMask,
    required this.spillRgb,
    required this.kind,
    this.solidColorHex,
    this.gradientHexes,
    this.backgroundImageBytes,
    this.backgroundBlurRadius = 0,
    this.addDropShadow = false,
    this.subjectScale = 1.0,
    this.offsetXNorm = 0.0,
    this.offsetYNorm = 0.0,
    this.outputAsJpg = false,
  });
}

/// Pure-Dart, offline-first, isolate-accelerated image background remover &
/// backdrop compositor supporting solid colors, gradients, bundled landscapes
/// & apartments, custom user photos, color-keying, and manual Erase/Restore.
abstract final class BackgroundRemoverEngine {
  /// Decodes, EXIF-orients, and downscales an image into an RGB working buffer
  /// shared identically between ML Kit AI Person segmentation and our compositor.
  static Future<({int width, int height, Uint8List rgbBytes})> decodeWorkingRgb(
    Uint8List bytes, {
    int maxWorkingDim = 960,
  }) async {
    final req = (bytes: bytes, maxWorkingDim: maxWorkingDim);
    if (kIsWeb) return _decodeWorkingRgbSync(req);
    return compute(_decodeWorkingRgbSync, req);
  }

  static ({int width, int height, Uint8List rgbBytes}) _decodeWorkingRgbSync(
    ({Uint8List bytes, int maxWorkingDim}) req,
  ) {
    if (req.bytes.isEmpty) {
      throw const InvalidFileException('Image file is empty.');
    }
    final decoded = img.decodeImage(req.bytes);
    if (decoded == null) {
      throw const InvalidFileException('Unsupported or corrupted image format.');
    }
    var src = img.bakeOrientation(decoded);
    if (req.maxWorkingDim > 0 &&
        math.max(src.width, src.height) > req.maxWorkingDim) {
      final ratio = req.maxWorkingDim / math.max(src.width, src.height);
      src = img.copyResize(
        src,
        width: math.max(16, (src.width * ratio).round()),
        height: math.max(16, (src.height * ratio).round()),
        interpolation: img.Interpolation.average,
      );
    }
    final w = src.width;
    final h = src.height;
    final rgb = Uint8List(w * h * 3);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = src.getPixel(x, y);
        final o = (y * w + x) * 3;
        rgb[o] = px.r.toInt().clamp(0, 255);
        rgb[o + 1] = px.g.toInt().clamp(0, 255);
        rgb[o + 2] = px.b.toInt().clamp(0, 255);
      }
    }
    return (width: w, height: h, rgbBytes: rgb);
  }

  /// Runs [buildCutoutFromConfidenceMask] on a background isolate (or sync on
  /// Web) so dragging sliders stays smooth at 60fps.
  static Future<BgCutoutData> buildCutoutFromConfidenceMaskAsync({
    required int width,
    required int height,
    required Uint8List rgbBytes,
    required Float32List confidences,
    double sensitivity = 40,
    int featherRadius = 1,
    int edgeTrim = 0,
    bool refineHair = true,
  }) async {
    final req = (
      width: width,
      height: height,
      rgbBytes: rgbBytes,
      confidences: confidences,
      sensitivity: sensitivity,
      featherRadius: featherRadius,
      edgeTrim: edgeTrim,
      refineHair: refineHair,
    );
    if (kIsWeb) return _buildCutoutFromMaskRecord(req);
    return compute(_buildCutoutFromMaskRecord, req);
  }

  static BgCutoutData _buildCutoutFromMaskRecord(
    ({
      int width,
      int height,
      Uint8List rgbBytes,
      Float32List confidences,
      double sensitivity,
      int featherRadius,
      int edgeTrim,
      bool refineHair,
    }) req,
  ) =>
      buildCutoutFromConfidenceMask(
        width: req.width,
        height: req.height,
        rgbBytes: req.rgbBytes,
        confidences: req.confidences,
        sensitivity: req.sensitivity,
        featherRadius: req.featherRadius,
        edgeTrim: req.edgeTrim,
        refineHair: req.refineHair,
      );

  /// Converts a `0.0..1.0` AI subject/person confidence map (from ML Kit) into
  /// a clean, hair-matted [BgCutoutData] mask so `Subject Fit`, `Edge`, `Trim`,
  /// and `Hair Refine` respond instantaneously without re-running the model.
  static BgCutoutData buildCutoutFromConfidenceMask({
    required int width,
    required int height,
    required Uint8List rgbBytes,
    required Float32List confidences,
    double sensitivity = 40,
    int featherRadius = 1,
    int edgeTrim = 0,
    bool refineHair = true,
  }) {
    final n = width * height;
    final alpha = Uint8List(n);
    // Higher sensitivity ("Subject Fit") retains more soft hair/edge pixels;
    // lower sensitivity tightens the silhouette to shave off halo background.
    final center = (0.86 - sensitivity.clamp(0.0, 100.0) * 0.0058).clamp(0.20, 0.86);
    const halfBand = 0.14;
    final lo = (center - halfBand).clamp(0.0, 1.0);
    final hi = (center + halfBand).clamp(0.01, 1.0);
    final span = math.max(0.01, hi - lo);

    var bgR = 0.0;
    var bgG = 0.0;
    var bgB = 0.0;
    var bgCnt = 0;

    for (var i = 0; i < n; i++) {
      final c = confidences[i].clamp(0.0, 1.0);
      final int a;
      if (c <= lo) {
        a = 0;
      } else if (c >= hi) {
        a = 255;
      } else {
        // Smoothstep S-curve for crisp body & natural edge falloff.
        final t = ((c - lo) / span).clamp(0.0, 1.0);
        a = ((t * t * (3.0 - 2.0 * t)) * 255.0).round();
      }
      alpha[i] = a;
      if (a == 0 && (i & 7) == 0) {
        final o = i * 3;
        bgR += rgbBytes[o];
        bgG += rgbBytes[o + 1];
        bgB += rgbBytes[o + 2];
        bgCnt++;
      }
    }

    // Drop tiny disconnected background artifacts (lamps, chair corners, etc.)
    // while keeping multi-person shots (>= 8% of primary subject area).
    _dropStrayIslands(alpha, width, height);

    // Optional morphological erode (negative = shave halo) or dilate (positive = restore hair).
    final trim = edgeTrim.clamp(-3, 3);
    if (trim != 0) {
      _morphEdgeTrim(alpha, width, height, trim);
    }

    // If user requested soft blur without hair matting, apply before skip.
    final feather = featherRadius.clamp(0, 4);
    if (!refineHair && feather > 0) {
      _featherAlpha(alpha, width, height, feather);
    } else if (refineHair) {
      // Peel leftover exterior wall/sky halos that sit inside coarse ML Kit
      // masks straight inward up to the real hair/shoulder color boundary.
      _peelExteriorBackgroundHalo(alpha, confidences, rgbBytes, width, height);

      // Wide joint bilateral + local F/B color-line alpha matting snaps blurry
      // segmentation transitions strictly onto high-res RGB hair/clothing edges.
      _refineEdgesWithJointBilateral(alpha, rgbBytes, width, height);

      // Preserve razor-sharp snapped hair strands: only apply a very light
      // anti-alias pass when user explicitly asks for extra softness (Edge >= 2).
      if (feather >= 2) {
        _featherAlpha(alpha, width, height, feather - 1);
      } else if (feather == 1) {
        _antiAliasEdgeOnly(alpha, width, height);
      }
    }

    var removedCount = 0;
    for (var i = 0; i < n; i++) {
      if (alpha[i] < 128) removedCount++;
    }

    final avgBg = bgCnt > 0
        ? [
            (bgR / bgCnt).round().clamp(0, 255),
            (bgG / bgCnt).round().clamp(0, 255),
            (bgB / bgCnt).round().clamp(0, 255),
          ]
        : [255, 255, 255];

    return BgCutoutData(
      width: width,
      height: height,
      rgbBytes: rgbBytes,
      alphaMask: alpha,
      removedRgb: avgBg,
      removedPercent: n > 0 ? (removedCount * 100.0 / n) : 0.0,
    );
  }

  /// Removes the image background and returns a reusable cutout mask + RGB buffer.
  static Future<BgCutoutData> removeBackground(BgRemoveRequest req) async {
    if (kIsWeb) return _removeBackgroundSync(req);
    return compute(_removeBackgroundSync, req);
  }

  /// Composites a cutout over a selected solid color, gradient, scene photo,
  /// or transparent canvas.
  static Future<ImageProcessResult> compose(BgComposeRequest req) async {
    if (kIsWeb) return _composeSync(req);
    return compute(_composeSync, req);
  }

  /// Samples the RGB color at normalized `(nx, ny)` in `[0..1]`.
  static int sampleColorAt(BgCutoutData data, double nx, double ny) {
    final x = (nx.clamp(0.0, 1.0) * (data.width - 1)).round();
    final y = (ny.clamp(0.0, 1.0) * (data.height - 1)).round();
    final o = (y * data.width + x) * 3;
    final r = data.rgbBytes[o];
    final g = data.rgbBytes[o + 1];
    final b = data.rgbBytes[o + 2];
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }

  /// Encodes just the foreground cutout as a transparent PNG for previewing.
  static Uint8List encodeCutoutPreviewPng(
    BgCutoutData data, {
    bool decontaminateEdges = true,
  }) {
    final fg = _buildDecontaminatedForeground(
      data.width,
      data.height,
      data.rgbBytes,
      data.alphaMask,
      data.removedRgb,
      decontaminateEdges: decontaminateEdges,
    );
    return Uint8List.fromList(img.encodePng(fg));
  }

  /// Applies a smooth circular Erase (`alpha -> 0`) or Restore (`alpha -> 255`)
  /// brush stroke directly onto [alphaMask].
  static void applyBrush(
    Uint8List alphaMask,
    int width,
    int height, {
    required double nx,
    required double ny,
    required double radiusNorm,
    required bool erase,
  }) {
    final cx = nx * (width - 1);
    final cy = ny * (height - 1);
    final rPx = math.max(3.0, radiusNorm * math.min(width, height));
    final innerR = rPx * 0.65;
    final x0 = math.max(0, (cx - rPx).floor());
    final x1 = math.min(width - 1, (cx + rPx).ceil());
    final y0 = math.max(0, (cy - rPx).floor());
    final y1 = math.min(height - 1, (cy + rPx).ceil());

    for (var y = y0; y <= y1; y++) {
      final dy = y - cy;
      for (var x = x0; x <= x1; x++) {
        final dx = x - cx;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d > rPx) continue;
        final strength = d <= innerR
            ? 1.0
            : (1.0 - (d - innerR) / math.max(1.0, rPx - innerR)).clamp(0.0, 1.0);
        final idx = y * width + x;
        final cur = alphaMask[idx];
        final target = erase ? 0.0 : 255.0;
        alphaMask[idx] = (cur + (target - cur) * strength).round().clamp(0, 255);
      }
    }
  }

  static BgCutoutData _removeBackgroundSync(BgRemoveRequest req) {
    if (req.bytes.isEmpty) {
      throw const InvalidFileException('Image file is empty.');
    }
    final decoded = img.decodeImage(req.bytes);
    if (decoded == null) {
      throw const InvalidFileException('Unsupported or corrupted image format.');
    }
    var src = img.bakeOrientation(decoded);
    if (req.maxWorkingDim > 0 &&
        math.max(src.width, src.height) > req.maxWorkingDim) {
      final ratio = req.maxWorkingDim / math.max(src.width, src.height);
      src = img.copyResize(
        src,
        width: math.max(16, (src.width * ratio).round()),
        height: math.max(16, (src.height * ratio).round()),
        interpolation: img.Interpolation.average,
      );
    }

    final w = src.width;
    final h = src.height;
    final n = w * h;
    final rgb = Uint8List(n * 3);
    final luma = Float32List(n);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = src.getPixel(x, y);
        final i = y * w + x;
        final o = i * 3;
        final r = px.r.toInt().clamp(0, 255);
        final g = px.g.toInt().clamp(0, 255);
        final b = px.b.toInt().clamp(0, 255);
        rgb[o] = r;
        rgb[o + 1] = g;
        rgb[o + 2] = b;
        luma[i] = 0.299 * r + 0.587 * g + 0.114 * b;
      }
    }

    final alpha = Uint8List(n)..fillRange(0, n, 255);
    final tol = req.tolerance.clamp(6.0, 95.0);
    List<int> removedRgb;

    switch (req.mode) {
      case BgRemovalMode.greenScreen:
        removedRgb = [30, 190, 45];
        for (var i = 0; i < n; i++) {
          final o = i * 3;
          final r = rgb[o];
          final g = rgb[o + 1];
          final b = rgb[o + 2];
          final maxRB = math.max(r, b);
          final greenExcess = g - maxRB;
          final thresh = (95.0 - tol).clamp(14.0, 75.0);
          if (greenExcess > thresh && g > 55) {
            alpha[i] = 0;
          } else if (greenExcess > thresh * 0.55 && g > 50) {
            final t = ((thresh - greenExcess) / (thresh * 0.45)).clamp(0.0, 1.0);
            alpha[i] = (t * 255).round();
          }
        }
      case BgRemovalMode.colorKey:
        final hex = req.targetColorHex ?? _dominantBorderPalette(rgb, w, h).first;
        final tr = (hex >> 16) & 0xFF;
        final tg = (hex >> 8) & 0xFF;
        final tb = hex & 0xFF;
        removedRgb = [tr, tg, tb];
        if (req.connectedOnly) {
          _floodFillRemove(
            rgb,
            luma,
            alpha,
            w,
            h,
            palette: [hex],
            tolerance: tol,
            useEdgeBarrier: true,
          );
        } else {
          final softBand = math.max(8.0, tol * 0.28);
          for (var i = 0; i < n; i++) {
            final o = i * 3;
            final dist = _colorDist(rgb[o], rgb[o + 1], rgb[o + 2], tr, tg, tb);
            if (dist <= tol) {
              alpha[i] = 0;
            } else if (dist <= tol + softBand) {
              alpha[i] = (((dist - tol) / softBand) * 255).round().clamp(0, 255);
            }
          }
        }
      case BgRemovalMode.aiPerson:
      case BgRemovalMode.autoBorder:
        final palette = _dominantBorderPalette(rgb, w, h);
        final primary = palette.first;
        removedRgb = [
          (primary >> 16) & 0xFF,
          (primary >> 8) & 0xFF,
          primary & 0xFF,
        ];
        _floodFillRemove(
          rgb,
          luma,
          alpha,
          w,
          h,
          palette: palette,
          tolerance: tol,
          useEdgeBarrier: true,
        );
        if (req.removeInteriorGaps) {
          final strictTol = tol * 0.62;
          for (var i = 0; i < n; i++) {
            if (alpha[i] == 0) continue;
            final o = i * 3;
            if (_minPaletteDist(rgb[o], rgb[o + 1], rgb[o + 2], palette) <=
                strictTol) {
              // Only clear interior pixels that don't sit on a strong edge.
              final x = i % w;
              final y = i ~/ w;
              if (x > 1 && x < w - 2 && y > 1 && y < h - 2) {
                final grad = (luma[i + 1] - luma[i - 1]).abs() +
                    (luma[i + w] - luma[i - w]).abs();
                if (grad < 28) alpha[i] = 0;
              }
            }
          }
        }
    }

    // Remove isolated tiny foreground speckles (< 0.15% of image area).
    _removeTinySpeckles(alpha, w, h);

    // Optional soft edge feathering.
    final feather = req.featherRadius.clamp(0, 4);
    if (feather > 0) {
      _featherAlpha(alpha, w, h, feather);
    }

    var removedCount = 0;
    for (var i = 0; i < n; i++) {
      if (alpha[i] < 128) removedCount++;
    }

    return BgCutoutData(
      width: w,
      height: h,
      rgbBytes: rgb,
      alphaMask: alpha,
      removedRgb: removedRgb,
      removedPercent: n > 0 ? (removedCount * 100.0 / n) : 0.0,
    );
  }

  /// Samples the outer border ring and extracts up to 4 dominant backdrop colors.
  static List<int> _dominantBorderPalette(Uint8List rgb, int w, int h) {
    final buckets = <int, int>{};
    final bx = math.max(2, (w * 0.05).round());
    final by = math.max(2, (h * 0.05).round());
    for (var y = 0; y < h; y++) {
      final isEdgeY = y < by || y >= h - by;
      final stepX = isEdgeY ? 2 : 1;
      for (var x = 0; x < w; x += stepX) {
        if (!isEdgeY && x >= bx && x < w - bx) continue;
        final o = (y * w + x) * 3;
        final qr = (rgb[o] >> 4) << 4;
        final qg = (rgb[o + 1] >> 4) << 4;
        final qb = (rgb[o + 2] >> 4) << 4;
        final key = 0xFF000000 | (qr << 16) | (qg << 8) | qb;
        buckets[key] = (buckets[key] ?? 0) + 1;
      }
    }
    if (buckets.isEmpty) return [0xFFFFFFFF];
    final sorted = buckets.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final chosen = <int>[];
    for (final e in sorted) {
      final c = e.key;
      final cr = (c >> 16) & 0xFF;
      final cg = (c >> 8) & 0xFF;
      final cb = c & 0xFF;
      final distinct = chosen.every((prev) {
        final pr = (prev >> 16) & 0xFF;
        final pg = (prev >> 8) & 0xFF;
        final pb = prev & 0xFF;
        return _colorDist(cr, cg, cb, pr, pg, pb) > 22;
      });
      if (distinct) chosen.add(c);
      if (chosen.length >= 4) break;
    }
    return chosen.isEmpty ? [0xFFFFFFFF] : chosen;
  }

  static void _floodFillRemove(
    Uint8List rgb,
    Float32List luma,
    Uint8List alpha,
    int w,
    int h, {
    required List<int> palette,
    required double tolerance,
    required bool useEdgeBarrier,
  }) {
    final n = w * h;
    final visited = Uint8List(n);
    final queue = Int32List(n);
    var head = 0;
    var tail = 0;

    void trySeed(int x, int y) {
      final i = y * w + x;
      if (visited[i] == 1) return;
      final o = i * 3;
      if (_minPaletteDist(rgb[o], rgb[o + 1], rgb[o + 2], palette) <=
          tolerance * 1.15) {
        visited[i] = 1;
        alpha[i] = 0;
        queue[tail++] = i;
      }
    }

    for (var x = 0; x < w; x++) {
      trySeed(x, 0);
      trySeed(x, h - 1);
    }
    for (var y = 0; y < h; y++) {
      trySeed(0, y);
      trySeed(w - 1, y);
    }

    final localTol = tolerance * 0.65;
    final dirs = [-1, 1, -w, w];

    while (head < tail) {
      final cur = queue[head++];
      final cx = cur % w;
      final cy = cur ~/ w;
      final co = cur * 3;
      final cr = rgb[co];
      final cg = rgb[co + 1];
      final cb = rgb[co + 2];

      for (final d in dirs) {
        final next = cur + d;
        if (next < 0 || next >= n) continue;
        final nx = next % w;
        final ny = next ~/ w;
        if ((nx - cx).abs() + (ny - cy).abs() != 1) continue;
        if (visited[next] == 1) continue;

        final no = next * 3;
        final nr = rgb[no];
        final ng = rgb[no + 1];
        final nb = rgb[no + 2];

        final pDist = _minPaletteDist(nr, ng, nb, palette);
        final lDist = _colorDist(nr, ng, nb, cr, cg, cb);

        if (useEdgeBarrier && lDist > localTol) continue;
        if (pDist <= tolerance || (lDist <= localTol * 0.55 && pDist <= tolerance * 1.45)) {
          visited[next] = 1;
          alpha[next] = 0;
          queue[tail++] = next;
        }
      }
    }
  }

  /// Drops tiny disconnected foreground speckles so cutouts stay clean.
  static void _removeTinySpeckles(Uint8List alpha, int w, int h) {
    final n = w * h;
    final minArea = math.max(12, (n * 0.0012).round());
    final visited = Uint8List(n);
    final queue = Int32List(n);

    for (var i = 0; i < n; i++) {
      if (alpha[i] < 128 || visited[i] == 1) continue;
      var head = 0;
      var tail = 0;
      queue[tail++] = i;
      visited[i] = 1;

      while (head < tail) {
        final cur = queue[head++];
        final cx = cur % w;
        if (cx > 0) {
          final nb = cur - 1;
          if (visited[nb] == 0 && alpha[nb] >= 128) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (cx < w - 1) {
          final nb = cur + 1;
          if (visited[nb] == 0 && alpha[nb] >= 128) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (cur >= w) {
          final nb = cur - w;
          if (visited[nb] == 0 && alpha[nb] >= 128) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (cur < n - w) {
          final nb = cur + w;
          if (visited[nb] == 0 && alpha[nb] >= 128) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
      }

      if (tail < minArea) {
        for (var k = 0; k < tail; k++) {
          alpha[queue[k]] = 0;
        }
      }
    }
  }

  /// Softens cutout edges using a fast separable box blur strictly near boundaries.
  static void _featherAlpha(Uint8List alpha, int w, int h, int radius) {
    final n = w * h;
    final tmp = Uint8List(n);
    final out = Uint8List(n);
    final span = radius * 2 + 1;

    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        var sum = 0;
        for (var k = -radius; k <= radius; k++) {
          final sx = (x + k).clamp(0, w - 1);
          sum += alpha[row + sx];
        }
        tmp[row + x] = (sum / span).round();
      }
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var sum = 0;
        for (var k = -radius; k <= radius; k++) {
          final sy = (y + k).clamp(0, h - 1);
          sum += tmp[sy * w + x];
        }
        out[y * w + x] = (sum / span).round();
      }
    }

    // Keep solid core opaque so subjects never look washed out.
    for (var i = 0; i < n; i++) {
      if (alpha[i] == 255 && out[i] > 215) {
        alpha[i] = 255;
      } else if (alpha[i] == 0 && out[i] < 24) {
        alpha[i] = 0;
      } else {
        alpha[i] = out[i];
      }
    }
  }

  /// Separable morphological erode (`trim < 0`) or dilate (`trim > 0`) on alpha mask.
  static void _morphEdgeTrim(Uint8List alpha, int w, int h, int trim) {
    final n = w * h;
    final radius = trim.abs().clamp(1, 3);
    final erode = trim < 0;
    final tmp = Uint8List(n);

    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        var best = erode ? 255 : 0;
        for (var k = -radius; k <= radius; k++) {
          final sx = (x + k).clamp(0, w - 1);
          final v = alpha[row + sx];
          if (erode ? v < best : v > best) best = v;
        }
        tmp[row + x] = best;
      }
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var best = erode ? 255 : 0;
        for (var k = -radius; k <= radius; k++) {
          final sy = (y + k).clamp(0, h - 1);
          final v = tmp[sy * w + x];
          if (erode ? v < best : v > best) best = v;
        }
        alpha[y * w + x] = best;
      }
    }
  }

  /// Keeps the primary foreground subject plus any secondary component at least
  /// 8% as large (preserving multi-person shots while removing floating blobs
  /// *and* their soft outer blur rings completely).
  static void _dropStrayIslands(Uint8List alpha, int w, int h) {
    final n = w * h;
    final labels = Int32List(n);
    final sizes = <int>[0]; // 1-indexed component sizes
    final queue = Int32List(n);
    var nextLabel = 1;
    var maxSize = 0;

    for (var i = 0; i < n; i++) {
      if (alpha[i] < 12 || labels[i] != 0) continue;
      var head = 0;
      var tail = 0;
      queue[tail++] = i;
      labels[i] = nextLabel;

      while (head < tail) {
        final cur = queue[head++];
        final cx = cur % w;
        if (cx > 0) {
          final nb = cur - 1;
          if (labels[nb] == 0 && alpha[nb] >= 12) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cx < w - 1) {
          final nb = cur + 1;
          if (labels[nb] == 0 && alpha[nb] >= 12) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cur >= w) {
          final nb = cur - w;
          if (labels[nb] == 0 && alpha[nb] >= 12) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cur < n - w) {
          final nb = cur + w;
          if (labels[nb] == 0 && alpha[nb] >= 12) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
      }

      sizes.add(tail);
      if (tail > maxSize) maxSize = tail;
      nextLabel++;
    }

    if (maxSize == 0) return;
    final keepMin = math.max(24, (maxSize * 0.08).round());
    for (var i = 0; i < n; i++) {
      final lbl = labels[i];
      if (lbl > 0 && sizes[lbl] < keepMin) {
        alpha[i] = 0;
      }
    }
  }

  /// Distance-limited, edge-barrier-protected BFS that peels leftover exterior
  /// wall, sky, or room halo bands trapped inside coarse segmentation masks
  /// directly up to the real high-resolution hair/shoulder boundary.
  ///
  /// Each flood front carries the RGB color of the local exterior background
  /// pixel it entered from (with gentle exponential tracking for smooth wall
  /// lighting gradients) and halts immediately at hair strands, skin, or
  /// clothing edges.
  static void _peelExteriorBackgroundHalo(
    Uint8List alpha,
    Float32List confidences,
    Uint8List rgb,
    int w,
    int h,
  ) {
    final n = w * h;
    // Allow generous peeling only in uncertain transition bands; keep peeling
    // strictly shallow near high-confidence core regions so faces/clothes are safe.
    final coreMaxDepth = (math.max(w, h) / 24).round().clamp(16, 30);
    final edgeMaxDepth = (math.max(w, h) / 13).round().clamp(26, 52);
    final visited = Uint8List(n);
    final depth = Uint8List(n);
    // FROZEN exterior anchor RGB per queued pixel (never drifted!).
    final seedR = Uint8List(n);
    final seedG = Uint8List(n);
    final seedB = Uint8List(n);
    final queue = Int32List(n);
    var head = 0;
    var tail = 0;

    final origAlpha = Uint8List.fromList(alpha);

    // Seed from every foreground boundary pixel that touches original sure exterior,
    // sampling the background anchor color 3px further outward (when inside bounds
    // and also sure exterior) so slight AI under-segmentation never treats a
    // shoulder/hair pixel as "background" and peels inward into the subject.
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final i = row + x;
        if (origAlpha[i] != 0) continue;
        visited[i] = 1;

        for (var k = 0; k < 4; k++) {
          final dx = k == 0 ? 1 : (k == 1 ? -1 : 0);
          final dy = k == 2 ? 1 : (k == 3 ? -1 : 0);
          final nx = x + dx;
          final ny = y + dy;
          if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
          final ni = ny * w + nx;
          if (visited[ni] != 0 || origAlpha[ni] == 0) continue;

          // Step 3px back into sure exterior along the opposite direction.
          final bx = (x - dx * 3).clamp(0, w - 1);
          final by = (y - dy * 3).clamp(0, h - 1);
          final bi = by * w + bx;
          if (origAlpha[bi] != 0) continue;
          final bo = bi * 3;
          final br = rgb[bo];
          final bg = rgb[bo + 1];
          final bb = rgb[bo + 2];

          // Also verify the boundary pixel itself agrees with the exterior anchor.
          final io = i * 3;
          if (_colorDist(rgb[io], rgb[io + 1], rgb[io + 2], br, bg, bb) > 10.0) {
            continue;
          }

          final no = ni * 3;
          final d = _colorDist(rgb[no], rgb[no + 1], rgb[no + 2], br, bg, bb);
          final tol = confidences[ni] < 0.85 ? 13.5 : 10.0;
          if (d <= tol) {
            visited[ni] = 1;
            depth[ni] = 1;
            seedR[ni] = br;
            seedG[ni] = bg;
            seedB[ni] = bb;
            alpha[ni] = 0;
            queue[tail++] = ni;
          }
        }
      }
    }

    while (head < tail) {
      final cur = queue[head++];
      final cd = depth[cur];
      final cx = cur % w;
      final cy = cur ~/ w;
      final co = cur * 3;
      final cr = rgb[co];
      final cg = rgb[co + 1];
      final cb = rgb[co + 2];
      final sr = seedR[cur];
      final sg = seedG[cur];
      final sb = seedB[cur];

      for (var k = 0; k < 4; k++) {
        final nx = cx + (k == 0 ? 1 : (k == 1 ? -1 : 0));
        final ny = cy + (k == 2 ? 1 : (k == 3 ? -1 : 0));
        if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
        final ni = ny * w + nx;
        if (visited[ni] != 0 || alpha[ni] == 0) continue;

        final c = confidences[ni];
        final limit = c < 0.85 ? edgeMaxDepth : coreMaxDepth;
        if (cd >= limit) continue;

        final no = ni * 3;
        final nr = rgb[no];
        final ng = rgb[no + 1];
        final nb = rgb[no + 2];

        final stepDist = _colorDist(nr, ng, nb, cr, cg, cb);
        final seedDist = _colorDist(nr, ng, nb, sr, sg, sb);

        final maxStep = c < 0.82 ? 7.5 : 5.0;
        final maxSeed = c < 0.82 ? 13.5 : 10.0;
        if (stepDist <= maxStep && seedDist <= maxSeed) {
          visited[ni] = 1;
          depth[ni] = cd < 255 ? cd + 1 : 255;
          // Propagate exact frozen exterior anchor RGB so peel NEVER mutates
          // into hair, skin, or clothing hues.
          seedR[ni] = sr;
          seedG[ni] = sg;
          seedB[ni] = sb;
          alpha[ni] = 0;
          queue[tail++] = ni;
        }
      }
    }
  }

  /// Gentle 1px edge anti-alias that keeps hair strands crisp instead of blurring
  /// wide transitions like a box feather does.
  static void _antiAliasEdgeOnly(Uint8List alpha, int w, int h) {
    final orig = Uint8List.fromList(alpha);
    for (var y = 1; y < h - 1; y++) {
      final row = y * w;
      for (var x = 1; x < w - 1; x++) {
        final idx = row + x;
        final a0 = orig[idx];
        final l = orig[idx - 1];
        final r = orig[idx + 1];
        final u = orig[idx - w];
        final d = orig[idx + w];
        final mn = math.min(math.min(l, r), math.min(u, d));
        final mx = math.max(math.max(l, r), math.max(u, d));
        if (mx - mn < 36) continue;
        final avg = (a0 * 4 + l + r + u + d) / 8.0;
        alpha[idx] = avg.round().clamp(0, 255);
      }
    }
  }

  static const List<List<int>> _rayDirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
    [1, 1],
    [-1, 1],
    [1, -1],
    [-1, -1],
  ];

  /// Adaptive wide joint bilateral + Porter-Duff color-line alpha matting.
  ///
  /// 1. Scales neighborhood reach to image resolution (e.g. `radius = 7` on
  ///    960px → 15×15 neighborhood) using dense inner + sparse outer sampling
  ///    so wide 256×256 hair halos are fully bridged at ~4× lower CPU cost.
  /// 2. Falls back to an 8-ray scan (up to 16px) whenever a thick transition
  ///    band lacks either sure foreground (`>=235`) or sure background (`<=20`).
  /// 3. Projects mixed edge colors `C` onto the local `B → F` color line to
  ///    recover wispy hair strands and suppress trapped cream/sky pockets,
  ///    while falling back cleanly to bilateral filtering on low-contrast edges
  ///    (e.g. light shirt on light wall) or distinct hues (skin, gold earrings).
  static void _refineEdgesWithJointBilateral(
    Uint8List alpha,
    Uint8List rgb,
    int w,
    int h,
  ) {
    final orig = Uint8List.fromList(alpha);
    final radius = (math.max(w, h) / 140).round().clamp(4, 7);
    final rayMax = radius * 2 + 2;
    const invTwoColorVar = 1.0 / (2.0 * 22.0 * 22.0);
    final sigmaSpace = math.max(2.6, radius * 0.52);
    final invTwoSpaceVar = 1.0 / (2.0 * sigmaSpace * sigmaSpace);

    // Build dense-inner (<=2px) + sparse-outer (>2px step 2) sample offsets.
    final offsets = <int>[];
    final spatialWeights = <double>[];
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -radius; dx <= radius; dx++) {
        final distSq = dx * dx + dy * dy;
        if (distSq > radius * radius + 1) continue;
        final isInner = dx.abs() <= 2 && dy.abs() <= 2;
        if (!isInner && ((dx.abs() & 1) == 1 || (dy.abs() & 1) == 1)) continue;
        offsets.add(dx);
        offsets.add(dy);
        spatialWeights.add(math.exp(-distSq * invTwoSpaceVar));
      }
    }
    final sampleCount = spatialWeights.length;

    for (var y = 1; y < h - 1; y++) {
      final row = y * w;
      for (var x = 1; x < w - 1; x++) {
        final idx = row + x;
        final a0 = orig[idx];

        // Fast skip: only refine transition pixels or immediate boundary ring.
        var isEdge = a0 > 4 && a0 < 251;
        if (!isEdge) {
          final mn = math.min(
            math.min(orig[idx - 1], orig[idx + 1]),
            math.min(orig[idx - w], orig[idx + w]),
          );
          final mx = math.max(
            math.max(orig[idx - 1], orig[idx + 1]),
            math.max(orig[idx - w], orig[idx + w]),
          );
          isEdge = (mx - mn) > 48;
        }
        if (!isEdge) continue;

        final co = idx * 3;
        final cr = rgb[co].toDouble();
        final cg = rgb[co + 1].toDouble();
        final cb = rgb[co + 2].toDouble();

        var sumW = 0.0;
        var sumA = 0.0;
        var fgR = 0.0, fgG = 0.0, fgB = 0.0, fgW = 0.0;
        var bgR = 0.0, bgG = 0.0, bgB = 0.0, bgW = 0.0;

        for (var s = 0; s < sampleCount; s++) {
          final dx = offsets[s * 2];
          final dy = offsets[s * 2 + 1];
          final nx = (x + dx).clamp(0, w - 1);
          final ny = (y + dy).clamp(0, h - 1);
          final ni = ny * w + nx;
          final no = ni * 3;
          final nr = rgb[no].toDouble();
          final ng = rgb[no + 1].toDouble();
          final nb = rgb[no + 2].toDouble();
          final na = orig[ni];
          final sw = spatialWeights[s];

          if (na >= 235) {
            fgR += nr * sw;
            fgG += ng * sw;
            fgB += nb * sw;
            fgW += sw;
          } else if (na <= 20) {
            bgR += nr * sw;
            bgG += ng * sw;
            bgB += nb * sw;
            bgW += sw;
          }

          final d = _colorDist(cr.round(), cg.round(), cb.round(), nr.round(), ng.round(), nb.round());
          final wt = sw * math.exp(-(d * d) * invTwoColorVar);
          sumW += wt;
          sumA += wt * na;
        }

        // Wide 8-ray fallback when sitting deep inside a wide fuzzy hair halo.
        if (fgW == 0 || bgW == 0) {
          for (final dir in _rayDirs) {
            var foundF = fgW > 0;
            var foundB = bgW > 0;
            for (var step = radius + 1; step <= rayMax; step += 2) {
              if (foundF && foundB) break;
              final nx = x + dir[0] * step;
              final ny = y + dir[1] * step;
              if (nx < 0 || nx >= w || ny < 0 || ny >= h) break;
              final ni = ny * w + nx;
              final na = orig[ni];
              final no = ni * 3;
              if (!foundF && na >= 235) {
                fgR += rgb[no];
                fgG += rgb[no + 1];
                fgB += rgb[no + 2];
                fgW += 1.0;
                foundF = true;
              } else if (!foundB && na <= 20) {
                bgR += rgb[no];
                bgG += rgb[no + 1];
                bgB += rgb[no + 2];
                bgW += 1.0;
                foundB = true;
              }
            }
          }
        }

        var refined = sumW > 0 ? (sumA / sumW) : a0.toDouble();

        if (fgW > 0 && bgW > 0) {
          final fR = fgR / fgW;
          final fG = fgG / fgW;
          final fB = fgB / fgW;
          final bR = bgR / bgW;
          final bG = bgG / bgW;
          final bB = bgB / bgW;

          final dFB = _colorDist(
            fR.round(),
            fG.round(),
            fB.round(),
            bR.round(),
            bG.round(),
            bB.round(),
          );
          final dFg = _colorDist(
            cr.round(),
            cg.round(),
            cb.round(),
            fR.round(),
            fG.round(),
            fB.round(),
          );
          final dBg = _colorDist(
            cr.round(),
            cg.round(),
            cb.round(),
            bR.round(),
            bG.round(),
            bB.round(),
          );

          // Strong contrast between local hair/subject and local wall/sky:
          // apply Porter-Duff color-line alpha matting.
          if (dFB >= 16.0) {
            final vR = fR - bR;
            final vG = fG - bG;
            final vB = fB - bB;
            final denom = vR * vR + vG * vG + vB * vB;
            if (denom > 1.0) {
              final t = (((cr - bR) * vR + (cg - bG) * vG + (cb - bB) * vB) /
                      denom)
                  .clamp(0.0, 1.0);
              final projR = bR + vR * t;
              final projG = bG + vG * t;
              final projB = bB + vB * t;
              final resid = _colorDist(
                cr.round(),
                cg.round(),
                cb.round(),
                projR.round(),
                projG.round(),
                projB.round(),
              );

              if (dBg < 9.5 && dFg > 24.0 && refined < 215) {
                // Trapped wall/sky pocket between curls -> suppress cleanly.
                refined = 0.0;
              } else if (dBg + 6.0 < dFg && resid < dFB * 0.45 && refined < 220) {
                // Mostly background blend -> pull smoothly toward color-line alpha.
                final estA = t * 255.0;
                final lineWeight = (1.0 - resid / (dFB * 0.55)).clamp(0.25, 0.78);
                refined = refined * (1.0 - lineWeight) + estA * lineWeight;
                if (refined < 34) refined = 0.0;
              } else if (dFg + 8.0 < dBg && resid < dFB * 0.45 && refined > 42) {
                // Mostly hair/subject strand -> preserve crisp wispy strand.
                final estA = math.max(refined, t * 255.0);
                final lineWeight = (1.0 - resid / (dFB * 0.55)).clamp(0.25, 0.72);
                refined = refined * (1.0 - lineWeight) + estA * lineWeight;
              } else if (resid < dFB * 0.30) {
                // Clean linear mix right on the hair/background edge.
                refined = refined * 0.42 + (t * 255.0) * 0.58;
              }
            }
          }
        }

        alpha[idx] = refined.round().clamp(0, 255);
      }
    }
  }

  /// Builds an RGBA foreground cutout using inverse-compositing color
  /// decontamination (`U = (C - (1 - a) * B) / a`) blended with the nearest
  /// sure foreground color `F` across a wide adaptive search window, removing
  /// white, cream, or green edge halos around wispy hair on any backdrop.
  static img.Image _buildDecontaminatedForeground(
    int w,
    int h,
    Uint8List rgbBytes,
    Uint8List alphaMask,
    List<int> fallbackBgRgb, {
    bool decontaminateEdges = true,
  }) {
    final fg = img.Image(width: w, height: h, numChannels: 4);
    final sr = fallbackBgRgb[0].toDouble();
    final sg = fallbackBgRgb[1].toDouble();
    final sb = fallbackBgRgb[2].toDouble();
    final n = w * h;
    final radius = (math.max(w, h) / 140).round().clamp(4, 7);
    final rayMax = radius * 2 + 4;

    // Sparse-outer + dense-inner lookup for fast wide search.
    final offsets = <int>[];
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -radius; dx <= radius; dx++) {
        if (dx == 0 && dy == 0) continue;
        final dSq = dx * dx + dy * dy;
        if (dSq > radius * radius + 1) continue;
        final isInner = dx.abs() <= 2 && dy.abs() <= 2;
        if (!isInner && ((dx.abs() & 1) == 1 || (dy.abs() & 1) == 1)) continue;
        offsets.add(dx);
        offsets.add(dy);
      }
    }

    for (var i = 0; i < n; i++) {
      final a = alphaMask[i];
      final o = i * 3;
      var r = rgbBytes[o].toDouble();
      var g = rgbBytes[o + 1].toDouble();
      var b = rgbBytes[o + 2].toDouble();

      if (decontaminateEdges && a > 0 && a < 244) {
        final x = i % w;
        final y = i ~/ w;
        var fR = 0.0, fG = 0.0, fB = 0.0, fCnt = 0;
        var bR = 0.0, bG = 0.0, bB = 0.0, bCnt = 0;

        for (var k = 0; k < offsets.length; k += 2) {
          final nx = x + offsets[k];
          final ny = y + offsets[k + 1];
          if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
          final ni = ny * w + nx;
          final na = alphaMask[ni];
          final no = ni * 3;
          if (na >= 235) {
            fR += rgbBytes[no];
            fG += rgbBytes[no + 1];
            fB += rgbBytes[no + 2];
            fCnt++;
          } else if (na <= 20) {
            bR += rgbBytes[no];
            bG += rgbBytes[no + 1];
            bB += rgbBytes[no + 2];
            bCnt++;
          }
        }

        if (fCnt == 0 || bCnt == 0) {
          for (final dir in _rayDirs) {
            var foundF = fCnt > 0;
            var foundB = bCnt > 0;
            for (var step = radius + 1; step <= rayMax; step += 2) {
              if (foundF && foundB) break;
              final nx = x + dir[0] * step;
              final ny = y + dir[1] * step;
              if (nx < 0 || nx >= w || ny < 0 || ny >= h) break;
              final ni = ny * w + nx;
              final na = alphaMask[ni];
              final no = ni * 3;
              if (!foundF && na >= 235) {
                fR += rgbBytes[no];
                fG += rgbBytes[no + 1];
                fB += rgbBytes[no + 2];
                fCnt++;
                foundF = true;
              } else if (!foundB && na <= 20) {
                bR += rgbBytes[no];
                bG += rgbBytes[no + 1];
                bB += rgbBytes[no + 2];
                bCnt++;
                foundB = true;
              }
            }
          }
        }

        final aF = a / 255.0;
        final bgMeanR = bCnt > 0 ? bR / bCnt : sr;
        final bgMeanG = bCnt > 0 ? bG / bCnt : sg;
        final bgMeanB = bCnt > 0 ? bB / bCnt : sb;

        if (fCnt > 0) {
          final fgMeanR = fR / fCnt;
          final fgMeanG = fG / fCnt;
          final fgMeanB = fB / fCnt;
          final dFB = _colorDist(
            fgMeanR.round(),
            fgMeanG.round(),
            fgMeanB.round(),
            bgMeanR.round(),
            bgMeanG.round(),
            bgMeanB.round(),
          );
          if (dFB >= 16.0 && aF > 0.08) {
            // Inverse Porter-Duff unmix removes trapped wall/sky color from hair.
            final invA = 1.0 / math.max(aF, 0.28);
            final oneMinus = 1.0 - aF;
            final uR = ((r - oneMinus * bgMeanR) * invA).clamp(0.0, 255.0);
            final uG = ((g - oneMinus * bgMeanG) * invA).clamp(0.0, 255.0);
            final uB = ((b - oneMinus * bgMeanB) * invA).clamp(0.0, 255.0);
            // At very low alpha rely strongly on sure foreground RGB to avoid noise.
            final fgBlend = (1.0 - aF).clamp(0.15, 0.85);
            r = uR * (1.0 - fgBlend) + fgMeanR * fgBlend;
            g = uG * (1.0 - fgBlend) + fgMeanG * fgBlend;
            b = uB * (1.0 - fgBlend) + fgMeanB * fgBlend;
          } else {
            final blend = ((244 - a) / 244.0).clamp(0.0, 0.88);
            r = r * (1.0 - blend) + fgMeanR * blend;
            g = g * (1.0 - blend) + fgMeanG * blend;
            b = b * (1.0 - blend) + fgMeanB * blend;
          }
        } else {
          final pull = ((244 - a) / 244.0) * 0.45;
          r = ((r - bgMeanR * pull) / (1.0 - pull)).clamp(0.0, 255.0);
          g = ((g - bgMeanG * pull) / (1.0 - pull)).clamp(0.0, 255.0);
          b = ((b - bgMeanB * pull) / (1.0 - pull)).clamp(0.0, 255.0);
        }
      }

      fg.setPixelRgba(
        i % w,
        i ~/ w,
        r.round().clamp(0, 255),
        g.round().clamp(0, 255),
        b.round().clamp(0, 255),
        a,
      );
    }
    return fg;
  }

  static double _minPaletteDist(int r, int g, int b, List<int> palette) {
    var best = double.infinity;
    for (final c in palette) {
      final d = _colorDist(r, g, b, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF);
      if (d < best) best = d;
    }
    return best;
  }

  /// Weighted perceptual RGB distance (approximates human sensitivity across R/G/B).
  static double _colorDist(int r1, int g1, int b1, int r2, int g2, int b2) {
    final rMean = (r1 + r2) * 0.5;
    final dr = (r1 - r2).toDouble();
    final dg = (g1 - g2).toDouble();
    final db = (b1 - b2).toDouble();
    final wr = 2.0 + rMean / 256.0;
    const wg = 4.0;
    final wb = 2.0 + (255.0 - rMean) / 256.0;
    return math.sqrt(wr * dr * dr + wg * dg * dg + wb * db * db) * 0.35;
  }

  static ImageProcessResult _composeSync(BgComposeRequest req) {
    final w = req.width;
    final h = req.height;

    final fg = _buildDecontaminatedForeground(
      w,
      h,
      req.rgbBytes,
      req.alphaMask,
      req.spillRgb,
    );

    if (req.kind == BgReplacementKind.transparent) {
      final png = Uint8List.fromList(img.encodePng(fg));
      return ImageProcessResult(
        bytes: png,
        width: w,
        height: h,
        originalBytes: req.rgbBytes.length,
        outputBytes: png.length,
        qualityUsed: 100,
      );
    }

    // Build background canvas matching cutout dimensions.
    final canvas = img.Image(width: w, height: h, numChannels: 4);
    switch (req.kind) {
      case BgReplacementKind.solid:
        final c = req.solidColorHex ?? 0xFFFFFFFF;
        img.fill(
          canvas,
          color: img.ColorRgba8(
            (c >> 16) & 0xFF,
            (c >> 8) & 0xFF,
            c & 0xFF,
            255,
          ),
        );
      case BgReplacementKind.gradient:
        final stops = req.gradientHexes ?? const [0xFFF8FAFC, 0xFFCBD5E1];
        final c1 = stops.first;
        final c2 = stops.last;
        final r1 = (c1 >> 16) & 0xFF;
        final g1 = (c1 >> 8) & 0xFF;
        final b1 = c1 & 0xFF;
        final r2 = (c2 >> 16) & 0xFF;
        final g2 = (c2 >> 8) & 0xFF;
        final b2 = c2 & 0xFF;
        final denom = math.max(1, w + h - 2).toDouble();
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final t = (x + y) / denom;
            canvas.setPixelRgba(
              x,
              y,
              (r1 + (r2 - r1) * t).round(),
              (g1 + (g2 - g1) * t).round(),
              (b1 + (b2 - b1) * t).round(),
              255,
            );
          }
        }
      case BgReplacementKind.assetImage:
      case BgReplacementKind.customImage:
        final bgBytes = req.backgroundImageBytes;
        img.Image? bg = bgBytes != null ? img.decodeImage(bgBytes) : null;
        if (bg == null) {
          img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));
        } else {
          bg = img.bakeOrientation(bg);
          final scale = math.max(w / bg.width, h / bg.height);
          final sw = math.max(w, (bg.width * scale).round());
          final sh = math.max(h, (bg.height * scale).round());
          final resized = img.copyResize(
            bg,
            width: sw,
            height: sh,
            interpolation: img.Interpolation.average,
          );
          final ox = ((sw - w) / 2).round().clamp(0, sw - w);
          final oy = ((sh - h) / 2).round().clamp(0, sh - h);
          var cropped = img.copyCrop(resized, x: ox, y: oy, width: w, height: h);
          if (req.backgroundBlurRadius > 0) {
            cropped = img.gaussianBlur(
              cropped,
              radius: req.backgroundBlurRadius.clamp(1, 18),
            );
          }
          img.compositeImage(canvas, cropped);
        }
      case BgReplacementKind.transparent:
        break;
    }

    // Transform foreground subject (scale + drag offset).
    final scale = req.subjectScale.clamp(0.45, 1.8);
    final scaledFg = (scale - 1.0).abs() > 0.01
        ? img.copyResize(
            fg,
            width: math.max(16, (w * scale).round()),
            height: math.max(16, (h * scale).round()),
            interpolation: img.Interpolation.linear,
          )
        : fg;
    final dstX =
        ((w - scaledFg.width) / 2 + req.offsetXNorm * w).round();
    final dstY =
        ((h - scaledFg.height) / 2 + req.offsetYNorm * h).round();

    if (req.addDropShadow) {
      final shadow = img.Image(
        width: scaledFg.width,
        height: scaledFg.height,
        numChannels: 4,
      );
      for (var y = 0; y < scaledFg.height; y++) {
        for (var x = 0; x < scaledFg.width; x++) {
          final a = scaledFg.getPixel(x, y).a.toInt();
          if (a > 0) {
            shadow.setPixelRgba(x, y, 0, 0, 0, (a * 0.32).round());
          }
        }
      }
      final blurredShadow = img.gaussianBlur(shadow, radius: 6);
      img.compositeImage(
        canvas,
        blurredShadow,
        dstX: dstX + 8,
        dstY: dstY + 12,
      );
    }

    img.compositeImage(canvas, scaledFg, dstX: dstX, dstY: dstY);

    final encoded = req.outputAsJpg
        ? Uint8List.fromList(img.encodeJpg(canvas, quality: 92))
        : Uint8List.fromList(img.encodePng(canvas));
    return ImageProcessResult(
      bytes: encoded,
      width: w,
      height: h,
      originalBytes: req.rgbBytes.length,
      outputBytes: encoded.length,
      qualityUsed: req.outputAsJpg ? 92 : 100,
    );
  }
}
