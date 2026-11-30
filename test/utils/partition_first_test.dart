import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/utils/partition_first.dart';

void main() {
  test('partitionFirst keeps each part in order', () {
    expect(partitionFirst([1, 2, 3, 4, 5], (i) => i.isEven), [2, 4, 1, 3, 5]);
  });
}
