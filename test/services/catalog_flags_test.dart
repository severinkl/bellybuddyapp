import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/services/ingredient_service.dart';

Map<String, dynamic> _row(
  String name, {
  bool fructans = false,
  bool lactose = false,
  String addedVia = 'admin',
  String? by,
  String createdAt = '2026-01-01T00:00:00Z',
}) => {
  'name': name,
  'added_via': addedVia,
  'added_by_user_id': by,
  'created_at': createdAt,
  'fodmap_fructans': fructans,
  'fodmap_gos': false,
  'fodmap_lactose': lactose,
  'fodmap_fructose': false,
  'fodmap_sorbitol': false,
  'fodmap_mannitol': false,
};

void main() {
  test('matches ignoring case and outer spaces, by the name as asked', () {
    final flags = resolveCatalogFlags(
      [' zwiebel', 'MILCH'],
      ingredients: [
        _row('Zwiebel', fructans: true),
        _row('Milch', lactose: true),
      ],
      synonyms: const [],
      userId: 'u1',
    );
    expect(flags['zwiebel']?.fructans, isTrue);
    expect(flags['MILCH']?.lactose, isTrue);
  });

  test('own row > shared exact spelling > shared other case (oldest) > '
      'synonym', () {
    final own = resolveCatalogFlags(
      ['Zwiebel'],
      ingredients: [
        _row('Zwiebel'),
        _row('zwiebel', fructans: true, addedVia: 'user', by: 'u1'),
      ],
      synonyms: const [],
      userId: 'u1',
    );
    expect(own['Zwiebel']?.fructans, isTrue);

    final exact = resolveCatalogFlags(
      ['Zwiebel'],
      ingredients: [
        _row('ZWIEBEL', createdAt: '2025-01-01T00:00:00Z'),
        _row('Zwiebel', fructans: true),
      ],
      synonyms: const [],
      userId: 'u1',
    );
    expect(exact['Zwiebel']?.fructans, isTrue);

    final oldest = resolveCatalogFlags(
      ['zwiebel'],
      ingredients: [
        _row('ZWIEBEL', createdAt: '2026-05-01T00:00:00Z'),
        _row('Zwiebel', fructans: true, createdAt: '2025-01-01T00:00:00Z'),
      ],
      synonyms: const [],
      userId: 'u1',
    );
    expect(oldest['zwiebel']?.fructans, isTrue);

    final synonym = resolveCatalogFlags(
      ['Bulbe'],
      ingredients: const [],
      synonyms: [
        {'name': 'bulbe', 'ingredients': _row('Zwiebel', fructans: true)},
      ],
      userId: 'u1',
    );
    expect(synonym['Bulbe']?.fructans, isTrue);
    expect(
      resolveCatalogFlags(
        ['Bulbe'],
        ingredients: [_row('Bulbe')],
        synonyms: [
          {'name': 'Bulbe', 'ingredients': _row('Zwiebel', fructans: true)},
        ],
        userId: 'u1',
      )['Bulbe']?.fructans,
      isFalse,
    );
  });

  test('another user\'s own row never counts; no match: missing', () {
    final flags = resolveCatalogFlags(
      ['Zwiebel', 'Reis'],
      ingredients: [
        _row('Zwiebel', fructans: true, addedVia: 'user', by: 'u2'),
      ],
      synonyms: const [],
      userId: 'u1',
    );
    expect(flags, isEmpty);
  });
}
