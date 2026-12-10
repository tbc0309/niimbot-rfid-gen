import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/l10n.dart';
import 'package:niimbot_nfc_gen/core/log.dart';
import 'package:niimbot_nfc_gen/core/nfc/roll_reader.dart';
import 'package:niimbot_nfc_gen/core/nfc/write_runner.dart';
import 'package:niimbot_nfc_gen/ui/app.dart';
import 'package:niimbot_nfc_gen/ui/decoder/decoder_page.dart';
import 'package:niimbot_nfc_gen/ui/write/write_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void usePhone(WidgetTester tester, double textScale) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void expectTextIsComplete(WidgetTester tester, String context) {
  final clipped = <String>[];
  for (final element in tester.elementList(find.byType(Text))) {
    final text = element.widget as Text;
    // Only preset labels deliberately ellipsize; the full value is available
    // in the dropdown. InputDecorator helper text also uses ellipsis by
    // default, so it must still be checked rather than skipped globally.
    final elementFinder = find.byWidget(text);
    final isPresetLabel = find
        .ancestor(
          of: elementFinder,
          matching: find.byType(DropdownMenuItem<int>),
        )
        .evaluate()
        .isNotEmpty;
    if (text.overflow == TextOverflow.ellipsis && isPresetLabel) continue;
    final render = element.renderObject;
    if (render is RenderParagraph && render.didExceedMaxLines) {
      clipped.add(
        '${text.data ?? text.textSpan?.toPlainText()} '
        '(maxLines=${render.maxLines})',
      );
    }
  }
  expect(clipped, isEmpty, reason: '$context: text was clipped');
  expect(tester.takeException(), isNull, reason: '$context: layout exception');
}

Future<void> auditWholeWriter(WidgetTester tester, String context) async {
  for (var step = 0; step < 20; step++) {
    await tester.pump();
    expectTextIsComplete(tester, '$context, scroll $step');
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    if (scrollable.position.pixels >= scrollable.position.maxScrollExtent) {
      break;
    }
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
  }
  await tester.pumpAndSettle();
}

Future<Uint8List> backupFor(TagType type) async {
  final generated = await generateTagFile(
    GenerateInput(
      mediaType: 1,
      widthMm: 20,
      heightMm: 6,
      gapMm: 6,
      nominalQuantity: 830,
      uid: '53C51168150001',
      tagType: type,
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguage.locale = AppLocale.english;
  });
  tearDown(() => appLanguage.locale = AppLocale.english);

  for (final language in AppLocale.values) {
    for (final scale in [1.0, 1.3, 1.6]) {
      testWidgets('writer keeps all text at $language, scale $scale', (
        tester,
      ) async {
        usePhone(tester, scale);
        appLanguage.locale = language;
        final controller = WriteController()..applyScannedUid('53C51168150001');
        await tester.pumpWidget(NfcWriterApp(controller: controller));
        await tester.pumpAndSettle();
        await auditWholeWriter(tester, '$language scale $scale');
        expect(
          tester.getSize(find.byKey(const ValueKey('write-button'))).height,
          greaterThanOrEqualTo(56),
        );
      });
    }
  }

  for (final language in AppLocale.values) {
    testWidgets('preset keeps every missing parameter editable in $language', (
      tester,
    ) async {
      usePhone(tester, 1.6);
      appLanguage.locale = language;
      final controller = WriteController()..selectPreset(1);
      await tester.pumpWidget(NfcWriterApp(controller: controller));
      await tester.pumpAndSettle();

      for (final label in [
        tr('Gap (mm)', '间隙（mm）'),
        tr('Quantity', '标称数量'),
        tr('Serial', '序列号'),
        tr('Barcode (optional)', '目录条码（可选）'),
        tr('Density', '密度'),
        tr('Tail height', '尾部高度'),
        tr('Print density', '打印浓度'),
        tr('Light transmission', '透光等级'),
      ]) {
        expect(find.text(label, skipOffstage: false), findsOneWidget);
      }
      expect(find.text(tr('Width (mm)', '宽度（mm）')), findsNothing);
      expect(controller.density, 10);
      expect(controller.colorLevel, 1);
      expect(controller.lightAdmittingLevel, 3);
      expect(
        find.byKey(const ValueKey('roll-starting-values'), skipOffstage: false),
        findsOneWidget,
      );
      await auditWholeWriter(tester, '$language preset parameters');
    });
  }

  for (final language in AppLocale.values) {
    for (final type in TagType.values) {
      testWidgets('decoder shows complete $type text in $language at 1.6x', (
        tester,
      ) async {
        usePhone(tester, 1.6);
        appLanguage.locale = language;
        final loaded = decodeRollBackup(await backupFor(type));
        await tester.pumpWidget(
          MaterialApp(home: DecoderPage(rollScanner: () async => loaded)),
        );
        await tester.tap(find.text(tr('Scan tag', '扫描标签')));
        await tester.pumpAndSettle();

        for (var step = 0; step < 12; step++) {
          expectTextIsComplete(tester, '$language $type scroll $step');
          final scrollable = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          if (scrollable.position.pixels >=
              scrollable.position.maxScrollExtent) {
            break;
          }
          await tester.drag(find.byType(ListView), const Offset(0, -500));
          await tester.pumpAndSettle();
        }
      });
    }
  }

  for (final language in AppLocale.values) {
    for (final color in ['black', 'white']) {
      for (final scale in [1.0, 1.3, 1.6]) {
        testWidgets(
          'ribbon decoder keeps $color text complete in $language at $scale',
          (tester) async {
            usePhone(tester, scale);
            appLanguage.locale = language;
            final uid = color == 'black' ? '1DA743E6221080' : '1D96B4E6221080';
            final bytes = File(
              'test/fixtures/ribbon_${color}_$uid.bin',
            ).readAsBytesSync();
            final loaded = decodeRollBackup(bytes);
            await tester.pumpWidget(
              MaterialApp(home: DecoderPage(rollScanner: () async => loaded)),
            );
            await tester.tap(find.text(tr('Scan tag', '扫描标签')));
            await tester.pumpAndSettle();

            final colorName = color == 'black' ? '黑色' : '白色';
            final englishName = color == 'black' ? 'Black' : 'White';
            expect(
              find.text(tr(englishName, colorName), skipOffstage: false),
              findsOneWidget,
            );
            expect(
              find.text(tr('Ribbon parameters', '色带参数'), skipOffstage: false),
              findsOneWidget,
            );
            expect(
              find.text(
                tr(
                  'NFC fields: width 76, length 0, gap 0 (not physical dimensions)',
                  'NFC 字段：宽 76、高 0、间隙 0（非实体尺寸）',
                ),
                skipOffstage: false,
              ),
              findsOneWidget,
            );

            for (var step = 0; step < 16; step++) {
              expectTextIsComplete(
                tester,
                '$language $color scale $scale scroll $step',
              );
              final scrollable = tester.state<ScrollableState>(
                find
                    .descendant(
                      of: find.byType(ListView),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              );
              if (scrollable.position.pixels >=
                  scrollable.position.maxScrollExtent) {
                break;
              }
              await tester.drag(find.byType(ListView), const Offset(0, -500));
              await tester.pumpAndSettle();
            }
          },
        );
      }
    }
  }

  for (final language in AppLocale.values) {
    testWidgets('tag type and password help wrap fully in $language', (
      tester,
    ) async {
      usePhone(tester, 1.6);
      appLanguage.locale = language;
      await tester.pumpWidget(const NfcWriterApp());
      await tester.pumpAndSettle();

      final helpers = [
        tr(
          'Scan detects this automatically; choose manually only if detection is unavailable',
          '扫描会自动识别；仅在无法识别时手动选择',
        ),
        tr(
          'Authenticates the current physical tag only. New rolls are always written with password 12345678 and PACK 55 55.',
          '只用于认证当前实体标签。制作后的标签固定使用原装密码 12345678、PACK 55 55。',
        ),
      ];
      for (final helper in helpers) {
        final finder = find.text(helper);
        await tester.dragUntilVisible(
          finder,
          find.byType(ListView).first,
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        final render = tester.renderObject<RenderParagraph>(finder);
        expect(render.overflow, TextOverflow.visible, reason: helper);
        expect(render.maxLines, isNull, reason: helper);
        expect(render.didExceedMaxLines, isFalse, reason: helper);
      }
    });

    testWidgets('write confirmation remains usable in $language at 1.6x', (
      tester,
    ) async {
      usePhone(tester, 1.6);
      appLanguage.locale = language;
      final controller = WriteController()
        ..applyScannedUid('53C51168150001')
        ..setTagType(TagType.ntag216);
      await tester.pumpWidget(NfcWriterApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('write-button')),
        find.byType(ListView).first,
        const Offset(0, -500),
      );
      await tester.tap(find.byKey(const ValueKey('write-button')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expectTextIsComplete(tester, '$language write confirmation');
      expect(find.text(tr('Cancel', '取消')), findsOneWidget);
      expect(find.text(tr('Write tag', '写入标签')), findsWidgets);
    });
  }

  testWidgets(
    'all report states remain readable on a narrow large-font phone',
    (tester) async {
      usePhone(tester, 1.6);
      final reports = [
        const WriteReport(outcomes: [], warnings: []),
        const WriteReport(
          outcomes: [
            PageOutcome(page: 5, status: PageStatus.written),
            PageOutcome(page: 230, status: PageStatus.mismatched),
          ],
          warnings: ['page 230 could not be verified'],
        ),
        const WriteReport(
          outcomes: [PageOutcome(page: 5, status: PageStatus.failed)],
          warnings: [],
          fatalError: 'The tag was removed from the phone.',
        ),
      ];
      for (final report in reports) {
        final controller = WriteController()
          ..applyScannedUid('53C51168150001')
          ..report = report;
        await tester.pumpWidget(NfcWriterApp(controller: controller));
        await tester.pumpAndSettle();
        await auditWholeWriter(tester, 'report $report');
      }
    },
  );

  for (final language in AppLocale.values) {
    testWidgets('menus, dropdowns and log remain complete in $language', (
      tester,
    ) async {
      usePhone(tester, 1.6);
      appLanguage.locale = language;
      await tester.pumpWidget(const NfcWriterApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expectTextIsComplete(tester, '$language drawer');
      await tester.tap(find.text(tr('Writer', '制作与写入')));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      expectTextIsComplete(tester, '$language preset menu');
      await tester.tap(find.text(tr('Custom…', '自定义…')).last);
      await tester.pumpAndSettle();

      await auditWholeWriter(tester, '$language before tag-type menu');
      final tagDropdown = find.byType(DropdownButtonFormField<TagType>);
      await tester.ensureVisible(tagDropdown);
      await tester.pumpAndSettle();
      await tester.tap(tagDropdown);
      await tester.pumpAndSettle();
      expectTextIsComplete(tester, '$language tag-type menu');
      await tester.tap(find.text('NTAG216').last);
      await tester.pumpAndSettle();

      log.clear();
      log.i('READ 30 E5 12 34 56 78 90 AB CD EF 01 23 45 67 89 AB CD');
      log.w('PWD_AUTH rejected; no further password was attempted');
      await tester.tap(find.byIcon(Icons.receipt_long));
      await tester.pumpAndSettle();
      expectTextIsComplete(tester, '$language transaction log');
      expect(find.textContaining('PWD_AUTH rejected'), findsOneWidget);
    });

    testWidgets('all inline validation remains complete in $language', (
      tester,
    ) async {
      usePhone(tester, 1.6);
      appLanguage.locale = language;
      final controller = WriteController()
        ..applyScannedUid('53C51168150001')
        ..setField('nominalQuantity', '99999')
        ..setSerial('')
        ..setBarcode('ABC')
        ..setPassword('1');
      await tester.pumpWidget(NfcWriterApp(controller: controller));
      await tester.pumpAndSettle();
      await auditWholeWriter(tester, '$language validation errors');
      expect(controller.fieldErrors.keys, {
        'nominalQuantity',
        'serial',
        'barcode',
        'password',
      });
    });
  }
}
