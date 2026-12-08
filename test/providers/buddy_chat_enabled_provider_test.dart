import 'package:belly_buddy/models/app_config.dart';
import 'package:belly_buddy/providers/app_config_provider.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<bool> _enabled({
  required bool? switchOn,
  required String? userId,
}) async {
  final container = ProviderContainer(
    overrides: [
      currentUserIdProvider.overrideWithValue(userId),
      appConfigProvider.overrideWith(
        (ref) => switchOn == null
            ? Future<AppConfig>.error(StateError('offline'))
            : AppConfig(
                minimum: '1.0.0',
                latest: '1.0.0',
                buddyChatEnabled: switchOn,
              ),
      ),
    ],
  );
  addTearDown(container.dispose);
  try {
    await container.read(appConfigProvider.future);
  } catch (_) {}
  return container.read(buddyChatEnabledProvider);
}

void main() {
  test('on when the switch is on and a user is signed in', () async {
    expect(await _enabled(switchOn: true, userId: 'u1'), isTrue);
  });

  test('off when the switch is off', () async {
    expect(await _enabled(switchOn: false, userId: 'u1'), isFalse);
  });

  test('off when signed out', () async {
    expect(await _enabled(switchOn: true, userId: null), isFalse);
  });

  test('off when the config could not be read', () async {
    expect(await _enabled(switchOn: null, userId: 'u1'), isFalse);
  });
}
