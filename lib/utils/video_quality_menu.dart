import 'package:PiliPlus/models/video/play/url.dart';

/// Filter the displayed choices without changing playback or fallback streams.
List<FormatItem> videoQualityMenuFormats(Iterable<FormatItem> formats) =>
    formats
        .where((format) => !const {16, 32, 64, 74}.contains(format.quality))
        .toList();
