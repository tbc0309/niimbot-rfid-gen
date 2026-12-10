// Widget tests for the write screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/generator.dart';
import 'package:niimbot_nfc_gen/core/nfc/roll_reader.dart';
import 'package:niimbot_nfc_gen/core/nfc/write_runner.dart';
import 'package:niimbot_nfc_gen/ui/app.dart';
import 'package:niimbot_nfc_gen/ui/decoder/decoder_page.dart';
import 'package:niimbot_nfc_gen/ui/write/field_hint.dart';
import 'package:niimbot_nfc_gen/ui/write/roll_form.dart';
import 'package:niimbot_nfc_gen/ui/write/write_controller.dart';

/// Custom is the default selection, so this only makes it explicit.
Future<void> showCustom(WidgetTester tester) async {
  await tester.tap(find.byType(DropdownButtonFormField<int>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Custom…').last);
  await tester.pumpAndSettle();
}

TextFormField fieldFor(WidgetTester tester, String label) =>
    tester.widget<TextFormField>(find.widgetWithText(TextFormField, label));

FilledButton writeButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const ValueKey('write-button')));

void main() {
  // The form is taller than the default 800x600 test surface, and ListView
  // builds lazily, so anything below the fold would simply not exist.
  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('renders the roll form defaulted to Custom', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    expect(find.byType(RollForm), findsOneWidget);
    expect(find.text('Roll details'), findsOneWidget);
    expect(find.text('Tag'), findsOneWidget);
    expect(find.textContaining('Chip storage'), findsNothing);
    expect(find.textContaining('Automatic tests'), findsNothing);
    expect(find.textContaining('not verified'), findsNothing);
    expect(find.textContaining('Tested with'), findsNothing);

    // Custom is preselected, so the fields are on screen and the quantity is
    // the largest a tag can carry, not the 230 of the 30307 profile. Derived
    // usage belongs with its input; technical profile chips are not useful.
    expect(find.text('custom'), findsNothing);
    expect(find.text('niimbot-30307-50x30'), findsNothing);
    expect(
      find.text('Usage limit stored on tag: 65534 (nominal quantity × 1.2)'),
      findsOneWidget,
    );
    expect(fieldFor(tester, 'Quantity').initialValue, '54612');
  });

  testWidgets('the write button is disabled until a UID is scanned', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    expect(writeButton(tester).onPressed, isNull);
  });

  testWidgets('an out-of-range quantity shows the generator message', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();
    await showCustom(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Quantity'),
      '99999',
    );
    await tester.pumpAndSettle();

    // computeUsageLimit's own message, not one invented by the UI.
    expect(
      find.textContaining('must be a whole number from 1 to'),
      findsOneWidget,
    );
    expect(writeButton(tester).onPressed, isNull);
  });

  testWidgets('a valid quantity clears the error again', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();
    await showCustom(tester);

    final quantity = find.widgetWithText(TextFormField, 'Quantity');
    await tester.enterText(quantity, '99999');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('must be a whole number from 1 to'),
      findsOneWidget,
    );

    await tester.enterText(quantity, '100');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('must be a whole number from 1 to'),
      findsNothing,
    );
    expect(
      find.text('Usage limit stored on tag: 120 (nominal quantity × 1.2)'),
      findsOneWidget,
    );
  });

  testWidgets('continuous media disables length and gap', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();
    await showCustom(tester);

    expect(fieldFor(tester, 'Length (mm)').enabled, isTrue);
    expect(fieldFor(tester, 'Gap (mm)').enabled, isTrue);

    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuous media').last);
    await tester.pumpAndSettle();

    expect(fieldFor(tester, 'Length (mm)').enabled, isFalse);
    expect(fieldFor(tester, 'Gap (mm)').enabled, isFalse);

    // The generator zeroes both for media type 3, so the form shows that.
    expect(fieldFor(tester, 'Length (mm)').initialValue, '0');
    expect(fieldFor(tester, 'Gap (mm)').initialValue, '0');
  });

  testWidgets('a scanned UID enables the write button', (tester) async {
    useTallSurface(tester);
    final controller = WriteController();
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pumpAndSettle();

    controller.applyScannedUid('1DE1A193101080');
    await tester.pumpAndSettle();

    expect(writeButton(tester).onPressed, isNotNull);
  });

  testWidgets('UID is read-only and explains that scanning fills it', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    final uidForm = find.widgetWithText(TextFormField, 'UID');
    final uidField = tester.widget<TextField>(
      find.descendant(of: uidForm, matching: find.byType(TextField)),
    );
    expect(uidField.readOnly, isTrue);
    final helper = uidField.decoration?.helper;
    expect(helper, isA<FieldHint>());
    expect(
      (helper! as FieldHint).text,
      'Factory UID of the physical chip. Filled only by scanning; never generated randomly.',
    );
    expect(find.text('Scan the physical tag to fill its UID.'), findsOneWidget);
    expect(writeButton(tester).onPressed, isNull);
  });

  testWidgets('the known password chips fill the password field', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, '00000000'));
    await tester.pumpAndSettle();

    expect(find.text('Password'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.widgetWithText(TextFormField, 'Password'))
          .initialValue,
      '00000000',
    );
  });

  testWidgets('a scanned UID appears in the field, not just the log', (
    tester,
  ) async {
    useTallSurface(tester);
    final controller = WriteController();
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pumpAndSettle();

    TextFormField uidField() =>
        tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'UID'));

    expect(uidField().initialValue, isEmpty);

    // What scan() does once the tag has answered.
    controller.applyScannedUid('1DE1A193101080');
    await tester.pumpAndSettle();

    // Regression: initialValue is read only when the field state is created, so
    // without the revision key this stayed empty and the user saw nothing.
    expect(uidField().initialValue, '1DE1A193101080');
    expect(find.text('1DE1A193101080'), findsOneWidget);
  });

  testWidgets('a scanned roll refreshes every visible form field', (
    tester,
  ) async {
    useTallSurface(tester);
    final controller = WriteController();
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pumpAndSettle();

    controller.applyScannedRoll(
      RollInfo(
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
      ),
    );
    await tester.pumpAndSettle();

    expect(fieldFor(tester, 'Width (mm)').initialValue, '20');
    expect(fieldFor(tester, 'Length (mm)').initialValue, '6');
    expect(fieldFor(tester, 'Gap (mm)').initialValue, '6');
    expect(fieldFor(tester, 'Quantity').initialValue, '830');
    expect(fieldFor(tester, 'Serial').initialValue, 'PK0IB30879000002');
    expect(
      fieldFor(tester, 'Barcode (optional)').initialValue,
      '113026065',
    );
    expect(fieldFor(tester, 'Density').initialValue, '10');
    expect(fieldFor(tester, 'Print density').initialValue, '6');
    expect(fieldFor(tester, 'Light transmission').initialValue, '5');
    expect(fieldFor(tester, 'UID').initialValue, '1D2E2F5E1F1080');
    expect(
      tester
          .widget<DropdownButtonFormField<TagType>>(
            find.byType(DropdownButtonFormField<TagType>),
          )
          .initialValue,
      TagType.ntag216,
    );
    expect(find.text('1D2E2F5E1F1080'), findsOneWidget);
    expect(find.text('PK0IB30879000002'), findsOneWidget);
  });

  testWidgets('a long quantity error wraps instead of ellipsising', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();
    await showCustom(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Quantity'),
      '99999',
    );
    await tester.pumpAndSettle();

    final error = tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere((t) => (t.data ?? '').contains('whole number from 1 to'));
    expect(error.softWrap, isTrue);
    expect(error.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('the drawer opens the decoder', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    // The write page is home.
    expect(find.byType(RollForm), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Decoder'), findsOneWidget);

    await tester.tap(find.text('Decoder'));
    await tester.pumpAndSettle();

    expect(find.byType(DecoderPage), findsOneWidget);
    expect(find.text('Scan tag'), findsOneWidget);
    // The drawer closed rather than stacking on top of the new page.
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('the log page opens from the header action', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(const NfcWriterApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.receipt_long));
    await tester.pumpAndSettle();

    expect(find.text('Transaction log'), findsOneWidget);
    expect(find.byIcon(Icons.copy_all), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
  });

  testWidgets('random serial keeps its prefix and refreshes the field', (
    tester,
  ) async {
    useTallSurface(tester);
    final controller = WriteController()..setSerial('PK0IB30879000002');
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('random-serial-button')));
    await tester.pumpAndSettle();

    expect(controller.serial, matches(RegExp(r'^PK0I[0-9]{12}$')));
    expect(fieldFor(tester, 'Serial').initialValue, controller.serial);
  });

  testWidgets('busy state locks every plan input and navigation', (
    tester,
  ) async {
    useTallSurface(tester);
    final controller = WriteController()
      ..setUid('1D2E2F5E1F1080')
      ..busy = true;
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    // The busy spinner is intentionally continuous, so pumpAndSettle would
    // never finish. Two frames are enough to build the locked controls.
    await tester.pump();
    await tester.pump();

    for (final field in tester.widgetList<TextFormField>(
      find.byType(TextFormField),
    )) {
      expect(field.enabled, isFalse);
    }
    for (final dropdown in tester.widgetList<DropdownButtonFormField<int>>(
      find.byType(DropdownButtonFormField<int>),
    )) {
      expect(dropdown.onChanged, isNull);
    }
    expect(
      tester
          .widget<DropdownButtonFormField<TagType>>(
            find.byType(DropdownButtonFormField<TagType>),
          )
          .onChanged,
      isNull,
    );
    for (final chip in tester.widgetList<ActionChip>(find.byType(ActionChip))) {
      expect(chip.onPressed, isNull);
    }
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('scan-button')))
          .onPressed,
      isNull,
    );
    expect(writeButton(tester).onPressed, isNull);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).drawer, isNull);
  });

  testWidgets('a completed write has a three-second duplicate guard', (
    tester,
  ) async {
    useTallSurface(tester);
    final controller = WriteController()
      ..setUid('1D2E2F5E1F1080')
      ..report = const WriteReport(
        outcomes: [PageOutcome(page: 5, status: PageStatus.written)],
        warnings: [],
      )
      ..startResultCooldownForTest();
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pump();

    expect(writeButton(tester).onPressed, isNull);
    expect(find.text('Wait 3 seconds…'), findsOneWidget);
    final disabledBackground = writeButton(
      tester,
    ).style?.backgroundColor?.resolve(const {WidgetState.disabled});
    expect(disabledBackground, isNotNull);

    await tester.pump(const Duration(milliseconds: 2999));
    expect(writeButton(tester).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(writeButton(tester).onPressed, isNotNull);
    expect(find.text('Write again'), findsOneWidget);
  });

  testWidgets('editing a parameter removes a stale result', (tester) async {
    useTallSurface(tester);
    final controller = WriteController()
      ..setUid('1D2E2F5E1F1080')
      ..report = const WriteReport(outcomes: [], warnings: []);
    await tester.pumpWidget(NfcWriterApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('Written and verified'), findsOneWidget);

    controller.setField('density', '10');
    await tester.pumpAndSettle();
    expect(find.text('Written and verified'), findsNothing);
    expect(controller.report, isNull);
  });
}
