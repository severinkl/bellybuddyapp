import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/practice_info.dart';
import 'package:belly_buddy/providers/app_foreground_provider.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/providers/practice_provider.dart';
import 'package:belly_buddy/providers/shares_provider.dart';
import 'package:belly_buddy/services/practice_service.dart';

import '../helpers/share_fakes.dart';

class _Shares extends SharesNotifier {
  _Shares(this.initial);

  final List<DataShare> initial;

  @override
  Future<List<DataShare>> build() async => initial;

  void set(List<DataShare> shares) => state = AsyncData(shares);
}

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

  late _Shares shares;

  ProviderContainer make(_Service service, {String? user = 'u1'}) {
    shares = _Shares([testDietitianShare()]);
    final c = ProviderContainer.test(
      overrides: [
        sharesProvider.overrideWith(() => shares),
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
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(s.fetches, 1);
    expect(c.read(practiceProvider).value!.name, 'Praxis Berger');
  });

  test('a failed load is tried again on the next foreground at once', () async {
    final s = _Service()..error = Exception('offline');
    final c = make(s);
    expect(await c.read(practiceProvider.future), isNull);
    s.error = null;
    c.read(appForegroundProvider.notifier).state++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(s.fetches, 2);
    expect(c.read(practiceProvider).value!.name, 'Praxis Berger');
  });

  test(
    'a changed set of connections reloads at once, keeping the value',
    () async {
      final s = _Service();
      final c = make(s);
      await c.read(practiceProvider.future);
      await c.read(sharesProvider.future);
      shares.set([
        testDietitianShare(),
        testDietitianShare(id: 'd2', dietitianId: 'dt2'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(s.fetches, 2);
      expect(c.read(practiceProvider).value!.name, 'Praxis Berger');
    },
  );

  test('an unrelated share change does not reload', () async {
    final s = _Service();
    final c = make(s);
    await c.read(practiceProvider.future);
    await c.read(sharesProvider.future);
    shares.set([testDietitianShare(), testShare(id: 'link1')]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(s.fetches, 1);
  });
}
