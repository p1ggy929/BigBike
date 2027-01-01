#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077
export BB_QA_DIR="$PWD/PlaytestData"
unset BB_ROOM_HOST BB_ROOM_CA BB_DIRECTORY_PORT
if [ -e "$BB_QA_DIR" ]; then
    printf '%s\n' '将使用本次试玩进度。新玩家请将原压缩包解压到空目录。'
else
    mkdir "$BB_QA_DIR"
fi
printf '%s\n' '是否在本机记录版本、平台及练习、轮踩、通关和续关的耗时？不会自动上传。'
printf '%s' '输入 Y 同意，直接回车不记录计时，同样可以试玩。 '
read -r answer || answer=
set -- -- --bb-field
case "$answer" in
    y|Y) set -- "$@" --bb-playtest ;;
esac
if [ "${BB_PLAYTEST_SMOKE:-}" = 1 ]; then
    set -- --quit-after 120 "$@"
fi
exec ./BigBike.app/Contents/MacOS/BigBike --log-file "$BB_QA_DIR/local.log" "$@"
