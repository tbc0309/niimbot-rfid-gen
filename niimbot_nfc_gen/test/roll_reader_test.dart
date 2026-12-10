// readRoll against a fake tag, driven by the reference tag dump.

import 'dart:io';
import 'dart:typed_data';

import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/nfc/roll_reader.dart';
import 'package:niimbot_nfc_gen/core/nfc/tag_session.dart';
import 'package:test/test.dart';

/// The dump from a tag that already prints, page for page.
Uint8List referenceImage() {
  const hex =
      '1de1a1d59310108013c00000e11012000103a00c742fc763e017dbf935a3fd09be86168ff5de9eff112aac55452558e8848403e8eabebae8bb22ebc960a540537fcccad380063526fc53bc2694803b743a8b6488741abe5d162ff80ed7e61e8f66e35d5d3e24e38a6a56550e6d152f2a21a4ebe3db4b279be1d8d6832b4f1f29d68fba0b5d339b383e3487110000000000000000000000000000000000000000000000bd000000ff000000001234567855550000';
  return hexToBytes(hex);
}

/// The physical UID: bytes 0..2 and 4..7. Byte 3 is a BCC check byte, not part
/// of the UID. This mirrors what NFCTag.id reports.
Uint8List uidOf(Uint8List image) => Uint8List.fromList([
  image[0],
  image[1],
  image[2],
  image[4],
  image[5],
  image[6],
  image[7],
]);

/// A tag that answers READ from a byte image, the way hardware would.
class FakeTag implements TagSession {
  final Uint8List image;
  final int? pageCount;

  @override
  final TagInfo tag;

  /// When set, every read fails.
  final bool unreadable;
  final bool requiresAuth;
  final bool wrongPack;
  bool authenticated = false;
  int authAttempts = 0;

  FakeTag._(
    this.image,
    this.pageCount, {
    this.unreadable = false,
    this.requiresAuth = false,
    this.wrongPack = false,
  }) : tag = TagInfo(uid: uidOf(image), pageCount: pageCount);

  factory FakeTag.fromImage(
    Uint8List image, {
    int? pageCount,
    bool unreadable = false,
    bool requiresAuth = false,
    bool wrongPack = false,
  }) => FakeTag._(
    image,
    pageCount,
    unreadable: unreadable,
    requiresAuth: requiresAuth,
    wrongPack: wrongPack,
  );

  final List<int> reads = [];

  @override
  Future<Uint8List> transceive(Uint8List command, {Duration? timeout}) async {
    if (command[0] == 0x1b) {
      authAttempts++;
      if (command.length == 5 &&
          command[1] == 0x12 &&
          command[2] == 0x34 &&
          command[3] == 0x56 &&
          command[4] == 0x78) {
        authenticated = true;
        return Uint8List.fromList(wrongPack ? [0, 0] : [0x55, 0x55]);
      }
      throw const NfcException(NfcErrorKind.comms, 'authentication NAK');
    }
    if (command[0] != 0x30) return Uint8List(0);
    reads.add(command[1]);
    if (unreadable || (requiresAuth && !authenticated)) {
      throw const NfcException(NfcErrorKind.comms, 'no response');
    }
    final page = command[1];
    final start = page * 4;
    if (start >= image.length) {
      throw const NfcException(NfcErrorKind.comms, 'out of range');
    }
    // Real hardware returns 16 bytes spanning four pages; past the end of
    // memory it wraps, which is why the reader keeps only the first four.
    final out = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      final at = start + i;
      out[i] = at < image.length ? image[at] : image[at % image.length];
    }
    return out;
  }

  @override
  Future<void> revive() async {
    authenticated = false;
  }

  @override
  Future<void> close() async {}
}

void main() {
  group('readPages', () {
    test('reads 120 bytes from pages 5..34', () async {
      final tag = FakeTag.fromImage(referenceImage(), pageCount: 45);
      final payload = await readPages(tag, payloadStartPage, payloadPageCount);

      expect(payload.length, 120);
      expect(payload, referenceImage().sublist(20, 140));
    });

    test(
      'reads every page in turn, keeping only the first four bytes',
      () async {
        final tag = FakeTag.fromImage(referenceImage(), pageCount: 45);
        await readPages(tag, payloadStartPage, payloadPageCount);

        // Regression: striding by four pages while keeping four bytes silently
        // skipped pages 6, 7 and 8.
        expect(tag.reads.length, payloadPageCount);
        expect(tag.reads.first, 5);
        expect(tag.reads.last, 34);
      },
    );

    test('a tag that will not answer read reports it', () {
      final tag = FakeTag.fromImage(
        referenceImage(),
        pageCount: 45,
        unreadable: true,
      );
      expect(
        () => readPages(tag, payloadStartPage, payloadPageCount),
        throwsA(isA<NfcException>()),
      );
    });
  });

  group('readRoll recognises a real roll tag', () {
    late RollInfo info;

    setUpAll(() async {
      final tag = FakeTag.fromImage(referenceImage(), pageCount: 45);
      final probe = await readRoll(tag);
      expect(probe, isA<RollFound>());
      info = (probe as RollFound).info;
    });

    test('recovers the geometry', () {
      expect(info.widthMm, 50);
      expect(info.heightMm, 30);
      expect(info.gapMm, 6);
      expect(info.geometryLabel, '50 × 30 mm, 6mm gap');
    });

    test('recovers the roll sizes', () {
      expect(info.nominalQuantity, 230);
      expect(info.usageLimit, 276);
      expect(info.capacity, 276);
      expect(info.mediaTypeLabel, 'Gap labels');
    });

    test('recovers the catalogue code and finds the entry', () {
      expect(info.barcode, '022824255');
      expect(info.catalogueEntry, isNotNull);
      expect(info.catalogueEntry!.sourceId, '80000579');
    });

    test('reports an unused roll as full', () {
      expect(info.count, 0);
      expect(info.isPrinted, isFalse);
      expect(info.rollsLeft, 230);
      expect(info.capacityLeft, 276);
    });

    test('reports the tag type from GET_VERSION', () {
      expect(info.tagType, TagType.ntag213);
      expect(info.pageCount, 45);
    });

    test(
      'an unknown GET_VERSION response still decodes a valid payload',
      () async {
        final tag = FakeTag.fromImage(referenceImage());
        final probe = await readRoll(tag);

        expect(probe, isA<RollFound>());
        final info = (probe as RollFound).info;
        expect(info.tagType, isNull);
        expect(info.pageCount, 0);
        expect(info.barcode, '022824255');
        expect(tag.reads.length, payloadPageCount);
      },
    );
  });

  group('password-protected genuine rolls', () {
    test(
      'authenticates once, verifies PACK, then reads all payload pages',
      () async {
        final tag = FakeTag.fromImage(
          referenceImage(),
          pageCount: 45,
          requiresAuth: true,
        );
        final probe = await readRoll(tag);

        expect(probe, isA<RollFound>());
        expect(tag.authAttempts, 1);
        expect(tag.reads.length, 31, reason: 'one refused read plus 30 pages');
        expect(tag.reads.skip(1).toSet(), {for (var p = 5; p <= 34; p++) p});
      },
    );

    test(
      'a PACK mismatch stops immediately without password guessing',
      () async {
        final tag = FakeTag.fromImage(
          referenceImage(),
          pageCount: 45,
          requiresAuth: true,
          wrongPack: true,
        );
        final probe = await readRoll(tag);

        expect(probe, isA<RollNotRecognised>());
        expect((probe as RollNotRecognised).reason, contains('invalid PACK'));
        expect(tag.authAttempts, 1);
        expect(tag.reads.length, 1, reason: 'no payload read after bad PACK');
      },
    );

    test('an unprotected tag costs no authentication attempts', () async {
      final tag = FakeTag.fromImage(referenceImage(), pageCount: 45);
      expect(await readRoll(tag), isA<RollFound>());
      expect(tag.authAttempts, 0);
    });
  });

  group('readRoll rejects what is not a roll tag', () {
    test('a blank tag fails the CRC', () async {
      final tag = FakeTag.fromImage(Uint8List(180), pageCount: 45);
      final probe = await readRoll(tag);

      expect(probe, isA<RollNotRecognised>());
      expect(
        (probe as RollNotRecognised).reason,
        contains('not NIIMBOT roll data'),
      );
    });

    test('a tag that is not an NTAG21x is rejected before reading', () async {
      final tag = FakeTag.fromImage(referenceImage(), pageCount: 20);
      final probe = await readRoll(tag);

      expect(probe, isA<RollNotRecognised>());
      expect(tag.reads, isEmpty, reason: 'no point reading a wrong tag');
    });

    test('an unreadable tag says so, and blames no one', () async {
      final tag = FakeTag.fromImage(
        referenceImage(),
        pageCount: 45,
        unreadable: true,
      );
      final probe = await readRoll(tag);

      expect(probe, isA<RollNotRecognised>());
      final reason = (probe as RollNotRecognised).reason;
      expect(reason, contains('Could not read'));
      // A real NIIMBOT roll reads the same way, so the message has to leave
      // that possibility open.
      expect(reason, contains('could be a genuine NIIMBOT tag'));
    });

    test('a payload belonging to another UID is rejected', () async {
      // Same roll data, different physical tag.
      final image = referenceImage();
      final other = Uint8List.fromList(image);
      other[4] = 0xAB; // UID byte 3 changes, payload identity does not

      final probe = await readRoll(FakeTag.fromImage(other, pageCount: 45));
      expect(probe, isA<RollNotRecognised>());
      expect((probe as RollNotRecognised).reason, contains('different UID'));
    });
  });

  group('usage maths', () {
    test('a partly printed roll reports what is left', () async {
      final image = referenceImage();
      // Re-encode the payload with a non-zero count, as a used roll would have.
      final payload = Uint8List.fromList(image.sublist(20, 140));
      final decoded = decodePayload(payload);
      ByteData.view(
        decoded.mutable.buffer,
        decoded.mutable.offsetInBytes,
        decoded.mutable.lengthInBytes,
      ).setUint16(2, 120, Endian.little);
      image.setRange(20, 140, encodePayload(decoded.mutable, decoded.fixed));

      final probe = await readRoll(FakeTag.fromImage(image, pageCount: 45));
      final info = (probe as RollFound).info;

      expect(info.count, 120);
      expect(info.isPrinted, isTrue);
      expect(info.rollsLeft, 110);
      expect(info.capacityLeft, 156);
    });
  });

  group('complete raw backups', () {
    test('a backup read returns every original byte', () async {
      final image = referenceImage();
      final tag = FakeTag.fromImage(image, pageCount: 45);
      final probe = await readRoll(tag, backup: true);

      expect(probe, isA<RollFound>());
      final found = probe as RollFound;
      expect(found.memory, image);
      expect(found.backupError, isNull);
      expect(
        tag.reads.length,
        75,
        reason: '30 payload pages plus 45 raw pages',
      );
      expect(tag.authAttempts, 0);
      expect(rollBackupFileName(found.info), '50x30mm_1DE1A193101080_dump.bin');
    });

    test('a protected backup uses the same single authentication', () async {
      final tag = FakeTag.fromImage(
        referenceImage(),
        pageCount: 45,
        requiresAuth: true,
      );
      final probe = await readRoll(tag, backup: true);

      expect(probe, isA<RollFound>());
      expect((probe as RollFound).memory, referenceImage());
      expect(tag.authAttempts, 1);
      expect(tag.reads.length, 76, reason: 'one refused read, then 75 pages');
    });

    test('a valid CC page replaces an unavailable GET_VERSION', () async {
      final tag = FakeTag.fromImage(referenceImage());
      final probe = await readRoll(tag, backup: true);

      expect(probe, isA<RollFound>());
      final found = probe as RollFound;
      expect(found.info.tagType, TagType.ntag213);
      expect(found.info.pageCount, 45);
      expect(found.memory, referenceImage());
      expect(found.backupError, isNull);
      expect(
        tag.reads.length,
        76,
        reason: '30 payload pages, one CC page, then 45 raw pages',
      );
    });

    test('an unsupported CC value still decodes without a backup', () async {
      final image = referenceImage()..[14] = 0;
      final tag = FakeTag.fromImage(image);
      final probe = await readRoll(tag, backup: true);

      expect(probe, isA<RollFound>());
      final found = probe as RollFound;
      expect(found.info.tagType, isNull);
      expect(found.memory, isNull);
      expect(found.backupError, contains('CC page'));
      expect(tag.reads.length, payloadPageCount + 1);
    });

    test('loading a valid dump reproduces its bytes and roll parameters', () {
      final found = decodeRollBackup(referenceImage());

      expect(found.memory, referenceImage());
      expect(found.info.uid, uidOf(referenceImage()));
      expect(found.info.tagType, TagType.ntag213);
      expect(found.info.widthMm, 50);
      expect(found.info.heightMm, 30);
      expect(found.info.barcode, '022824255');
    });

    for (final type in [TagType.ntag215, TagType.ntag216]) {
      Future<Uint8List> generatedImage() async => (await generateTagFile(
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
      )).bytes;

      test(
        '$type complete read and backup parsing preserve all bytes',
        () async {
          final image = await generatedImage();
          final spec = getTagTypeSpec(type);
          final tag = FakeTag.fromImage(image, pageCount: spec.pages);

          final probe = await readRoll(tag, backup: true);

          expect(probe, isA<RollFound>());
          final found = probe as RollFound;
          expect(found.memory, image);
          expect(found.backupError, isNull);
          expect(found.info.tagType, type);
          expect(found.info.pageCount, spec.pages);
          expect(found.info.serial, 'PK0IB30879000002');
          expect(found.info.barcode, '113026065');
          expect(tag.reads.length, payloadPageCount + spec.pages);
          expect(decodeRollBackup(found.memory!).memory, image);
        },
      );

      test(
        '$type CC fallback reads a full backup without GET_VERSION',
        () async {
          final image = await generatedImage();
          final spec = getTagTypeSpec(type);
          final tag = FakeTag.fromImage(image);

          final probe = await readRoll(tag, backup: true);

          expect(probe, isA<RollFound>());
          final found = probe as RollFound;
          expect(found.info.tagType, type);
          expect(found.info.pageCount, spec.pages);
          expect(found.memory, image);
          expect(
            tag.reads.length,
            payloadPageCount + 1 + spec.pages,
            reason: 'payload, one CC page, then every physical page',
          );
        },
      );
    }

    test('loading rejects a wrong length before parsing', () {
      expect(
        () => decodeRollBackup(Uint8List(179)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('180, 540 or 924'),
          ),
        ),
      );
    });

    test('loading rejects a CC page that contradicts the file length', () {
      final image = referenceImage()..[14] = 0x3e;
      expect(
        () => decodeRollBackup(image),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('CC page'),
          ),
        ),
      );
    });

    test('loading rejects invalid UID check bytes', () {
      final image = referenceImage()..[3] ^= 1;
      expect(
        () => decodeRollBackup(image),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('UID check bytes'),
          ),
        ),
      );
    });
  });

  group('genuine ribbon read-only decoding and backup', () {
    Future<void> verifyRibbon({
      required String fixture,
      required String uid,
      required String colorName,
      required String englishName,
      required int colorCode,
      required String serial,
      required String barcode,
      required int count,
      required int mutableCrc,
      required int fixedCrc,
    }) async {
      final image = Uint8List.fromList(
        await File('test/fixtures/$fixture').readAsBytes(),
      );
      final tag = FakeTag.fromImage(image, pageCount: 45, requiresAuth: true);
      final probe = await readRoll(tag, backup: true);

      expect(probe, isA<RollFound>());
      final found = probe as RollFound;
      final info = found.info;
      expect(found.memory, image);
      expect(found.backupError, isNull);
      expect(tag.authAttempts, 1);
      expect(tag.reads.length, 76);
      expect(info.uid, hexToBytes(uid));
      expect(info.tagType, TagType.ntag213);
      expect(info.pageCount, 45);
      expect(info.isRibbon, isTrue);
      expect(info.mediaType, 6);
      expect(info.mediaTypeLabel, 'Ribbon');
      expect(info.ribbonColorName, colorName);
      expect(info.ribbonColorLabel, englishName);
      expect(info.ribbonColorCode, colorCode);
      expect(info.geometryLabel, contains('not physical dimensions'));
      expect(info.widthMm, 76);
      expect(info.heightMm, 0);
      expect(info.gapMm, 0);
      expect(info.serial, serial);
      expect(info.barcode, barcode);
      expect(info.count, count);
      expect(info.capacity, 3120);
      expect(info.usageLimit, 3120);
      expect(info.nominalQuantity, 2600);
      expect(info.rollsLeft, 2600 - count);
      expect(info.capacityLeft, 3120 - count);
      expect(info.density, 10);
      expect(info.colorLevel, 0);
      expect(info.lightAdmittingLevel, 0);

      final payload = Uint8List.fromList(image.sublist(20, 140));
      final plain = teaCrypt(payload, decrypt: true);
      final view = ByteData.sublistView(plain);
      expect(view.getUint32(4, Endian.little), mutableCrc);
      expect(view.getUint32(116, Endian.little), fixedCrc);

      final loaded = decodeRollBackup(image);
      expect(loaded.memory, image);
      expect(loaded.info.ribbonColorName, colorName);
      expect(loaded.info.ribbonColorCode, colorCode);
      expect(
        rollBackupFileName(info),
        'ribbon_${englishName.toLowerCase()}_${uid}_dump.bin',
      );
    }

    test('black ribbon fields, CRCs, complete read and backup round-trip', () {
      return verifyRibbon(
        fixture: 'ribbon_black_1DA743E6221080.bin',
        uid: '1DA743E6221080',
        colorName: '黑色',
        englishName: 'Black',
        colorCode: 0,
        serial: 'PC0IB12104001270',
        barcode: '122424099',
        count: 43,
        mutableCrc: 0x57342275,
        fixedCrc: 0xA7594D91,
      );
    });

    test('white ribbon fields, CRCs, complete read and backup round-trip', () {
      return verifyRibbon(
        fixture: 'ribbon_white_1D96B4E6221080.bin',
        uid: '1D96B4E6221080',
        colorName: '白色',
        englishName: 'White',
        colorCode: 1,
        serial: 'PC0IB04009000210',
        barcode: '021425056',
        count: 134,
        mutableCrc: 0x4C9DE0D1,
        fixedCrc: 0x479549F5,
      );
    });

    test(
      'all observed and requested color names have explicit translations',
      () {
        final cases = <(String, String, List<int>)>[
          ('黑色', 'Black', const [0xBA, 0xDA, 0xC9, 0xAB]),
          ('白色', 'White', const [0xB0, 0xD7, 0xC9, 0xAB]),
          ('金色', 'Gold', const [0xBD, 0xF0, 0xC9, 0xAB]),
          ('红色', 'Red', const [0xBA, 0xEC, 0xC9, 0xAB]),
          ('蓝色', 'Blue', const [0xC0, 0xB6, 0xC9, 0xAB]),
          ('绿色', 'Green', const [0xC2, 0xCC, 0xC9, 0xAB]),
          (
            '红黑双色',
            'Red-black dual-color',
            const [0xBA, 0xEC, 0xBA, 0xDA, 0xCB, 0xAB, 0xC9, 0xAB],
          ),
          (
            '黑色低温',
            'Black low-temperature',
            const [0xBA, 0xDA, 0xC9, 0xAB, 0xB5, 0xCD, 0xCE, 0xC2],
          ),
        ];
        for (final (name, english, bytes) in cases) {
          expect(localizeRibbonColor(name, bytes), english, reason: name);
        }
      },
    );

    test('an unmatched color preserves its text and exposes raw GBK bytes', () {
      const bytes = [0xD7, 0xCF, 0xC9, 0xAB];
      expect(
        localizeRibbonColor('紫色', bytes),
        '紫色 (translation unavailable; GBK: D7CFC9AB)',
      );
      expect(localizeRibbonColor('', bytes), 'Unknown text (GBK: D7CFC9AB)');
    });

    test('paper validation still rejects media type 6 and zero height', () {
      final image = File(
        'test/fixtures/ribbon_black_1DA743E6221080.bin',
      ).readAsBytesSync();
      final payload = Uint8List.fromList(image.sublist(20, 140));

      expect(() => payloadToParameters(payload), throwsA(isA<FieldError>()));
      expect(
        payloadToParameters(payload, validateForWriting: false).mediaType,
        6,
      );
    });
  });
}
