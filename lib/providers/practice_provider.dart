import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/practice_info.dart';
import '../services/practice_service.dart';
import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';

const _log = AppLogger('PracticeProvider');

/// The practice that accompanies the user, loaded again when the app is back
/// in the foreground. Null without a signed-in user, a dietitian, or when
/// the call fails: the card is an extra, never an error.
final practiceProvider = FutureProvider<PracticeInfo?>((ref) async {
  ref.watch(appForegroundProvider);
  if (ref.watch(currentUserIdProvider) == null) return null;
  try {
    return await ref.read(practiceServiceProvider).fetch();
  } catch (e) {
    _log.error('loading the practice failed: ${e.runtimeType}');
    return null;
  }
});
