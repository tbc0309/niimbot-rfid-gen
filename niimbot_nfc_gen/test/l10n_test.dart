import 'package:flutter_test/flutter_test.dart';
import 'package:niimbot_nfc_gen/core/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguage.locale = AppLocale.english;
  });

  tearDown(() => appLanguage.locale = AppLocale.english);

  test('language defaults to English when no choice was saved', () async {
    await appLanguage.load();

    expect(appLanguage.locale, AppLocale.english);
  });

  test('selected Chinese locale survives a fresh app start', () async {
    await appLanguage.toggle();
    expect(appLanguage.locale, AppLocale.chinese);

    // Simulate a new process restoring state before runApp().
    appLanguage.locale = AppLocale.english;
    await appLanguage.load();

    expect(appLanguage.locale, AppLocale.chinese);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('app_locale'), 'zh');
  });

  test('switching back to English is also persisted', () async {
    SharedPreferences.setMockInitialValues({'app_locale': 'zh'});
    await appLanguage.load();
    await appLanguage.toggle();

    appLanguage.locale = AppLocale.chinese;
    await appLanguage.load();

    expect(appLanguage.locale, AppLocale.english);
  });
}
