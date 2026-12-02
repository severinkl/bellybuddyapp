import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/practice_info.dart';
import 'package:belly_buddy/providers/app_foreground_provider.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/practice_provider.dart';
import 'package:belly_buddy/services/practice_service.dart';

class _Service implements PracticeService {
  int fetches = 0;
  Object? error;

  @override
  Future<PracticeInfo?> fetch() async {
    fetches++;
    if (error != null) throw error!;
    return const PracticeInfo(name: 'Praxis Berger');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer make(_Service service, {String? user = 'u1'}) {
    final c = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue(user),
        practiceServiceProvider.overrideWithValue(service),
      ],
    );
    return c;
  }

  test('loads the practice', () async {
    final c = make(_Service());
    expect((await c.read(practiceProvider.future))!.name, 'Praxis Berger');
  });

  test('nobody signed in: no practice, no call', () async {
    final s = _Service();
    final c = make(s, user: null);
    expect(await c.read(practiceProvider.future), isNull);
    expect(s.fetches, 0);
  });

  test('a failed load is no practice', () async {
    final s = _Service()..error = Exception('offline');
    expect(await make(s).read(practiceProvider.future), isNull);
  });

  test('a return to the foreground within 10 minutes loads nothing', () async {
    final s = _Service();
    final c = make(s);
    await c.read(practiceProvider.future);
    c.read(appForegroundProvider.notifier).state++;
    await Future<void>.delayed(Duration.zero);
    expect(s.fetches, 1);
    expect(c.read(practiceProvider).value!.name, 'Praxis Berger');
  });
}
