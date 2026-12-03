@echo off
rem pxl launcher for Windows, shipped with the Claude Code plugin: see bin/pxl.
rem scripts\pxl-path.ps1 downloads the matching release on first use and prints the exe path.
setlocal
if defined PXL_BIN (
  "%PXL_BIN%" %*
  exit /b %errorlevel%
)
set "PXL_EXE="
for /f "usebackq delims=" %%p in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\pxl-path.ps1"`) do set "PXL_EXE=%%p"
if not defined PXL_EXE exit /b 1
"%PXL_EXE%" %*
exit /b %errorlevel%
