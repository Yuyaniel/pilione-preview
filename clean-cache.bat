@echo off
setlocal
title Pilione Cache Cleanup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\scripts\clean_cache.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
  echo Cleanup finished.
) else (
  echo Cleanup failed with exit code %EXIT_CODE%.
)
echo.
pause
exit /b %EXIT_CODE%
