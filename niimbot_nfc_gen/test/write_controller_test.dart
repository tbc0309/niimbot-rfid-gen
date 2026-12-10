import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/l10n.dart';
import 'package:niimbot_nfc_gen/core/nfc/roll_reader.dart';
import 'package:niimbot_nfc_gen/core/nfc/tag_session.dart';
import 'package:niimbot_nfc_gen/core/nfc/write_runner.dart';
import 'package:niimbot_nfc_gen/ui/write/write_controller.dart';

RollInfo scannedRibbon() => RollInfo(
  uid: hexToBytes('1DA743E6221080'),
  tagType: TagType.ntag213,
  pageCount: 45,
  count: 43,
  capacity: 3120,
  usageLimit: 3120,
  nominalQuantity: 2600,
  widthMm: 76,
  heightMm: 0,
  gapMm: 0,
  mediaType: 6,
  density: 10,
  tailHeight: 0,
  colorLevel: 0,
  lightAdmittingLevel: 0,
  serial: 'PC0IB12104001270',
  barcode: '122424099',
  catalogueEntry: null,
  ribbonColorName: '黑色',
  ribbonColorCode: 0,
);

RollInfo scannedRoll() => RollInfo(
  uid: hexToBytes('1D2E2F5E1F1080'),
  tagType: TagType.ntag216,
  pageCount: 231,
  count: 18,
  capacity: 996,
  usageLimit: 996,
  nominalQuantity: 830,
  widthMm: 20,
  heightMm: 6,
  gapMm: 6,
  mediaType: 1,
  density: 10,
  tailHeight: 0,
  colorLevel: 6,
  lightAdmittingLevel: 5,
  serial: 'PK0IB30879000002',
  barcode: '113026065',
  catalogueEntry: null,
);

void main() {
  setUp(() => appLanguage.locale = AppLocale.english);
  tearDown(() => appLanguage.locale = AppLocale.english);

  group('scanned roll import', () {
    test('copies every editable roll and identity field', () {
      final controller = WriteController();
      final oldRollRevision = controller.rollRevision;
      final oldUidRevision = controller.uidRevision;
      final oldTypeRevision = controller.tagTypeRevision;

      controller.applyScannedRoll(scannedRoll());

      expect(controller.isCustom, isTrue);
      expect(controller.uid, '1D2E2F5E1F1080');
      expect(controller.tagType, TagType.ntag216);
      expect(controller.mediaType, 1);
      expect(controller.widthMm, 20);
      expect(controller.heightMm, 6);
      expect(controller.gapMm, 6);
      expect(controller.nominalQuantity, 830);
      expect(controller.density, 10);
      expect(controller.tailHeight, 0);
      expect(controller.colorLevel, 6);
      expect(controller.lightAdmittingLevel, 5);
      expect(controller.serial, 'PK0IB30879000002');
      expect(controller.barcode, '113026065');
      expect(controller.fieldErrors, isEmpty);
      expect(controller.rollRevision, greaterThan(oldRollRevision));
      expect(controller.uidRevision, greaterThan(oldUidRevision));
      expect(controller.tagTypeRevision, greaterThan(oldTypeRevision));
    });

    test('a ribbon is rejected without changing editable paper parameters', () {
      final controller = WriteController()..applyScannedRoll(scannedRoll());
      final before = controller.currentParams().toMap();
      final oldUid = controller.uid;
      final oldType = controller.tagType;
      final oldRollRevision = controller.rollRevision;

      controller.applyScannedRoll(scannedRibbon());

      expect(controller.currentParams().toMap(), before);
      expect(controller.uid, oldUid);
      expect(controller.tagType, oldType);
      expect(controller.rollRevision, oldRollRevision);
      expect(controller.banner, contains('writer supports label paper only'));
      expect(controller.canWrite, isFalse);
    });

    test(
      'an explicit scanned barcode suppresses the missing-catalogue warning',
      () {
        final controller = WriteController()..applyScannedRoll(scannedRoll());
        expect(controller.noCatalogueBarcode, isFalse);
      },
    );
  });

  group('preset defaults', () {
    test(
      'uses editable white-label starting values for missing parameters',
      () {
        final controller = WriteController();

        controller.selectPreset(1);

        expect(controller.isCustom, isFalse);
        expect(controller.density, 10);
        expect(controller.tailHeight, 0);
        expect(controller.colorLevel, 1);
        expect(controller.lightAdmittingLevel, 3);

        controller.setField('density', '10');
        controller.setField('colorLevel', '6');
        controller.setField('lightAdmittingLevel', '5');
        expect(controller.currentParams().density, 10);
        expect(controller.currentParams().colorLevel, 6);
        expect(controller.currentParams().lightAdmittingLevel, 5);
        expect(controller.isCustom, isFalse);
      },
    );
  });

  group('write target validation', () {
    const uid = '1D2E2F5E1F1080';

    test('accepts the prepared UID and tag type', () {
      expect(
        () => validateWriteTarget(
          TagInfo(uid: hexToBytes(uid), pageCount: 45),
          expectedUid: uid,
          expectedType: TagType.ntag213,
        ),
        returnsNormally,
      );
    });

    test('rejects another UID before writing', () {
      expect(
        () => validateWriteTarget(
          TagInfo(uid: hexToBytes('1DE1A193101080'), pageCount: 45),
          expectedUid: uid,
          expectedType: TagType.ntag213,
        ),
        throwsA(
          isA<NfcException>()
              .having((e) => e.kind, 'kind', NfcErrorKind.removed)
              .having(
                (e) => e.message,
                'message',
                contains('Nothing was written'),
              ),
        ),
      );
    });

    test('rejects a different known tag type before writing', () {
      expect(
        () => validateWriteTarget(
          TagInfo(uid: hexToBytes(uid), pageCount: 135),
          expectedUid: uid,
          expectedType: TagType.ntag213,
        ),
        throwsA(
          isA<NfcException>()
              .having((e) => e.kind, 'kind', NfcErrorKind.unsupported)
              .having((e) => e.message, 'message', contains('NTAG215')),
        ),
      );
    });

    test('keeps the explicit-type fallback for an unknown tag', () {
      expect(
        () => validateWriteTarget(
          TagInfo(uid: hexToBytes(uid)),
          expectedUid: uid,
          expectedType: TagType.ntag213,
        ),
        returnsNormally,
      );
    });

    test('unknown-type fallback still rejects another UID before writing', () {
      expect(
        () => validateWriteTarget(
          TagInfo(uid: hexToBytes('1DE1A193101080')),
          expectedUid: uid,
          expectedType: TagType.ntag213,
        ),
        throwsA(
          isA<NfcException>()
              .having((e) => e.kind, 'kind', NfcErrorKind.removed)
              .having(
                (e) => e.message,
                'message',
                contains('Nothing was written'),
              ),
        ),
      );
    });
  });

  group('password validation', () {
    test('accepts plain and conventionally separated hex', () {
      for (final value in [
        '12345678',
        '12 34 56 78',
        '12:34:56:78',
        '12-34-56-78',
      ]) {
        final controller = WriteController()..setPassword(value);
        expect(controller.errorFor('password'), isNull, reason: value);
        expect(controller.passwordBytes, hexToBytes('12345678'), reason: value);
      }
    });

    test('rejects a non-hex suffix instead of silently discarding it', () {
      final controller = WriteController()..setPassword('12345678Z');
      expect(controller.errorFor('password'), isNotNull);
    });

    test('rejects separators without eight digits', () {
      final controller = WriteController()..setPassword('::::');
      expect(controller.errorFor('password'), isNotNull);
    });
  });

  group('serial generation and immutable preparation', () {
    test('starts with a random placeholder instead of the fixed example', () {
      final controller = WriteController(random: Random(42));
      expect(controller.serial, matches(RegExp(r'^PC0I[0-9]{12}$')));
    });

    test('randomise keeps the prefix and rekeys the visible field', () {
      final controller = WriteController(random: Random(42))
        ..setSerial('PK0IB30879000002');
      final revision = controller.rollRevision;
      controller.randomizeSerial();
      expect(controller.serial, matches(RegExp(r'^PK0I[0-9]{12}$')));
      expect(controller.rollRevision, greaterThan(revision));
    });

    test('prepared identity and authentication survive later edits', () async {
      final controller = WriteController(random: Random(42))
        ..setUid('1D2E2F5E1F1080')
        ..setPassword('12345678')
        ..setAutoTry(false);
      final prepared = await controller.prepare();
      expect(prepared, isNotNull);
      expect(prepared!.uid, '1D2E2F5E1F1080');
      expect(prepared.password, hexToBytes('12345678'));
      expect(prepared.autoTryPasswords, isFalse);

      controller
        ..setUid('1DE1A193101080')
        ..setPassword('FFFFFFFF')
        ..setAutoTry(true)
        ..setTagType(TagType.ntag216);
      expect(prepared.uid, '1D2E2F5E1F1080');
      expect(prepared.tagType, TagType.ntag213);
      expect(prepared.password, hexToBytes('12345678'));
      expect(prepared.autoTryPasswords, isFalse);
    });

    test('a second prepare is rejected while the first is running', () async {
      final controller = WriteController(random: Random(42))
        ..setUid('1D2E2F5E1F1080');
      final first = controller.prepare();
      expect(controller.preparing, isTrue);
      expect(controller.controlsLocked, isTrue);
      expect(await controller.prepare(), isNull);
      expect(await first, isNotNull);
      expect(controller.preparing, isFalse);
    });

    test('scan is idempotent while already waiting for a tag', () async {
      final controller = WriteController(random: Random(42))
        ..scanning = 'Waiting for a tag…';
      await controller.scan();
      expect(controller.scanning, 'Waiting for a tag…');
    });

    test('editing clears an old result and its cooldown', () async {
      final controller = WriteController(random: Random(42))
        ..setUid('1D2E2F5E1F1080');
      controller.report = const WriteReport(outcomes: [], warnings: []);
      controller.startResultCooldownForTest();
      expect(controller.writeCoolingDown, isTrue);
      expect(controller.canWrite, isFalse);

      controller.setField('density', '10');
      expect(controller.report, isNull);
      expect(controller.writeCoolingDown, isFalse);
      expect(controller.canWrite, isTrue);
    });
  });
}
