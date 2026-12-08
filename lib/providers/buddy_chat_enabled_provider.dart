import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_config_provider.dart';
import 'auth_provider.dart';

/// Whether the Buddy chat is available: the remote switch
/// (`buddy_chat_enabled`) is on and a user is signed in. A missing or failed
/// config read means off.
final buddyChatEnabledProvider = Provider<bool>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return false;
  return ref.watch(appConfigProvider).value?.buddyChatEnabled == true;
});
