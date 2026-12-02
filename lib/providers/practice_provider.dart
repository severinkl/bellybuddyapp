import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/data_share.dart';

import '../models/practice_info.dart';
import '../services/practice_service.dart';
import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'shares_provider.dart';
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

  /// When the practice last loaded successfully; a failed load leaves it
  /// stale, so the next foreground tries again.
  DateTime _loadedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<PracticeInfo?> _fetch() async {
    final practice = await ref.read(practiceServiceProvider).fetch();
    _loadedAt = DateTime.now();
    return practice;
  }

  @override
  Future<PracticeInfo?> build() async {
    ref.listen(appForegroundProvider, (_, _) => _onForeground());
    // Another dietitian connected or one ended: the practice changes now,
    // whatever its age (the first load of the list is no change).
    ref.listen(sharesProvider, (previous, next) {
      final before = _connections(previous?.value);
      if (before != null && before != _connections(next.value)) {
        unawaited(refreshWith((_) => _fetch(), _log));
      }
    });
    if (ref.watch(currentUserIdProvider) == null) return null;
    try {
      return await _fetch();
    } catch (e) {
      _log.error('loading the practice failed: ${e.runtimeType}');
      return null;
    }
  }

  void _onForeground() {
    if (DateTime.now().difference(_loadedAt) < practiceMaxAge) return;
    unawaited(refreshWith((_) => _fetch(), _log));
  }
}

/// The ids of the active dietitian connections in [shares]; null while the
/// list is not loaded.
String? _connections(List<DataShare>? shares) {
  if (shares == null) return null;
  final ids = [
    for (final s in shares)
      if (s.kind == ShareKind.dietitian && s.revokedAt == null) s.id,
  ]..sort();
  return ids.join(',');
}

final practiceProvider = AsyncNotifierProvider<PracticeNotifier, PracticeInfo?>(
  PracticeNotifier.new,
);
