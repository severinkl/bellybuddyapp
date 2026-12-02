import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/dietitian_test_offer.dart';
import '../services/dietitian_test_offer_service.dart';
import '../utils/error_copy.dart';
import '../utils/function_exception_utils.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'current_test_provider.dart';
import 'tolerance_test_provider.dart';
import 'user_scoped_refresh.dart';

/// The open test offers of the user's dietitians, the newest first (empty
/// while nobody is signed in). Loads again when the app is back in the
/// foreground ([appForegroundProvider]), keeping the offers shown. An
/// answered offer leaves the list; the next one then shows
/// ([shownDietitianTestOfferProvider]). Accepting starts the normal test
/// and refreshes it.
class DietitianTestOfferNotifier extends AsyncNotifier<List<DietitianTestOffer>>
    with UserScopedRefresh<List<DietitianTestOffer>> {
  static const _log = AppLogger('DietitianTestOffer');

  /// Counts the answers, so a list fetched before one does not bring the
  /// answered offer back when it lands.
  int _changes = 0;

  @override
  Future<List<DietitianTestOffer>> build() async {
    ref.listen(appForegroundProvider, (_, _) => unawaited(refresh()));
    if (ref.watch(currentUserIdProvider) == null) return const [];
    return ref.read(dietitianTestOfferServiceProvider).fetch();
  }

  /// Loads the offers again, keeping what is shown while it runs.
  Future<void> refresh() {
    final changes = _changes;
    return refreshWith(
      (_) => ref.read(dietitianTestOfferServiceProvider).fetch(),
      _log,
      outdated: () => _changes != changes,
    );
  }

  /// Answers the first offer; null on success, else core's German message
  /// (or a generic one). A refusal by core (4xx) loads again, as the offer
  /// may be gone. A second answer meanwhile is dropped
  /// ([dietitianTestOfferAnsweringProvider]).
  Future<String?> answer({required bool accept}) async {
    final offer = state.value?.firstOrNull;
    final answering = ref.read(dietitianTestOfferAnsweringProvider.notifier);
    if (offer == null ||
        ref.read(dietitianTestOfferAnsweringProvider) != null) {
      return null;
    }
    answering.set(accept);
    try {
      // A test that is over but still active would make core refuse the
      // new one; core completes it too, this just saves the round trip.
      if (accept) {
        await ref
            .read(toleranceTestActionsProvider)
            .completeIfDone(ref.read(currentTestProvider));
        if (!ref.mounted) return null;
      }
      await ref
          .read(dietitianTestOfferServiceProvider)
          .answer(offer.id, accept: accept);
    } on FunctionException catch (e) {
      _log.error('answer failed: status ${e.status}');
      if (ref.mounted && e.status >= 400 && e.status < 500) {
        unawaited(refresh());
      }
      return e.errorMessage() ?? ErrorCopy.generic;
    } catch (e) {
      _log.error('answer failed: ${e.runtimeType}');
      return ErrorCopy.generic;
    } finally {
      if (ref.mounted) answering.set(null);
    }
    if (!ref.mounted) return null;
    _changes++;
    state = AsyncData([
      for (final o in state.value ?? const <DietitianTestOffer>[])
        if (o.id != offer.id) o,
    ]);
    if (accept) unawaited(ref.read(toleranceTestActionsProvider).refresh());
    return null;
  }
}

final dietitianTestOfferProvider =
    AsyncNotifierProvider<DietitianTestOfferNotifier, List<DietitianTestOffer>>(
      DietitianTestOfferNotifier.new,
      retry: noRetry,
    );

/// The offer the card shows: the first open one, or null (none, signed out
/// or the first fetch failed).
final shownDietitianTestOfferProvider = Provider<DietitianTestOffer?>(
  (ref) => ref.watch(dietitianTestOfferProvider).value?.firstOrNull,
);

/// The answer under way: true accepting, false declining, null none (the
/// card's buttons wait, the tapped one shows the spinner).
class DietitianTestOfferAnswering extends Notifier<bool?> {
  @override
  bool? build() => null;

  void set(bool? accept) => state = accept;
}

final dietitianTestOfferAnsweringProvider =
    NotifierProvider<DietitianTestOfferAnswering, bool?>(
      DietitianTestOfferAnswering.new,
    );
