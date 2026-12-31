import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:office360/core/processing/background_remover_engine.dart';

Uint8List _makeSubjectOnBg({
  int width = 120,
  int height = 120,
  required img.ColorRgb8 bg,
  required img.ColorRgb8 fg,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: bg);
  img.fillRect(
    image,
    x1: width ~/ 3,
    y1: height ~/ 4,
    x2: (width * 2) ~/ 3,
    y2: (height * 3) ~/ 4,
    color: fg,
  );
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('BackgroundRemoverEngine segmentation', () {
    test('Smart Auto removes white border background while keeping subject opaque', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(248, 248, 248),
        fg: img.ColorRgb8(30, 80, 190),
      );
      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, mode: BgRemovalMode.autoBorder, tolerance: 30),
      );

      expect(cutout.removedPercent, greaterThan(45));
      expect(cutout.alphaMask[0], 0); // top-left corner removed
      final centerIdx = (cutout.height ~/ 2) * cutout.width + (cutout.width ~/ 2);
      expect(cutout.alphaMask[centerIdx], 255); // subject preserved
    });

    test('Green Screen removes chroma green background cleanly', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(20, 210, 40),
        fg: img.ColorRgb8(210, 70, 50),
      );
      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, mode: BgRemovalMode.greenScreen, tolerance: 35),
      );

      expect(cutout.alphaMask[0], 0);
      final centerIdx = (cutout.height ~/ 2) * cutout.width + (cutout.width ~/ 2);
      expect(cutout.alphaMask[centerIdx], 255);
    });

    test('Tap Color (colorKey) samples and removes targeted color', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(200, 30, 40),
        fg: img.ColorRgb8(25, 45, 70),
      );
      final base = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, mode: BgRemovalMode.autoBorder, tolerance: 10),
      );
      final sampledHex = BackgroundRemoverEngine.sampleColorAt(base, 0.05, 0.05);

      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(
          bytes: png,
          mode: BgRemovalMode.colorKey,
          targetColorHex: sampledHex,
          tolerance: 25,
          featherRadius: 0,
        ),
      );
      expect(cutout.alphaMask[0], 0);
      final centerIdx = (cutout.height ~/ 2) * cutout.width + (cutout.width ~/ 2);
      expect(cutout.alphaMask[centerIdx], 255);
    });

    test('Manual Erase and Restore brush update alpha mask cleanly', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(255, 255, 255),
        fg: img.ColorRgb8(20, 30, 100),
      );
      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, featherRadius: 0),
      );
      final centerIdx = (cutout.height ~/ 2) * cutout.width + (cutout.width ~/ 2);
      expect(cutout.alphaMask[centerIdx], 255);

      BackgroundRemoverEngine.applyBrush(
        cutout.alphaMask,
        cutout.width,
        cutout.height,
        nx: 0.5,
        ny: 0.5,
        radiusNorm: 0.12,
        erase: true,
      );
      expect(cutout.alphaMask[centerIdx], 0);

      BackgroundRemoverEngine.applyBrush(
        cutout.alphaMask,
        cutout.width,
        cutout.height,
        nx: 0.5,
        ny: 0.5,
        radiusNorm: 0.12,
        erase: false,
      );
      expect(cutout.alphaMask[centerIdx], 255);
    });
  });

  group('BackgroundRemoverEngine compositing & presets', () {
    test('composes transparent PNG and solid White, Red, and Green backgrounds', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(250, 250, 250),
        fg: img.ColorRgb8(40, 60, 140),
      );
      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, featherRadius: 0),
      );

      // Transparent PNG
      final trans = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: cutout.width,
          height: cutout.height,
          rgbBytes: cutout.rgbBytes,
          alphaMask: cutout.alphaMask,
          spillRgb: cutout.removedRgb,
          kind: BgReplacementKind.transparent,
        ),
      );
      final decTrans = img.decodePng(trans.bytes)!;
      expect(decTrans.getPixel(2, 2).a.toInt(), 0);
      expect(decTrans.getPixel(60, 60).a.toInt(), 255);

      // Solid Red
      final red = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: cutout.width,
          height: cutout.height,
          rgbBytes: cutout.rgbBytes,
          alphaMask: cutout.alphaMask,
          spillRgb: cutout.removedRgb,
          kind: BgReplacementKind.solid,
          solidColorHex: 0xFFDC2626,
          outputAsJpg: true,
        ),
      );
      final decRed = img.decodeJpg(red.bytes)!;
      final cornerRed = decRed.getPixel(2, 2);
      expect(cornerRed.r.toInt(), greaterThan(190));
      expect(cornerRed.g.toInt(), lessThan(65));

      // Solid Green
      final green = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: cutout.width,
          height: cutout.height,
          rgbBytes: cutout.rgbBytes,
          alphaMask: cutout.alphaMask,
          spillRgb: cutout.removedRgb,
          kind: BgReplacementKind.solid,
          solidColorHex: 0xFF16A34A,
          outputAsJpg: true,
        ),
      );
      final decGreen = img.decodeJpg(green.bytes)!;
      final cornerGreen = decGreen.getPixel(2, 2);
      expect(cornerGreen.g.toInt(), greaterThan(135));
      expect(cornerGreen.r.toInt(), lessThan(65));

      // Solid White
      final white = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: cutout.width,
          height: cutout.height,
          rgbBytes: cutout.rgbBytes,
          alphaMask: cutout.alphaMask,
          spillRgb: cutout.removedRgb,
          kind: BgReplacementKind.solid,
          solidColorHex: 0xFFFFFFFF,
          outputAsJpg: true,
        ),
      );
      final decWhite = img.decodeJpg(white.bytes)!;
      final cornerWhite = decWhite.getPixel(2, 2);
      expect(cornerWhite.r.toInt(), greaterThan(240));
      expect(cornerWhite.g.toInt(), greaterThan(240));
      expect(cornerWhite.b.toInt(), greaterThan(240));
    });

    test('composes over bundled landscape asset with blur and drop shadow', () async {
      final png = _makeSubjectOnBg(
        bg: img.ColorRgb8(250, 250, 250),
        fg: img.ColorRgb8(40, 60, 140),
      );
      final cutout = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(bytes: png, featherRadius: 1),
      );
      final landscapeBytes =
          await File('assets/backgrounds/mountain_sunset.jpg').readAsBytes();

      final composed = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: cutout.width,
          height: cutout.height,
          rgbBytes: cutout.rgbBytes,
          alphaMask: cutout.alphaMask,
          spillRgb: cutout.removedRgb,
          kind: BgReplacementKind.assetImage,
          backgroundImageBytes: landscapeBytes,
          backgroundBlurRadius: 4,
          addDropShadow: true,
          subjectScale: 0.9,
          outputAsJpg: true,
        ),
      );

      final dec = img.decodeJpg(composed.bytes);
      expect(dec, isNotNull);
      expect(dec!.width, cutout.width);
      expect(dec.height, cutout.height);
    });

    test('all bundled landscape and apartment backdrop assets exist and decode', () async {
      final allScenes = [
        ...BgBackdropPreset.landscapes,
        ...BgBackdropPreset.apartments,
      ];
      expect(allScenes.length, 8);
      for (final preset in allScenes) {
        final file = File(preset.assetPath!);
        expect(file.existsSync(), isTrue, reason: 'Missing ${preset.assetPath}');
        final decoded = img.decodeJpg(await file.readAsBytes());
        expect(decoded, isNotNull, reason: 'Unreadable ${preset.assetPath}');
      }
    });

    test('decodeWorkingRgb and buildCutoutFromConfidenceMask handle AI person masks', () async {
      final png = _makeSubjectOnBg(
        width: 100,
        height: 100,
        bg: img.ColorRgb8(180, 175, 165),
        fg: img.ColorRgb8(45, 75, 130),
      );
      final working = await BackgroundRemoverEngine.decodeWorkingRgb(png);
      expect(working.width, 100);
      expect(working.height, 100);
      expect(working.rgbBytes.length, 100 * 100 * 3);

      // Synthetic AI person confidence map: background=0.05, soft hair=0.52, body=0.96.
      final conf = Float32List(100 * 100);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          final idx = y * 100 + x;
          if (x >= 35 && x <= 65 && y >= 25 && y <= 85) {
            conf[idx] = 0.96;
          } else if (x >= 30 && x <= 70 && y >= 20 && y <= 88) {
            conf[idx] = 0.52;
          } else {
            conf[idx] = 0.05;
          }
        }
      }

      final tight = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 15,
        featherRadius: 0,
        refineHair: false,
      );
      final soft = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 80,
        featherRadius: 0,
        refineHair: false,
      );

      // Corner background removed in both; person core opaque in both.
      expect(tight.alphaMask[0], 0);
      expect(soft.alphaMask[0], 0);
      expect(tight.alphaMask[50 * 100 + 50], 255);
      expect(soft.alphaMask[50 * 100 + 50], 255);

      // Higher sensitivity ("Subject Fit") retains more of the soft edge (0.52).
      expect(soft.alphaMask[50 * 100 + 32], greaterThan(tight.alphaMask[50 * 100 + 32]));
      expect(soft.removedPercent, lessThan(tight.removedPercent));

      // Verify edgeTrim erodes (-2) and dilates (+2) cleanly.
      final eroded = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 45,
        featherRadius: 0,
        edgeTrim: -2,
        refineHair: false,
      );
      final dilated = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 45,
        featherRadius: 0,
        edgeTrim: 2,
        refineHair: false,
      );
      expect(eroded.removedPercent, greaterThan(dilated.removedPercent));
    });

    test('refineHair suppresses bright wall-colored halo pixels around dark hair', () async {
      // Dark hair subject (35,30,28) on bright white wall (245,245,242).
      final png = _makeSubjectOnBg(
        width: 100,
        height: 100,
        bg: img.ColorRgb8(245, 245, 242),
        fg: img.ColorRgb8(35, 30, 28),
      );
      final working = await BackgroundRemoverEngine.decodeWorkingRgb(png);

      // Coarse ML Kit mask accidentally extends 3px into the white wall around the head.
      final coarse = Float32List(100 * 100);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          final i = y * 100 + x;
          final inFg = x >= 33 && x <= 66 && y >= 25 && y <= 75;
          final inHalo = x >= 30 && x <= 69 && y >= 22 && y <= 78;
          coarse[i] = inFg ? 0.96 : (inHalo ? 0.62 : 0.04);
        }
      }

      final unrefined = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: coarse,
        sensitivity: 45,
        featherRadius: 0,
        refineHair: false,
      );
      final refined = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 100,
        height: 100,
        rgbBytes: working.rgbBytes,
        confidences: coarse,
        sensitivity: 45,
        featherRadius: 0,
        refineHair: true,
      );

      // Halo pixel on white wall (x=31, y=50) should be heavily suppressed after refinement,
      // while real dark hair pixel (x=35, y=50) remains opaque.
      expect(
        refined.alphaMask[50 * 100 + 31],
        lessThan(unrefined.alphaMask[50 * 100 + 31]),
      );
      expect(refined.alphaMask[50 * 100 + 35], greaterThan(220));
    });

    test('dropStrayIslands removes disconnected blob and its soft blur ring', () async {
      final png = _makeSubjectOnBg(
        width: 120,
        height: 120,
        bg: img.ColorRgb8(240, 240, 238),
        fg: img.ColorRgb8(40, 40, 45),
      );
      final working = await BackgroundRemoverEngine.decodeWorkingRgb(png);

      final conf = Float32List(120 * 120);
      for (var y = 0; y < 120; y++) {
        for (var x = 0; x < 120; x++) {
          final i = y * 120 + x;
          // Primary subject (large centered block)
          if (x >= 35 && x <= 85 && y >= 25 && y <= 95) {
            conf[i] = 0.96;
          } else if (x >= 8 && x <= 14 && y >= 8 && y <= 14) {
            // Disconnected small false-positive core
            conf[i] = 0.90;
          } else if (x >= 5 && x <= 17 && y >= 5 && y <= 17) {
            // Soft outer blur ring around the disconnected artifact
            conf[i] = 0.42;
          } else {
            conf[i] = 0.02;
          }
        }
      }

      final res = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 120,
        height: 120,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 50,
        featherRadius: 0,
        refineHair: true,
      );

      // Entire disconnected blob AND its faint outer blur ring are gone.
      expect(res.alphaMask[11 * 120 + 11], 0);
      expect(res.alphaMask[6 * 120 + 6], 0);
      // Primary subject stays completely opaque.
      expect(res.alphaMask[60 * 120 + 60], 255);
    });

    test('wide exterior wall halo peels cleanly without drifting into face or shirt', () async {
      final image = img.Image(width: 120, height: 120);
      img.fill(image, color: img.ColorRgb8(210, 206, 198)); // cream wall
      // Person silhouette: dark hair on top, warm skin face, light gray shirt below
      img.fillRect(image, x1: 42, y1: 25, x2: 78, y2: 45, color: img.ColorRgb8(30, 26, 24));
      img.fillRect(image, x1: 44, y1: 46, x2: 76, y2: 68, color: img.ColorRgb8(195, 148, 120));
      img.fillRect(image, x1: 36, y1: 69, x2: 84, y2: 105, color: img.ColorRgb8(165, 168, 174));
      final png = Uint8List.fromList(img.encodePng(image));
      final working = await BackgroundRemoverEngine.decodeWorkingRgb(png);

      // Coarse mask mistakenly marks a wide 12px cream wall halo as solid foreground (0.95).
      final conf = Float32List(120 * 120);
      for (var y = 0; y < 120; y++) {
        for (var x = 0; x < 120; x++) {
          final insideWide = x >= 24 && x <= 96 && y >= 14 && y <= 108;
          conf[y * 120 + x] = insideWide ? 0.95 : 0.02;
        }
      }

      final res = BackgroundRemoverEngine.buildCutoutFromConfidenceMask(
        width: 120,
        height: 120,
        rgbBytes: working.rgbBytes,
        confidences: conf,
        sensitivity: 42,
        featherRadius: 1,
        refineHair: true,
      );

      // Wide wall halo (x=32, y=35) is peeled cleanly away.
      expect(res.alphaMask[35 * 120 + 32], 0);
      // Hair, face skin, and light gray shirt cores remain 100% solid.
      expect(res.alphaMask[35 * 120 + 60], 255);
      expect(res.alphaMask[56 * 120 + 60], 255);
      expect(res.alphaMask[85 * 120 + 60], 255);
    });
  });
}
