import 'package:belly_buddy/models/dietitian_test_offer.dart';
import 'package:belly_buddy/services/dietitian_test_offer_service.dart';

/// Core's `tolerance-test-offers`, faked: answers [offers], throws
/// [fetchError] / [answerError] when set; records the answers.
class FakeDietitianTestOfferService implements DietitianTestOfferService {
  FakeDietitianTestOfferService({this.offers = const []});

  List<DietitianTestOffer> offers;
  Object? fetchError;
  Object? answerError;
  int fetches = 0;
  final answers = <(String, bool)>[];

  @override
  Future<List<DietitianTestOffer>> fetch() async {
    fetches++;
    final e = fetchError;
    if (e != null) throw e;
    return offers;
  }

  @override
  Future<void> answer(String id, {required bool accept}) async {
    final e = answerError;
    if (e != null) throw e;
    answers.add((id, accept));
  }
}
