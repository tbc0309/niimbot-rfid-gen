import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/nfc/lock_guard.dart';
import 'package:test/test.dart';

List<int> page(List<int> bytes) => [
  ...bytes,
  ...List.filled(16 - bytes.length, 0),
];

void main() {
  const blankStatic = [0, 0, 0, 0];
  const blankDynamic = [0, 0, 0, 0];

  test('an unlocked tag has no locked target pages', () {
    expect(
      findLockedPages(
        List.generate(30, (i) => i + 5),
        TagType.ntag213,
        blankStatic,
        blankDynamic,
      ),
      isEmpty,
    );
  });

  test('the physical 20x6 sample locks pages 7 through 34', () {
    final locked = findLockedPages(
      List.generate(30, (i) => i + 5),
      TagType.ntag213,
      page([0xd1, 0xc0, 0x80, 0xff]),
      page([0xff, 0x03, 0x00, 0xbd]),
    );

    expect(locked, List.generate(28, (i) => i + 7));
  });

  test('static lock bits map pages 4 through 15 individually', () {
    final locked = findLockedPages(
      List.generate(12, (i) => i + 4),
      TagType.ntag213,
      page([0, 0, 0xf8, 0xa5]),
      blankDynamic,
    );

    expect(locked, [4, 5, 6, 7, 8, 10, 13, 15]);
  });

  test('NTAG213 dynamic bits each cover a two-page pair', () {
    final locked = findLockedPages(
      [15, 16, 17, 18, 19, 20, 21],
      TagType.ntag213,
      blankStatic,
      page([0x03, 0x00, 0x00, 0x00]),
    );

    expect(locked, [16, 17, 18, 19]);
  });

  test('NTAG215 and NTAG216 dynamic bits each cover sixteen pages', () {
    for (final type in [TagType.ntag215, TagType.ntag216]) {
      final locked = findLockedPages(
        [15, 16, 30, 31, 32, 47, 48],
        type,
        blankStatic,
        page([0x03, 0x00, 0x00, 0x00]),
      );
      expect(locked, [16, 30, 31, 32, 47], reason: type.name);
    }
  });

  test('short lock-page responses are rejected', () {
    expect(
      () => findLockedPages([5], TagType.ntag213, [0, 0, 0], blankDynamic),
      throwsArgumentError,
    );
  });
}
