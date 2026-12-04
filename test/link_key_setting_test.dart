import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  const key = '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';

  test('no key until the admin sets one', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = await AppSettings.load();
    expect(settings.key, '');
    await settings.update(key: ' $key ');
    expect(settings.key, key);
    expect((await AppSettings.load()).key, key);
  });

  test('a text that is no key is kept as typed, so the link refuses it', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = await AppSettings.load();
    await settings.update(key: 'not a key');
    expect(settings.key, 'not a key');
  });
}
