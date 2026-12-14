/// A single in-flight request that can be used immediately when ready, or
/// awaited later without issuing another request. Errors are retained until use.
class PlaybackPrefetch<T extends Object> {
  PlaybackPrefetch(Future<T> Function() request) {
    _completion = Future<T>.sync(request).then<T?>(
      (value) {
        _ready = value;
        return value;
      },
      onError: (Object error, StackTrace stack) {
        _error = error;
        _stack = stack;
        return null;
      },
    );
  }

  final _elapsed = Stopwatch()..start();
  late final Future<T?> _completion;
  T? _ready;
  Object? _error;
  StackTrace? _stack;

  T? get ready => _ready;
  bool get isFailed => _error != null;

  Future<T?> readyWithin(Duration budget) {
    final remaining = budget - _elapsed.elapsed;
    if (remaining <= Duration.zero) return Future.value(_ready);
    return _completion.timeout(remaining, onTimeout: () => null);
  }

  Future<T> resolve() async {
    final value = await _completion;
    if (value != null) return value;
    Error.throwWithStackTrace(_error!, _stack!);
  }
}
