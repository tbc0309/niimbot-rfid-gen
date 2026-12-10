import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/l10n.dart';
import 'package:niimbot_nfc_gen/ui/app.dart';
import 'package:niimbot_nfc_gen/ui/decoder/decoder_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguage.locale = AppLocale.english;
  });
  tearDown(() => appLanguage.locale = AppLocale.english);

  testWidgets('Chinese drawer and decoder use Chinese labels', (tester) async {
    await tester.pumpWidget(const NfcWriterApp());
    expect(find.text('NIIMBOT NFC Writer'), findsOneWidget);

    appLanguage.toggle();
    await tester.pumpAndSettle();
    expect(find.text('精臣NFC读写'), findsOneWidget);
    expect(find.byTooltip('打开导航菜单'), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsNothing);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('读取与解析'));
    await tester.pumpAndSettle();

    expect(find.byType(DecoderPage), findsOneWidget);
    expect(find.text('读取与解析'), findsOneWidget);
    expect(find.text('扫描标签'), findsOneWidget);
    expect(find.text('加载备份'), findsOneWidget);
    expect(find.text('Load backup'), findsNothing);
    expect(find.text('Waiting for a tag…'), findsNothing);
  });

  testWidgets('language switch refreshes existing field errors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();
    expect(find.text('Scan the physical tag to fill its UID.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('切换为中文'));
    await tester.pumpAndSettle();

    expect(find.text('请扫描实体标签以读取 UID。'), findsOneWidget);
    expect(find.text('Scan the physical tag to fill its UID.'), findsNothing);
    expect(find.textContaining('芯片总容量'), findsNothing);
    expect(find.textContaining('尚未验证'), findsNothing);
    expect(find.textContaining('固件'), findsNothing);

    await tester.tap(find.byType(DropdownButtonFormField<TagType>));
    await tester.pumpAndSettle();
    expect(find.text('NTAG215 · 实验性支持'), findsOneWidget);
    expect(find.text('NTAG215 · experimental'), findsNothing);
    await tester.tap(find.text('NTAG215 · 实验性支持').last);
    await tester.pumpAndSettle();
    expect(find.text('NTAG215 · 实验性支持'), findsOneWidget);
    expect(find.text('NTAG215 · experimental'), findsNothing);
  });

  testWidgets('Chinese log page localises its title and actions', (
    tester,
  ) async {
    await tester.pumpWidget(const NfcWriterApp());
    appLanguage.toggle();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.receipt_long));
    await tester.pumpAndSettle();

    expect(find.text('通信日志'), findsOneWidget);
    expect(find.byTooltip('复制'), findsOneWidget);
    expect(find.byTooltip('清空'), findsOneWidget);
  });
}
