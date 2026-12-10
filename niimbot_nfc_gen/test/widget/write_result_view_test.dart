import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/l10n.dart';
import 'package:niimbot_nfc_gen/core/nfc/write_runner.dart';
import 'package:niimbot_nfc_gen/ui/write/write_result_view.dart';

Future<void> showReport(WidgetTester tester, WriteReport report) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: WriteResultView(report: report)),
    ),
  );
}

void main() {
  tearDown(() => appLanguage.locale = AppLocale.english);

  testWidgets('a fully verified report says written and verified', (
    tester,
  ) async {
    await showReport(
      tester,
      const WriteReport(
        outcomes: [PageOutcome(page: 5, status: PageStatus.written)],
        warnings: [],
      ),
    );
    expect(find.text('Written and verified'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('permanent lock protection is a warning, not a failure', (
    tester,
  ) async {
    await showReport(
      tester,
      const WriteReport(
        outcomes: [PageOutcome(page: 5, status: PageStatus.notWritten)],
        warnings: [],
        fatalError:
            'Target pages are permanently locked by the chip: 7–34. Nothing was written. This hardware restriction cannot be bypassed by disabling software protection. Use an unlocked blank NTAG.',
        permanentLockPages: '7–34',
      ),
    );
    expect(find.text('Protected; nothing written'), findsOneWidget);
    expect(find.text('Write failed'), findsNothing);
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsNothing);
    expect(find.textContaining('hardware restriction'), findsOneWidget);
  });

  testWidgets('rejected pages are not presented as complete success', (
    tester,
  ) async {
    await showReport(
      tester,
      const WriteReport(
        outcomes: [
          PageOutcome(page: 5, status: PageStatus.written),
          PageOutcome(
            page: 43,
            status: PageStatus.failed,
            warning: 'page 43 was rejected; its original bytes were kept',
          ),
        ],
        warnings: ['page 43 was rejected; its original bytes were kept'],
      ),
    );
    expect(find.text('Completed with warnings'), findsOneWidget);
    expect(find.text('Written'), findsNothing);
    expect(find.textContaining('1 rejected'), findsOneWidget);
  });

  testWidgets('dark mode uses high-contrast success and warning colours', (
    tester,
  ) async {
    for (final (report, title, colour) in [
      (
        const WriteReport(outcomes: [], warnings: []),
        'Written and verified',
        const Color(0xFF81C784),
      ),
      (
        const WriteReport(
          outcomes: [PageOutcome(page: 5, status: PageStatus.mismatched)],
          warnings: ['page 5 could not be verified'],
        ),
        'Completed with warnings',
        const Color(0xFFFFB74D),
      ),
      (
        const WriteReport(
          outcomes: [PageOutcome(page: 5, status: PageStatus.notWritten)],
          warnings: [],
          fatalError: 'permanently locked',
          permanentLockPages: '7–34',
        ),
        'Protected; nothing written',
        const Color(0xFFFFB74D),
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: ThemeMode.dark,
          home: Scaffold(body: WriteResultView(report: report)),
        ),
      );
      final text = tester.widget<Text>(find.text(title));
      expect(text.style?.color, colour);
    }
  });

  testWidgets('Chinese result and page tooltips are localised', (tester) async {
    appLanguage.locale = AppLocale.chinese;
    await showReport(
      tester,
      const WriteReport(
        outcomes: [
          PageOutcome(
            page: 5,
            status: PageStatus.mismatched,
            warning: '第 5 页无法验证',
          ),
        ],
        warnings: ['第 5 页无法验证'],
      ),
    );
    expect(find.text('完成，但有警告'), findsOneWidget);
    expect(find.text('警告'), findsOneWidget);
    expect(find.text('第 5 页无法验证'), findsOneWidget);
    expect(find.byTooltip('第 5 页：写入后未确认'), findsOneWidget);
  });

  testWidgets('Chinese permanent lock protection explains the hardware limit', (
    tester,
  ) async {
    appLanguage.locale = AppLocale.chinese;
    await showReport(
      tester,
      const WriteReport(
        outcomes: [PageOutcome(page: 5, status: PageStatus.notWritten)],
        warnings: [],
        fatalError:
            '目标页面已被芯片永久锁定：7–34，未写入任何内容。这是硬件限制，关闭软件保护也无法绕过。请使用未锁定的空白 NTAG 标签。',
        permanentLockPages: '7–34',
      ),
    );
    expect(find.text('已保护，未写入'), findsOneWidget);
    expect(find.text('写入失败'), findsNothing);
    expect(find.textContaining('关闭软件保护也无法绕过'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);

    appLanguage.locale = AppLocale.english;
    await showReport(
      tester,
      const WriteReport(
        outcomes: [PageOutcome(page: 5, status: PageStatus.notWritten)],
        warnings: [],
        fatalError: '目标页面已被芯片永久锁定：7–34，未写入任何内容。',
        permanentLockPages: '7–34',
      ),
    );
    expect(find.text('Protected; nothing written'), findsOneWidget);
    expect(find.textContaining('hardware restriction'), findsOneWidget);
    expect(find.textContaining('关闭软件保护'), findsNothing);
  });
}
