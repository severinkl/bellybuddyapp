import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/practice_info.dart';
import '../services/practice_service.dart';
import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'user_scoped_refresh.dart';

/// How long a load stays fresh: a return to the foreground before that
/// reloads nothing.
const practiceMaxAge = Duration(minutes: 10);

/// The practice that accompanies the user. Loads again when the app is back
/// in the foreground, at most every [practiceMaxAge] and keeping the shown
/// practice meanwhile, so the card does not flash. Null without a signed-in
/// user or a dietitian; a failed first load is no practice either: the card
/// is an extra, never an error.
class PracticeNotifier extends AsyncNotifier<PracticeInfo?>
    with UserScopedRefresh<PracticeInfo?> {
  static const _log = AppLogger('PracticeProvider');

  DateTime _loadedAt = DateTime.now();

  @override
  Future<PracticeInfo?> build() async {
    ref.listen(appForegroundProvider, (_, _) => _onForeground());
    if (ref.watch(currentUserIdProvider) == null) return null;
    _loadedAt = DateTime.now();
    try {
      return await ref.read(practiceServiceProvider).fetch();
    } catch (e) {
      _log.error('loading the practice failed: ${e.runtimeType}');
      return null;
    }
  }

  void _onForeground() {
    if (DateTime.now().difference(_loadedAt) < practiceMaxAge) return;
    _loadedAt = DateTime.now();
    refreshWith((_) => ref.read(practiceServiceProvider).fetch(), _log);
  }
}

final practiceProvider = AsyncNotifierProvider<PracticeNotifier, PracticeInfo?>(
  PracticeNotifier.new,
);
