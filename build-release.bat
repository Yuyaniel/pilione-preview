@echo off
setlocal
title Pilione Release Build (arm64-v8a)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\scripts\build_pilione.ps1" -FlutterRoot "E:\flutter" -Mode release
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
  echo Build finished successfully.
) else (
  echo Build failed with exit code %EXIT_CODE%.
)
echo.
pause
exit /b %EXIT_CODE%
