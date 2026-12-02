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
import 'tolerance_test_provider.dart';
import 'user_scoped_refresh.dart';

/// The open test offer of the user's dietitian, or null (none, signed out,
/// or the first fetch failed: no card then). Loads again when the app is
/// back in the foreground ([appForegroundProvider]), keeping the offer
/// shown. Accepting starts the normal test and refreshes it; declining
/// drops the offer.
class DietitianTestOfferNotifier extends AsyncNotifier<DietitianTestOffer?>
    with UserScopedRefresh<DietitianTestOffer?> {
  static const _log = AppLogger('DietitianTestOffer');

  @override
  Future<DietitianTestOffer?> build() async {
    ref.listen(appForegroundProvider, (_, _) => unawaited(refresh()));
    if (ref.watch(currentUserIdProvider) == null) return null;
    return _fetch();
  }

  Future<DietitianTestOffer?> _fetch() async =>
      (await ref.read(dietitianTestOfferServiceProvider).fetch()).firstOrNull;

  /// Loads the offer again, keeping what is shown while it runs.
  Future<void> refresh() => refreshWith((_) => _fetch(), _log);

  /// Answers the shown offer; null on success, else core's German message
  /// (or a generic one). A refusal by core (4xx) loads again, as the offer
  /// may be gone. A second answer meanwhile is dropped
  /// ([dietitianTestOfferBusyProvider]).
  Future<String?> answer({required bool accept}) async {
    final offer = state.value;
    final busy = ref.read(dietitianTestOfferBusyProvider.notifier);
    if (offer == null || ref.read(dietitianTestOfferBusyProvider)) return null;
    busy.set(true);
    try {
      await ref
          .read(dietitianTestOfferServiceProvider)
          .answer(offer.id, accept: accept);
    } on FunctionException catch (e) {
      _log.error('answer failed: status ${e.status}');
      if (e.status >= 400 && e.status < 500) unawaited(refresh());
      return e.errorMessage(orMessage: true) ?? ErrorCopy.generic;
    } catch (e) {
      _log.error('answer failed: ${e.runtimeType}');
      return ErrorCopy.generic;
    } finally {
      busy.set(false);
    }
    state = const AsyncData(null);
    if (accept) unawaited(ref.read(toleranceTestActionsProvider).refresh());
    return null;
  }
}

final dietitianTestOfferProvider =
    AsyncNotifierProvider<DietitianTestOfferNotifier, DietitianTestOffer?>(
      DietitianTestOfferNotifier.new,
      retry: noRetry,
    );

/// Whether an answer to the offer is under way (the card's buttons wait).
class DietitianTestOfferBusy extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final dietitianTestOfferBusyProvider =
    NotifierProvider<DietitianTestOfferBusy, bool>(DietitianTestOfferBusy.new);
