# 项目构建约定

- 用户要求：今后每次构建都必须更新内部版本号，包括调试、测试和正式安装包。
- Windows 本地 APK 统一执行 powershell -ExecutionPolicy Bypass -File lib/scripts/build_pilione.ps1；需要时用 -FlutterRoot E:/flutter 指定 SDK，调试包加 -Mode debug。脚本默认复用现有依赖，先生成 Android 插件注册，再构建 arm64 APK。也可直接运行根目录的 build-release.bat 或 build-debug.bat（双击后窗口保留）。
- Bash 本地构建执行 bash lib/scripts/build_pilione.sh；CI 预构建使用 lib/scripts/build.ps1。这些入口共用 tool/build_version.dart。
- 版本名跟随 CHANGELOG.md 顶部的正式版本，内部版本号取 max(Unix 分钟时间戳, 上次编号 + 1)，同时注入原生版本和 pili.name、pili.code、pili.hash、pili.time，保证关于页与 APK 一致。
- .pilione-build-number 是跨构建保存的编号；不得删除、回退或随 flutter clean 清理。构建失败也保留已占用编号。禁止直接用 pubspec.yaml 中的旧编号打包。
- 交付前检查 APK 实际 versionCode、签名和 Android 插件注册；不能用构建成功代替真机验收。
