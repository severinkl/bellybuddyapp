import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/dietitian_test_offer.dart';
import 'edge_function_service.dart';

/// Core's `tolerance-test-offers`: the open offers of the user's
/// dietitians and the answer to one. The function takes POST only: the
/// body's `action` says which.
class DietitianTestOfferService {
  DietitianTestOfferService(this._functions);

  final EdgeFunctionService _functions;

  static const _function = 'tolerance-test-offers';

  /// The open offers, the newest first as core sends them. Failures
  /// (offline, 403) are rethrown.
  Future<List<DietitianTestOffer>> fetch() async =>
      DietitianTestOffer.listFromJson(
        await _functions.invoke(_function, body: {'action': 'list'}),
      );

  /// Accepts ([accept]) or declines the offer [id]. A [FunctionException]
  /// carries core's German `error` for a refusal (409: a test is active).
  Future<void> answer(String id, {required bool accept}) async {
    await _functions.invoke(
      _function,
      body: {
        'action': 'answer',
        'id': id,
        'answer': accept ? 'accept' : 'decline',
      },
    );
  }
}

final dietitianTestOfferServiceProvider = Provider<DietitianTestOfferService>(
  (ref) => DietitianTestOfferService(ref.watch(edgeFunctionServiceProvider)),
);
