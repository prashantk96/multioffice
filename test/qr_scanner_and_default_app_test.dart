import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/core/widgets/default_app_prompt.dart';
import 'package:office360/features/file_manager/controllers/file_manager_controller.dart';
import 'package:office360/features/qr_barcode/domain/qr_payload_parser.dart';
import 'package:office360/features/qr_barcode/presentation/qr_barcode_view.dart';
import 'package:office360/features/settings/controllers/settings_controller.dart';
import 'package:office360/features/settings/presentation/settings_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
    tempDir = await Directory.systemTemp.createTemp('office360_qr_default_test_');
    final db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    final storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');
    Get.put<LocalDbService>(db, permanent: true);
    Get.put<FileStorageService>(storage, permanent: true);
    Get.put<SettingsController>(SettingsController(db, storage), permanent: true);
    Get.put<FileManagerController>(
      FileManagerController(db, storage),
      permanent: true,
    );
  });

  tearDown(() async {
    if (Get.isRegistered<LocalDbService>()) {
      await Get.find<LocalDbService>().close();
    }
    Get.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('QrPayloadParser', () {
    test('parses UPI payment payload with payee, ID, and amount', () {
      final p = QrPayloadParser.parse(
        'upi://pay?pa=office@okicici&pn=Office%20Store&am=250&tn=Invoice',
      );
      expect(p.kind, ScannedPayloadKind.upi);
      expect(p.isLaunchable, isTrue);
      expect(p.title, 'Office Store');
      expect(p.details['UPI ID'], 'office@okicici');
      expect(p.details['Amount'], '₹250');
    });

    test('parses Wi-Fi, vCard, URL, email, phone, WhatsApp, barcode, and text', () {
      final wifi = QrPayloadParser.parse('WIFI:T:WPA;S:MyOffice;P:secret123;;');
      expect(wifi.kind, ScannedPayloadKind.wifi);
      expect(wifi.details['Network (SSID)'], 'MyOffice');
      expect(wifi.details['Password'], 'secret123');
      expect(wifi.isLaunchable, isFalse);

      final vcard = QrPayloadParser.parse(
        'BEGIN:VCARD\nVERSION:3.0\nFN:Asha Rao\nTEL:+919999999999\nEMAIL:asha@example.com\nEND:VCARD',
      );
      expect(vcard.kind, ScannedPayloadKind.vcard);
      expect(vcard.details['Name'], 'Asha Rao');
      expect(vcard.details['Phone'], '+919999999999');

      expect(QrPayloadParser.parse('https://example.com').kind, ScannedPayloadKind.url);
      expect(QrPayloadParser.parse('mailto:a@b.com?subject=Hi').kind, ScannedPayloadKind.email);
      expect(QrPayloadParser.parse('tel:+911234567890').kind, ScannedPayloadKind.phone);
      expect(QrPayloadParser.parse('https://wa.me/911234567890').kind, ScannedPayloadKind.whatsapp);
      expect(QrPayloadParser.parse('8901234567890', isBarcode: true).kind, ScannedPayloadKind.barcode);
      expect(QrPayloadParser.parse('Hello world').kind, ScannedPayloadKind.text);
    });
  });

  testWidgets('QrBarcodeView renders Scan tab fallback cleanly alongside Maker, Barcode, and History', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const GetMaterialApp(home: QrBarcodeView()));
    await tester.pumpAndSettle();

    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('QR Maker'), findsOneWidget);
    expect(find.text('Barcode'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Scan from Gallery'), findsOneWidget);

    await tester.tap(find.text('QR Maker'));
    await tester.pumpAndSettle();
    expect(find.text('Save PNG'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Scanned and generated'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('DefaultAppPrompt displays all 6 supported categories and persists Dont Ask Again', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => DefaultAppPrompt.show(ctx, showDontAskAgain: true),
              child: const Text('Prompt'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Prompt'));
    await tester.pumpAndSettle();

    expect(find.text('Set Office360 as Default'), findsOneWidget);
    expect(find.text('PDF Reader & Editor'), findsOneWidget);
    expect(find.text('Word Document Editor'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Text Utilities'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Spreadsheet Editor'), findsOneWidget);
    expect(find.text('Text Utilities'), findsOneWidget);
    expect(find.text('Open Default Settings'), findsOneWidget);

    await tester.tap(find.text("Don't Ask Again"));
    await tester.pumpAndSettle();
    expect(await DefaultAppPrompt.isDismissed(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsView exposes Default App & Open With setup button', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const GetMaterialApp(home: SettingsView()));
    await tester.pump(const Duration(milliseconds: 250));

    await tester.scrollUntilVisible(find.text('Set Office360 as Default'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Set Office360 as Default'), findsOneWidget);
    await tester.tap(find.text('Set Up'));
    await tester.pumpAndSettle();
    expect(find.text('Open Default Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
