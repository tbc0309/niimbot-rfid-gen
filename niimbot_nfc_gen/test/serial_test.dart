import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator/serial.dart';

void main() {
  test('random serial has four prefix characters and twelve digits', () {
    final value = generateRandomSerial(
      current: 'PK0IB30879000002',
      random: Random(42),
    );
    expect(value, hasLength(16));
    expect(value, matches(RegExp(r'^PK0I[0-9]{12}$')));
  });

  test('regeneration keeps the observed prefix and changes the suffix', () {
    final random = Random(7);
    final first = generateRandomSerial(
      current: 'PD0IC04407000002',
      random: random,
    );
    final second = generateRandomSerial(current: first, random: random);
    expect(first.substring(0, 4), 'PD0I');
    expect(second.substring(0, 4), 'PD0I');
    expect(second.substring(4), isNot(first.substring(4)));
  });

  test(
    'missing or non-alphanumeric prefix uses the neutral template prefix',
    () {
      for (final current in [null, '', 'P*0I701367002491', 'abc']) {
        expect(
          generateRandomSerial(current: current, random: Random(1)),
          matches(RegExp(r'^PC0I[0-9]{12}$')),
        );
      }
    },
  );
}
