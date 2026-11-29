import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_profile.dart';
import '../router/route_names.dart';
import 'auth_provider.dart';
import 'profile_provider.dart';

/// Whether the registration wizard runs: set by the wizard from its first
/// step until it leaves. Meanwhile the consent gate leaves `/registration`
/// alone (the account's empty row, created at sign-up, has no consent yet)
/// and the registration gate redirects nowhere.
///
/// Held by one wizard at a time ([begin]'s owner): a wizard leaving
/// ([end]) never clears the flag of one that took over since.
class RegistrationInProgress extends Notifier<bool> {
  Object? _owner;

  @override
  bool build() => false;

  void begin(Object owner) {
    _owner = owner;
    state = true;
  }

  void end(Object owner) {
    if (!ref.mounted || !identical(_owner, owner)) return;
    _owner = null;
    state = false;
  }
}

final registrationInProgressProvider =
    NotifierProvider<RegistrationInProgress, bool>(RegistrationInProgress.new);

/// The resumed wizard: the registration of a signed-in account, without the
/// sign-up steps.
const resumedRegistrationLocation =
    '${RoutePaths.registration}?$registrationResumeParam=1';

/// Whether [profile] still has to go through the wizard: no row, or a row
/// without `registered_at`.
bool needsRegistration(UserProfile? profile) => profile?.registeredAt == null;

/// The registration gate: a signed-in user whose loaded profile never
/// finished the wizard goes to the resumed wizard, from everywhere except
/// the wizard itself and not while it runs ([inProgress]). Null (stay)
/// otherwise, also while the profile loads or failed to load.
String? registrationRedirect({
  required bool authenticated,
  required UserProfile? profile,
  required bool profileLoaded,
  required bool inProgress,
  required String path,
}) {
  if (!authenticated || !profileLoaded || inProgress) return null;
  if (!needsRegistration(profile) || path == RoutePaths.registration) {
    return null;
  }
  return resumedRegistrationLocation;
}

/// Whether the signed-in user's own profile has loaded (not one left over
/// from before the sign-in, not a loading or failed one).
bool profileLoadedFor(Ref ref) =>
    ref.read(profileProvider) is AsyncData<UserProfile?> &&
    ref.read(profileProvider.notifier).loadedFor ==
        ref.read(currentUserIdProvider);

/// True while the signed-in user's loaded profile still needs the wizard;
/// the router refreshes on it.
final registrationRequiredProvider = Provider<bool>((ref) {
  if (!ref.watch(isAuthenticatedProvider)) return false;
  // Watched so the flag follows them; [profileLoadedFor] reads them.
  final profile = ref.watch(profileProvider);
  ref.watch(currentUserIdProvider);
  return profileLoadedFor(ref) && needsRegistration(profile.value);
});
