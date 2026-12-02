import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/product.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/services/outbox/meal_draft.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('meal_draft_test'));
  tearDown(() => root.deleteSync(recursive: true));

  final at = DateTime(2026, 11, 29, 7, 45);
  final bytes = Uint8List.fromList([1, 2, 3]);

  MealTrackerState draft({
    String title = 'Frühstück',
    List<String> ingredients = const ['Hafer'],
    Uint8List? photo,
  }) => MealTrackerState(
    title: title,
    ingredients: ingredients,
    notes: 'mit Zimt',
    trackedAt: at,
    imageBytes: photo,
    imageFileName: photo == null ? null : 'IMG_1.jpg',
    isAnalyzing: true,
    analysisOutcome: AnalysisOutcome.failed,
  );

  test('nothing saved: load is null', () async {
    expect(await MealDraftStore(root, 'u1').load(), isNull);
  });

  test('save and load keep what the tracker needs, never the analysis; '
      'a new instance reads it', () async {
    await MealDraftStore(root, 'u1').save(draft(photo: bytes));

    final loaded = (await MealDraftStore(root, 'u1').load())!;
    expect(loaded.seed, isNull);
    expect(loaded.title, 'Frühstück');
    expect(loaded.ingredients, ['Hafer']);
    expect(loaded.notes, 'mit Zimt');
    expect(loaded.trackedAt, at);
    expect(loaded.trackedAt.isUtc, isFalse);
    expect(loaded.imageBytes, bytes);
    expect(loaded.imageFileName, 'IMG_1.jpg');
    expect(loaded.isAnalyzing, isFalse);
    expect(loaded.analysisOutcome, AnalysisOutcome.none);
  });

  test('the scanned product (hint, label button) survives', () async {
    await MealDraftStore(root, 'u1').save(
      MealTrackerState(
        trackedAt: at,
        ingredients: const ['Milch'],
        product: const ProductProvenance(
          barcode: '4001',
          source: ProductIngredientSource.similar,
          keys: {'milch'},
        ),
      ),
    );
    final p = (await MealDraftStore(root, 'u1').load())!.product!;
    expect(p.barcode, '4001');
    expect(p.source, ProductIngredientSource.similar);
    expect(p.keys, {'milch'});
    expect(p.estimated, isTrue);
  });

  test('a draft without a product (or an old one) loads without', () async {
    await MealDraftStore(root, 'u1').save(draft());
    expect((await MealDraftStore(root, 'u1').load())!.product, isNull);
  });

  test('the time is stored as the wall clock (no zone shift)', () async {
    await MealDraftStore(root, 'u1').save(draft());
    final json = File('${root.path}/u1/draft.json').readAsStringSync();
    expect(json, contains('2026-11-29T07:45:00.000Z'));
  });

  test('a recipe photo (URL) is kept', () async {
    await MealDraftStore(
      root,
      'u1',
    ).save(MealTrackerState(trackedAt: at, imageUrl: 'https://cdn/r.jpg'));
    expect(
      (await MealDraftStore(root, 'u1').load())!.imageUrl,
      'https://cdn/r.jpg',
    );
  });

  test('one draft: a new one replaces the old, its photo file too', () async {
    final store = MealDraftStore(root, 'u1');
    await store.save(draft(photo: bytes));
    await store.save(draft(title: 'Mittag', ingredients: const ['Reis']));

    final loaded = (await store.load())!;
    expect(loaded.title, 'Mittag');
    expect(loaded.imageBytes, isNull);
    final files = Directory('${root.path}/u1').listSync();
    expect(files.map((f) => f.uri.pathSegments.last), ['draft.json']);
  });

  test('clear removes the draft and its photo', () async {
    final store = MealDraftStore(root, 'u1');
    await store.save(draft(photo: bytes));
    await store.clear();
    expect(await store.load(), isNull);
    expect(Directory('${root.path}/u1').listSync(), isEmpty);
  });

  test('per user: another user sees no draft', () async {
    await MealDraftStore(root, 'u1').save(draft());
    expect(await MealDraftStore(root, 'u2').load(), isNull);
  });

  test('an unreadable draft loads as none', () async {
    Directory('${root.path}/u1').createSync(recursive: true);
    File('${root.path}/u1/draft.json').writeAsStringSync('{nope');
    expect(await MealDraftStore(root, 'u1').load(), isNull);
  });

  group('beside the outbox', () {
    test('the queue ignores the draft files', () async {
      await MealDraftStore(root, 'u1').save(draft(photo: bytes));
      final outbox = Outbox(root, 'u1');
      expect(await outbox.items(), isEmpty);
      await outbox.add(
        OutboxItem(
          id: 't1',
          type: DiaryEntryType.toilet,
          op: OutboxOp.upsert,
          row: const {},
          queuedAt: DateTime.now().toUtc(),
        ),
      );
      expect((await outbox.items()).single.id, 't1');
      expect((await MealDraftStore(root, 'u1').load())!.imageBytes, bytes);
    });

    test('Outbox.clear takes the draft along', () async {
      await MealDraftStore(root, 'u1').save(draft(photo: bytes));
      await Outbox(root, 'u1').clear();
      expect(await MealDraftStore(root, 'u1').load(), isNull);
    });

    test('another user\'s dir with only a fresh draft is kept, an idle one '
        'dropped', () async {
      await MealDraftStore(root, 'other').save(draft());
      expect(
        await Outbox(root, 'me').dropOlderThan(const Duration(days: 30)),
        0,
      );
      expect(await MealDraftStore(root, 'other').load(), isNotNull);
      expect(await Outbox(root, 'me').dropOlderThan(Duration.zero), 0);
      expect(Directory('${root.path}/other').existsSync(), isFalse);
    });

    test('old queued items beside a fresh draft are kept', () async {
      final old = DateTime.now().toUtc().subtract(const Duration(days: 40));
      await Outbox(root, 'other').add(
        OutboxItem(
          id: 'o',
          type: DiaryEntryType.toilet,
          op: OutboxOp.upsert,
          row: const {},
          queuedAt: old,
        ),
      );
      await MealDraftStore(root, 'other').save(draft());
      expect(
        await Outbox(root, 'me').dropOlderThan(const Duration(days: 30)),
        0,
      );
      expect(await MealDraftStore(root, 'other').load(), isNotNull);
    });
  });
}
