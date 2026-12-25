import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

/// 调用 Android 原生 MediaExtractor + MediaMuxer 合成 MP4。
abstract final class Mp4ExportMuxer {
  static const _channel = MethodChannel('Pilione/download_export');
  static ValueChanged<double>? _onProgress;
  static bool _handlerInstalled = false;

  static Future<void> mux({
    required String videoPath,
    String? audioPath,
    required String outputPath,
    ValueChanged<double>? onProgress,
  }) async {
    _onProgress = onProgress;
    _ensureHandler();
    try {
      await _channel.invokeMethod<void>('muxMp4', <String, Object?>{
        'videoPath': videoPath,
        'audioPath': ?audioPath,
        'outputPath': outputPath,
      });
    } on MissingPluginException {
      throw '当前平台不支持合成 MP4 导出';
    } on PlatformException catch (e) {
      throw e.message ?? '合成 MP4 失败';
    } finally {
      _onProgress = null;
    }
  }

  static void _ensureHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMuxProgress') {
        final value = call.arguments;
        if (value is num) {
          _onProgress?.call(value.toDouble());
        }
      }
      return null;
    });
  }
}