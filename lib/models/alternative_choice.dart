/// A verdict on an alternative: „Passt für mich" ([fits]), „Probiere ich"
/// ([tryIt]), „Passt nicht für mich" ([skip]).
enum AlternativeChoiceKind {
  fits('fits'),
  tryIt('try'),
  skip('skip');

  const AlternativeChoiceKind(this.db);

  /// The value of the `choice` column.
  final String db;

  static AlternativeChoiceKind fromDb(String value) =>
      values.firstWhere((k) => k.db == value);
}

/// A user's choice on an alternative ingredient for one ingredient: „Passt
/// für mich", „Probiere ich" or „Passt nicht für mich" (core table
/// `alternative_choices`).
class AlternativeChoice {
  const AlternativeChoice({
    required this.id,
    required this.ingredientId,
    required this.ingredientName,
    required this.replacementId,
    required this.replacementName,
    required this.kind,
    required this.createdAt,
    required this.chosenAt,
  });

  final String id;
  final String ingredientId;
  final String ingredientName;
  final String replacementId;
  final String replacementName;
  final AlternativeChoiceKind kind;

  /// The pair's first verdict (the row's creation).
  final DateTime createdAt;

  /// When [kind] was given: the first verdict, or the latest change of it
  /// (core's `chosen_at`, set by a trigger; never sent by the app).
  final DateTime chosenAt;

  /// A row of the service: the ingredient names come from the `ingredient`
  /// and `replacement` embeds. Without `chosen_at` (a core before migration
  /// 0036) the verdict counts from `created_at`.
  factory AlternativeChoice.fromRow(Map<String, dynamic> row) {
    final createdAt = DateTime.parse(row['created_at'] as String);
    final chosenAt = row['chosen_at'] as String?;
    return AlternativeChoice(
      id: row['id'] as String,
      ingredientId: row['ingredient_id'] as String,
      ingredientName:
          (row['ingredient'] as Map<String, dynamic>)['name'] as String,
      replacementId: row['replacement_ingredient_id'] as String,
      replacementName:
          (row['replacement'] as Map<String, dynamic>)['name'] as String,
      kind: AlternativeChoiceKind.fromDb(row['choice'] as String),
      createdAt: createdAt,
      chosenAt: chosenAt == null ? createdAt : DateTime.parse(chosenAt),
    );
  }
}
