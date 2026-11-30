/// [items] with those [first] holds moved to the front, each part in its
/// order.
List<T> partitionFirst<T>(Iterable<T> items, bool Function(T) first) {
  final list = items.toList();
  return [...list.where(first), ...list.where((i) => !first(i))];
}
