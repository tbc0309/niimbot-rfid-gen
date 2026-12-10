import 'dart:typed_data';

import 'package:niimbot_nfc_gen/core/nfc/flutter_nfc_session.dart';
import 'package:test/test.dart';

void main() {
  test('an empty response is shown as an ACK', () {
    expect(describeTransceiveResponse(Uint8List(0)), '[empty: ACK]');
  });

  test('a one-byte response is decoded as a status', () {
    expect(
      describeTransceiveResponse(Uint8List.fromList([0x0a])),
      contains('ACK'),
    );
  });

  test('READ data is not mislabelled as a missing ACK or NAK', () {
    final response = Uint8List.fromList(List<int>.generate(16, (i) => i));
    final formatted = describeTransceiveResponse(response);

    expect(formatted, contains('00 01 02 03'));
    expect(formatted, isNot(contains('ACK')));
    expect(formatted, isNot(contains('NAK')));
  });

  test('a two-byte PACK is shown as data without an ACK or NAK label', () {
    final formatted = describeTransceiveResponse(
      Uint8List.fromList([0x55, 0x55]),
    );

    expect(formatted, '[55 55]');
  });
}
