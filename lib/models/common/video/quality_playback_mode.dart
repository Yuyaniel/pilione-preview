enum QualityPlaybackMode {
  official,
  officialTrial,
  thirdParty;

  static QualityPlaybackMode fromFlags({
    required bool officialTrial,
    required bool thirdParty,
  }) {
    // 兼容导入的旧配置；两项同时为真时优先使用官方试用。
    if (officialTrial) return QualityPlaybackMode.officialTrial;
    return thirdParty
        ? QualityPlaybackMode.thirdParty
        : QualityPlaybackMode.official;
  }
}
