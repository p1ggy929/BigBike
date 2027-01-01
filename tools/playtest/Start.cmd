@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
cd /d "%~dp0" || exit /b 1
set "BB_QA_DIR=%CD%\PlaytestData"
set "BB_ROOM_HOST="
set "BB_ROOM_CA="
set "BB_DIRECTORY_PORT="
if exist "%BB_QA_DIR%\" (
    echo 将使用本次试玩进度。新玩家请将原压缩包解压到空目录。
) else (
    mkdir "%BB_QA_DIR%" || exit /b 1
)
echo 是否在本机记录版本、平台及练习、轮踩、通关和续关的耗时？不会自动上传。
choice /C NY /N /T 20 /D N /M "Y 同意，N 不计时。20 秒后默认不计时，同样可以试玩。"
if "%errorlevel%"=="2" (set "TIMING=--bb-playtest") else (set "TIMING=")
start "" /wait "%CD%\BigBike.exe" --log-file "%BB_QA_DIR%\local.log" -- --bb-field %TIMING%
exit /b %errorlevel%
