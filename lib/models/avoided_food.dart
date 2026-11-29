import 'tolerance_test.dart';

/// Where an avoid-list entry came from: a finished test or the user.
enum AvoidSource {
  test('test'),
  manual('manual');

  const AvoidSource(this.db);

  /// The value of the `source` column.
  final String db;

  static AvoidSource fromDb(String value) =>
      values.firstWhere((s) => s.db == value);
}

/// A FODMAP group or an ingredient the user avoids for now („Meide ich
/// gerade"; core table `avoided_foods`).
class AvoidedFood {
  const AvoidedFood({
    required this.id,
    required this.subject,
    required this.source,
    required this.createdAt,
    this.testId,
  });

  final String id;
  final TestSubject subject;
  final AvoidSource source;

  /// The test it came from; null for a manual entry.
  final String? testId;
  final DateTime createdAt;

  factory AvoidedFood.fromRow(Map<String, dynamic> row) => AvoidedFood(
    id: row['id'] as String,
    subject: TestSubject(
      row['subject_kind'] as String,
      row['subject_key'] as String,
      row['subject_name'] as String,
    ),
    source: AvoidSource.fromDb(row['source'] as String),
    testId: row['test_id'] as String?,
    createdAt: DateTime.parse(row['created_at'] as String),
  );
}
