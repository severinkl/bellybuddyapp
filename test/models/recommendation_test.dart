import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/models/recommendation.dart';
import 'package:belly_buddy/models/recommendation_item.dart';

import '../helpers/fixtures.dart';

void main() {
  group('Recommendation.fromJson (tests _parseItems indirectly)', () {
    test('null recommendations field produces empty list', () {
      final rec = Recommendation.fromJson({'id': '1', 'recommendations': null});
      expect(rec.recommendations, isEmpty);
    });

    test('empty recommendations list produces empty list', () {
      final rec = Recommendation.fromJson({
        'id': '1',
        'recommendations': <dynamic>[],
      });
      expect(rec.recommendations, isEmpty);
    });

    test('valid list of maps produces RecommendationItems', () {
      final rec = Recommendation.fromJson({
        'id': '1',
        'recommendations': [
          {'type': 'try', 'ingredient': 'Ingwer', 'reason': 'Gut'},
          {'type': 'substitute', 'ingredient': 'Milch', 'reason': 'Laktose'},
        ],
      });
      expect(rec.recommendations, hasLength(2));
      expect(rec.recommendations[0], isA<RecommendationItem>());
      expect(rec.recommendations[1].type, 'substitute');
    });

    test('non-map entries are filtered out', () {
      final rec = Recommendation.fromJson({
        'id': '1',
        'recommendations': [
          {'type': 'try', 'ingredient': 'A', 'reason': 'B'},
          'not a map',
          42,
          null,
        ],
      });
      expect(rec.recommendations, hasLength(1));
      expect(rec.recommendations[0].ingredient, 'A');
    });
  });

  group('Recommendation.fromJson', () {
    test('defaults state to unrated when absent', () {
      final rec = Recommendation.fromJson({
        'id': 'rec-1',
        'user_id': 'user-1',
        'summary': 'test',
        'recommendations': [],
        'created_at': '2026-04-22T12:00:00Z',
      });
      expect(rec.state, RecommendationState.unrated);
      expect(rec.dislikeComment, isNull);
      expect(rec.ratedAt, isNull);
    });

    test('parses all four states from the DB string', () {
      for (final (dbValue, expected) in const [
        ('unrated', RecommendationState.unrated),
        ('liked', RecommendationState.liked),
        ('disliked', RecommendationState.disliked),
        ('hidden', RecommendationState.hidden),
      ]) {
        final rec = Recommendation.fromJson({
          'id': 'rec-1',
          'user_id': 'user-1',
          'summary': '',
          'recommendations': [],
          'state': dbValue,
        });
        expect(rec.state, expected);
      }
    });

    test('parses dislike_comment and rated_at', () {
      final rec = Recommendation.fromJson({
        'id': 'rec-1',
        'user_id': 'user-1',
        'summary': '',
        'recommendations': [],
        'state': 'disliked',
        'dislike_comment': 'Kein Kommentar',
        'rated_at': '2026-04-22T13:00:00Z',
      });
      expect(rec.dislikeComment, 'Kein Kommentar');
      expect(rec.ratedAt, DateTime.utc(2026, 4, 22, 13));
    });

    test('fromJson reads seen_at', () {
      final seen = Recommendation.fromJson({
        'id': 'rec-1',
        'seen_at': '2026-11-16T08:30:00Z',
      });
      final unseen = Recommendation.fromJson({'id': 'rec-2', 'seen_at': null});

      expect(seen.seenAt, DateTime.utc(2026, 11, 16, 8, 30));
      expect(unseen.seenAt, isNull);
    });
  });

  group('labels', () {
    const item = RecommendationItem(
      type: 'try',
      ingredient: 'Reis',
      reason: '',
    );

    test('weekLabel: its local ISO week; null while the date is unknown', () {
      expect(
        Recommendation(
          id: 'r',
          createdAt: DateTime.utc(2026, 11, 16, 10),
        ).weekLabel,
        'Woche 47',
      );
      expect(const Recommendation(id: 'r').weekLabel, isNull);
    });

    test('positionLabel: „neueste von n", „k von n", none for one set', () {
      expect(RecommendationLabels.positionLabel(0, 1), isNull);
      expect(RecommendationLabels.positionLabel(2, 3), 'neueste von 3');
      expect(RecommendationLabels.positionLabel(0, 3), '1 von 3');
      expect(RecommendationLabels.positionLabel(1, 3), '2 von 3');
    });

    test('tipCountLabel: „1 Tipp", „n Tipps"', () {
      expect(
        const Recommendation(id: 'r', recommendations: [item]).tipCountLabel,
        '1 Tipp',
      );
      expect(
        const Recommendation(
          id: 'r',
          recommendations: [item, item, item],
        ).tipCountLabel,
        '3 Tipps',
      );
    });
  });

  group('letter', () {
    final tryA = testRecommendationItem(
      type: 'try',
      ingredient: 'A',
      alternative: null,
    );
    final subB = testRecommendationItem(ingredient: 'B', focus: true);
    final subC = testRecommendationItem(ingredient: 'C');

    test('isLetter: true with one focus item, false without', () {
      expect(
        Recommendation(id: 'r', recommendations: [tryA, subB]).isLetter,
        isTrue,
      );
      expect(
        Recommendation(id: 'r', recommendations: [tryA, subC]).isLetter,
        isFalse,
      );
      expect(const Recommendation(id: 'r').isLetter, isFalse);
    });

    test('itemsFocusFirst: the focus item, then the others in stored '
        'order', () {
      expect(
        Recommendation(id: 'r', recommendations: [tryA, subB]).itemsFocusFirst,
        [subB, tryA],
      );
      expect(
        Recommendation(
          id: 'r',
          recommendations: [tryA, subC, subB],
        ).itemsFocusFirst,
        [subB, tryA, subC],
      );
    });

    test('itemsFocusFirst of an old set: stored order', () {
      expect(
        Recommendation(id: 'r', recommendations: [tryA, subC]).itemsFocusFirst,
        [tryA, subC],
      );
    });

    test('itemsFocusFirst: only the first focus item moves', () {
      final subD = testRecommendationItem(ingredient: 'D', focus: true);
      expect(
        Recommendation(
          id: 'r',
          recommendations: [tryA, subB, subC, subD],
        ).itemsFocusFirst,
        [subB, tryA, subC, subD],
      );
    });
  });
}
