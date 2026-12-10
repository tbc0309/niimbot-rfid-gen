import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/nfc/roll_reader.dart';
import 'package:niimbot_nfc_gen/ui/decoder/decoder_page.dart';
import 'package:niimbot_nfc_gen/ui/write/write_controller.dart';

Future<Uint8List> makeBackup() async {
  final generated = await generateTagFile(
    GenerateInput(
      mediaType: 1,
      widthMm: 20,
      heightMm: 6,
      gapMm: 6,
      nominalQuantity: 100,
      uid: '1D2E2F5E1F1080',
      serial: 'PK0IB30879000002',
      barcode: '113026065',
      density: 10,
      colorLevel: 6,
      lightAdmittingLevel: 5,
    ),
  );
  return generated.bytes;
}

void main() {
  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('loading a backup fills every writer parameter automatically', (
    tester,
  ) async {
    final backup = await makeBackup();
    final controller = WriteController();
    await tester.pumpWidget(
      MaterialApp(
        home: DecoderPage(
          controller: controller,
          backupPicker: () async => backup,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('load-backup-button')));
    await tester.pumpAndSettle();

    expect(controller.uid, '1D2E2F5E1F1080');
    expect(controller.widthMm, 20);
    expect(controller.heightMm, 6);
    expect(controller.gapMm, 6);
    expect(controller.nominalQuantity, 100);
    expect(controller.density, 10);
    expect(controller.colorLevel, 6);
    expect(controller.lightAdmittingLevel, 5);
    expect(controller.serial, 'PK0IB30879000002');
    expect(controller.barcode, '113026065');
    expect(controller.fieldErrors, isEmpty);
  });

  testWidgets(
    'a scanned complete backup exports the exact bytes and filename',
    (tester) async {
      useTallSurface(tester);
      final backup = await makeBackup();
      final loaded = decodeRollBackup(backup);
      String? savedName;
      Uint8List? savedBytes;
      await tester.pumpWidget(
        MaterialApp(
          home: DecoderPage(
            rollScanner: () async => loaded,
            backupSaver: (name, bytes) async {
              savedName = name;
              savedBytes = Uint8List.fromList(bytes);
              return 'content://backup';
            },
          ),
        ),
      );

      await tester.tap(find.text('Scan tag'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-backup-button')));
      await tester.pumpAndSettle();

      expect(savedName, '20x6mm_1D2E2F5E1F1080_dump.bin');
      expect(savedBytes, backup);
      expect(find.text('Complete raw backup saved.'), findsOneWidget);
    },
  );

  testWidgets('a fresh roll shows a numeric zero for printed count', (
    tester,
  ) async {
    final loaded = decodeRollBackup(await makeBackup());
    await tester.pumpWidget(
      MaterialApp(home: DecoderPage(rollScanner: () async => loaded)),
    );

    await tester.tap(find.text('Scan tag'));
    await tester.pumpAndSettle();

    expect(find.text('none yet'), findsNothing);
    expect(find.text('0'), findsWidgets);
  });

  testWidgets('a scanned ribbon exports every byte with a color-based name', (
    tester,
  ) async {
    useTallSurface(tester);
    final backup = File(
      'test/fixtures/ribbon_black_1DA743E6221080.bin',
    ).readAsBytesSync();
    final loaded = decodeRollBackup(backup);
    String? savedName;
    Uint8List? savedBytes;
    await tester.pumpWidget(
      MaterialApp(
        home: DecoderPage(
          rollScanner: () async => loaded,
          backupSaver: (name, bytes) async {
            savedName = name;
            savedBytes = Uint8List.fromList(bytes);
            return 'content://ribbon-backup';
          },
        ),
      ),
    );

    await tester.tap(find.text('Scan tag'));
    await tester.pumpAndSettle();
    expect(find.text('NIIMBOT ribbon tag'), findsOneWidget);
    expect(find.text('Black'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('save-backup-button')));
    await tester.pumpAndSettle();

    expect(savedName, 'ribbon_black_1DA743E6221080_dump.bin');
    expect(savedBytes, backup);
    expect(find.text('Complete raw backup saved.'), findsOneWidget);
  });

  testWidgets('loading a ribbon never fills or leaves for the writer', (
    tester,
  ) async {
    useTallSurface(tester);
    final backup = File(
      'test/fixtures/ribbon_white_1D96B4E6221080.bin',
    ).readAsBytesSync();
    final controller = WriteController()
      ..applyScannedUid('53C51168150001')
      ..setField('widthMm', '20')
      ..setField('heightMm', '6');
    await tester.pumpWidget(
      MaterialApp(
        home: DecoderPage(
          controller: controller,
          backupPicker: () async => backup,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('load-backup-button')));
    await tester.pumpAndSettle();

    expect(controller.uid, '53C51168150001');
    expect(controller.widthMm, 20);
    expect(controller.heightMm, 6);
    expect(controller.mediaType, 1);
    expect(find.byType(DecoderPage), findsOneWidget);
    expect(find.text('NIIMBOT ribbon tag'), findsOneWidget);
    expect(find.text('White'), findsOneWidget);
    expect(find.text('Use in writer'), findsNothing);
    expect(find.textContaining('read-only'), findsOneWidget);
  });

  testWidgets('an invalid backup shows an error without changing the writer', (
    tester,
  ) async {
    final controller = WriteController();
    await tester.pumpWidget(
      MaterialApp(
        home: DecoderPage(
          controller: controller,
          backupPicker: () async => Uint8List(12),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('load-backup-button')));
    await tester.pumpAndSettle();

    expect(find.text('Operation failed'), findsOneWidget);
    expect(find.textContaining('180, 540 or 924'), findsOneWidget);
    expect(controller.uid, isEmpty);
  });
}
