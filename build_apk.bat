@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0"
title Pilione APK 构建

echo ==========================================
echo   Pilione Android arm64-v8a APK 构建
echo ==========================================
echo.

echo [1/5] 检查 Flutter ...
where flutter >nul 2>nul
if errorlevel 1 (
  echo [失败] 找不到 flutter，请先把 Flutter 的 bin 目录加入 PATH。
  goto :done
)
flutter --version
echo.

echo [2/5] 生成版本号 ...
set "GITHUB_ENV=%TEMP%\pilione_build_env_%RANDOM%.txt"
if exist "%GITHUB_ENV%" del "%GITHUB_ENV%" >nul 2>nul
powershell -NoProfile -ExecutionPolicy Bypass -File "lib\scripts\build.ps1" android
if errorlevel 1 (
  echo [失败] 版本号生成失败。
  goto :done
)
set "APP_VERSION="
for /f "usebackq tokens=1,* delims==" %%a in ("%GITHUB_ENV%") do (
  if /i "%%a"=="version" set "APP_VERSION=%%b"
)
echo 版本: %APP_VERSION%
echo.

echo [3/5] 应用补丁（失败不阻止构建）...
powershell -NoProfile -ExecutionPolicy Bypass -File "lib\scripts\patch.ps1" android
echo.

echo [4/5] 构建 Release APK，请稍候（通常需要几分钟）...
flutter build apk --release --target-platform android-arm64 --dart-define-from-file=pili_release.json --pub
if errorlevel 1 (
  echo.
  echo [失败] APK 构建失败，请查看上面的错误信息。
  goto :done
)
echo.

echo [5/5] 构建完成
set "APK=build\app\outputs\flutter-apk\app-release.apk"
if exist "%APK%" (
  echo APK 路径: %CD%\%APK%
) else (
  echo [警告] 未找到 %APK%
)
echo 版本号: %APP_VERSION%
echo.

:done
echo ==========================================
echo 结束（窗口不会自动关闭）
echo ==========================================
pause
endlocal
