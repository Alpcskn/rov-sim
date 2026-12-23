@echo off
chcp 65001 >nul
setlocal
title ROVLab — Sualtı ROV Simülatörü
cd /d "%~dp0"

set "GODOT_BIN="
if defined GODOT_PATH if exist "%GODOT_PATH%" set "GODOT_BIN=%GODOT_PATH%"
if not defined GODOT_BIN if exist "%~dp0tools\Godot_v4.3-stable_win64.exe" set "GODOT_BIN=%~dp0tools\Godot_v4.3-stable_win64.exe"
if not defined GODOT_BIN for /f "delims=" %%I in ('where Godot_v4.3-stable_win64.exe godot4 godot 2^>nul') do if not defined GODOT_BIN set "GODOT_BIN=%%I"
if not defined GODOT_BIN if exist "%LOCALAPPDATA%\Programs\Godot\Godot_v4.3-stable_win64.exe" set "GODOT_BIN=%LOCALAPPDATA%\Programs\Godot\Godot_v4.3-stable_win64.exe"
if not defined GODOT_BIN if exist "%ProgramFiles%\Godot\Godot_v4.3-stable_win64.exe" set "GODOT_BIN=%ProgramFiles%\Godot\Godot_v4.3-stable_win64.exe"

if not defined GODOT_BIN (
    echo [HATA] Godot 4.3 bulunamadi.
    echo Hazir oyunu oynamak icin GitHub Releases sekmesinden surumu indirebilirsiniz.
    echo Kaynak koddan calistirmak icin:
    echo   1^) Godot 4.3 indirin: https://godotengine.org/download/archive/4.3-stable/
    echo   2^) GODOT_PATH ortam degiskenine Godot exe yolunu tanimlayin
    echo      veya exe dosyasini tools\Godot_v4.3-stable_win64.exe konumuna koyun.
    pause
    exit /b 1
)

start "" "%GODOT_BIN%" --path .
