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
  });
}
