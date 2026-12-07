import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  DataSource({required this.videoSource, required this.audioSource});
}

class NetworkSource extends DataSource {
  NetworkSource({
    required super.videoSource,
    required super.audioSource,
    this.videoBitrate,
    this.audioBitrate,
    this.videoBackups = const [],
    this.audioBackups = const [],
    this.refresh,
    this.mediaOptions = const {},
    this.refreshTimeout = const Duration(seconds: 8),
  });

  final int? videoBitrate;
  final int? audioBitrate;
  final List<String> videoBackups;
  final List<String> audioBackups;
  final Future<NetworkSource?> Function()? refresh;

  /// 随播放条目应用，预读、重试和回退都不会修改其他条目的请求头。
  final Map<String, String> mediaOptions;
  final Duration refreshTimeout;

  NetworkSource? get nextBackup {
    final videos = videoBackups
        .where((url) => url.isNotEmpty && url != videoSource)
        .toSet()
        .toList();
    final audios = audioBackups
        .where((url) => url.isNotEmpty && url != audioSource)
        .toSet()
        .toList();
    if (videos.isEmpty && audios.isEmpty) return null;
    return NetworkSource(
      videoSource: videos.isEmpty ? videoSource : videos.first,
      audioSource: audios.isEmpty ? audioSource : audios.first,
      videoBitrate: videoBitrate,
      audioBitrate: audioBitrate,
      videoBackups: videos.skip(1).toList(),
      audioBackups: audios.skip(1).toList(),
      refresh: refresh,
      mediaOptions: mediaOptions,
      refreshTimeout: refreshTimeout,
    );
  }
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  FileSource({
    required this.dir,
    required this.isMp4,
    required bool hasDashAudio,
    required String typeTag,
  }) : super(
         videoSource: path.join(
           dir,
           typeTag,
           isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
         ),
         audioSource: isMp4 || !hasDashAudio
             ? null
             : path.join(dir, typeTag, PathUtils.audioNameType2),
       );
}
