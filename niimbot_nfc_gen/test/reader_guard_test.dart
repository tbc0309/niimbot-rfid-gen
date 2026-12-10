import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/nfc/reader_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('niimbot_nfc_gen/reader_guard');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('restore calls the native foreground reader guard', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });

    await restoreReaderGuard();

    expect(calls, hasLength(1));
    expect(calls.single.method, 'restore');
  });

  test(
    'restart requests a fresh discovery for an already present tag',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });

      await restartReaderGuard();

      expect(calls, hasLength(1));
      expect(calls.single.method, 'restart');
    },
  );

  test('a host without the Android guard does not throw', () async {
    await expectLater(restoreReaderGuard(), completes);
    await expectLater(restartReaderGuard(), completes);
  });
}
