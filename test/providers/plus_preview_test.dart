import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/app_config.dart';
import 'package:belly_buddy/models/plus_status.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/app_config_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/services/purchases/purchases_gateway.dart';

import '../helpers/purchases_fakes.dart';
import '../helpers/riverpod_helpers.dart';

const _a = 'user-a';
const _b = 'user-b';

/// A profile notifier whose loaded profile the test sets.
class _Profile extends ProfileNotifier {
  _Profile(this._initial);
  final UserProfile? _initial;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(_initial);

  void seed(UserProfile? profile) => state = AsyncValue.data(profile);

  void reload() => state = const AsyncValue.loading();

  void fail() =>
      state = AsyncValue.error(Exception('offline'), StackTrace.empty);
}

UserProfile _profile(String userId, {required bool preview}) =>
    UserProfile(userId: userId, paywallPreview: preview);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePurchasesGateway gateway;
  late SwitchableUserId user;

  setUp(() => gateway = FakePurchasesGateway(offerAnswer: testPlusOffer()));
  tearDown(() => gateway.dispose());

  ProviderContainer make({required bool on, UserProfile? profile}) {
    user = SwitchableUserId(_a);
    final c = createContainer(
      overrides: [
        user.override,
        purchasesGatewayProvider.overrideWithValue(gateway),
        appConfigProvider.overrideWith(
          (ref) async =>
              AppConfig(minimum: '0.0.0', latest: '0.0.0', paywallEnabled: on),
        ),
        profileProvider.overrideWith(() => _Profile(profile)),
      ],
    );
    c.listen(plusAccessProvider, (_, _) {});
    c.listen(plusProvider, (_, _) {});
    c.listen(plusOfferProvider, (_, _) {});
    return c;
  }

  /// Reads every Plus provider once the config is loaded.
  Future<void> readAll(ProviderContainer c) async {
    await c.read(appConfigProvider.future);
    await _settle();
    await c.read(plusProvider.future);
    await c.read(plusOfferProvider.future);
    c.read(plusLockedProvider);
    await _settle();
  }

  test('switch off, preview off: nothing reaches the purchases SDK', () async {
    final c = make(on: false, profile: _profile(_a, preview: false));
    await readAll(c);

    expect(c.read(paywallEnabledProvider), isFalse);
    expect(c.read(plusUserProvider), isNull);
    expect(c.read(plusProvider).value, PlusStatus.none);
    expect(c.read(plusOfferProvider).value, isNull);
    expect(c.read(plusLockedProvider), isFalse);
    expect(gateway.calls, isEmpty);
  });

  test('switch off, preview on: Plus works for this user', () async {
    final c = make(on: false, profile: _profile(_a, preview: true));
    await readAll(c);

    expect(c.read(paywallEnabledProvider), isTrue);
    expect(c.read(plusUserProvider), _a);
    expect(gateway.calls.first, 'configure:$_a');
    expect(gateway.callsNamed('logIn'), isEmpty);
    expect(c.read(plusOfferProvider).value, isNotNull);
    expect(c.read(plusLockedProvider), isTrue);
  });

  test('preview arriving with the profile after start turns Plus on', () async {
    final c = make(on: false);
    await readAll(c);
    expect(gateway.calls, isEmpty);

    (c.read(profileProvider.notifier) as _Profile).seed(
      _profile(_a, preview: true),
    );
    await readAll(c);

    expect(c.read(paywallEnabledProvider), isTrue);
    expect(gateway.calls.first, 'configure:$_a');
  });

  test(
    'a reload of the same profile keeps the preview, no SDK churn',
    () async {
      final c = make(on: false, profile: _profile(_a, preview: true));
      await readAll(c);
      final calls = [...gateway.calls];
      final seen = <bool>[];
      c.listen(paywallEnabledProvider, (_, next) => seen.add(next));

      final profile = c.read(profileProvider.notifier) as _Profile;
      profile.reload();
      await _settle();
      profile.fail();
      await _settle();
      profile.seed(_profile(_a, preview: true));
      await readAll(c);

      expect(seen, isNot(contains(false)));
      expect(c.read(paywallEnabledProvider), isTrue);
      expect(gateway.calls, calls);
    },
  );

  test('sign-out drops the preview', () async {
    final c = make(on: false, profile: _profile(_a, preview: true));
    await readAll(c);
    user.set(c, null);
    (c.read(profileProvider.notifier) as _Profile).seed(null);
    await readAll(c);
    expect(c.read(paywallEnabledProvider), isFalse);

    // The same user signs in again: on once the profile is back.
    user.set(c, _a);
    await _settle();
    expect(c.read(paywallEnabledProvider), isFalse);
    (c.read(profileProvider.notifier) as _Profile).seed(
      _profile(_a, preview: true),
    );
    await _settle();
    expect(c.read(paywallEnabledProvider), isTrue);
  });

  test("user A's preview never applies to user B", () async {
    final c = make(on: false, profile: _profile(_a, preview: true));
    await readAll(c);
    expect(gateway.calls.first, 'configure:$_a');
    final before = gateway.calls.length;

    // B signs in while A's profile is still the loaded one.
    user.set(c, _b);
    await readAll(c);
    expect(c.read(paywallEnabledProvider), isFalse);
    expect(c.read(plusUserProvider), isNull);

    (c.read(profileProvider.notifier) as _Profile).seed(
      _profile(_b, preview: false),
    );
    await readAll(c);

    expect(c.read(paywallEnabledProvider), isFalse);
    expect(c.read(plusUserProvider), isNull);
    expect(c.read(plusLockedProvider), isFalse);
    expect(gateway.callsNamed('logIn'), isEmpty);
    expect(gateway.calls.length, before);
  });

  test('switch on, preview off: unchanged', () async {
    final c = make(on: true, profile: _profile(_a, preview: false));
    await readAll(c);

    expect(c.read(paywallEnabledProvider), isTrue);
    expect(c.read(plusUserProvider), _a);
    expect(gateway.calls.first, 'configure:$_a');
    expect(c.read(plusLockedProvider), isTrue);
  });

  test('switch on, profile not loaded yet: on', () async {
    final c = make(on: true);
    await readAll(c);
    expect(c.read(paywallEnabledProvider), isTrue);
  });
}
