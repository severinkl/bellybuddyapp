/// Runs tasks one after another: each [run] starts once every earlier one
/// finished (a failed one included), so writes to the same files keep their
/// order.
class SerialQueue {
  Future<void> _tail = Future.value();

  /// Runs [action] after all earlier calls finished; completes with its
  /// result or error.
  Future<T> run<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
