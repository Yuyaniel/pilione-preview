import 'dart:async';

/// 只包含可展示的信息，不携带播放器错误中的签名地址。
class PlaybackStartupException implements Exception {
  const PlaybackStartupException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract final class PlaybackStartup {
  /// Retry only media startup failures, retaining source options and the caller
  /// supplied position/play intent. Cancellation never opens another source.
  static Future<T?> openWithBackups<T extends Object>({
    required T initial,
    required Future<void> Function(T source, Duration timeout) open,
    required T? Function(T source) nextBackup,
    required bool Function() isCancelled,
    Duration? totalTimeout,
    Duration attemptTimeout = const Duration(seconds: 15),
  }) async {
    final stopwatch = totalTimeout == null ? null : (Stopwatch()..start());
    var candidate = initial;
    while (!isCancelled()) {
      var timeout = attemptTimeout;
      if (totalTimeout != null && stopwatch != null) {
        final remaining = totalTimeout - stopwatch.elapsed;
        if (remaining <= Duration.zero) {
          throw const PlaybackStartupException('媒体加载超时');
        }
        if (remaining < timeout) timeout = remaining;
      }
      try {
        await open(candidate, timeout);
        return isCancelled() ? null : candidate;
      } on PlaybackStartupException {
        if (isCancelled()) return null;
        final backup = nextBackup(candidate);
        if (backup == null) rethrow;
        candidate = backup;
      }
    }
    return null;
  }

  static bool isSourceError(String error) {
    final text = error.toLowerCase();
    return text.contains('failed to open') ||
        text.contains('can not open external file') ||
        text.contains('cannot open') ||
        text.contains('http error') ||
        text.contains('server returned') ||
        text.contains('failed to recognize file format') ||
        text.startsWith('tcp: ffurl_read returned ');
  }

  /// 在 open 前订阅，在音视频解码器均就绪后才确认成功；暂停加载同样适用。
  /// 返回 false 表示调用已被切集、换源或关闭取消。
  static Future<bool> wait({
    required Future<void> Function() open,
    required Stream<bool> videoReady,
    required Stream<bool> audioReady,
    required Stream<String> errors,
    required bool needsVideo,
    required bool needsAudio,
    required bool Function() isCancelled,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (isCancelled()) return false;
    final done = Completer<bool>();
    var opened = false;
    var video = !needsVideo;
    var audio = !needsAudio;
    // media_kit 的 open 会先发出空参数；不把上一条目的排队事件当作新流。
    var videoReset = !needsVideo;
    var audioReset = !needsAudio;
    void check() {
      if (done.isCompleted) return;
      if (isCancelled()) {
        done.complete(false);
      } else if (opened && video && audio) {
        done.complete(true);
      }
    }

    void fail(String message) {
      if (!done.isCompleted) {
        if (isCancelled()) {
          done.complete(false);
        } else {
          done.completeError(PlaybackStartupException(message));
        }
      }
    }

    final subscriptions = <StreamSubscription>[
      videoReady.listen((ready) {
        if (!ready) videoReset = true;
        video = !needsVideo || (videoReset && ready);
        check();
      }),
      audioReady.listen((ready) {
        if (!ready) audioReset = true;
        audio = !needsAudio || (audioReset && ready);
        check();
      }),
      errors.listen((error) {
        if (isSourceError(error)) fail('媒体地址加载失败');
      }),
    ];
    final deadline = Timer(timeout, () => fail('媒体加载超时'));
    final cancellation = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => check(),
    );
    // 先安装 done 的错误处理，再发起播放器命令，避免同步失败成为未捕获异常。
    try {
      final result = done.future;
      unawaited(
        Future<void>.sync(open).then((_) {
          opened = true;
          check();
        }, onError: (Object error, StackTrace stackTrace) => fail('媒体切换失败')),
      );
      return await result;
    } finally {
      deadline.cancel();
      cancellation.cancel();
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    }
  }
}
