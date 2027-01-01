# BigBike 开发交接

## 当前交付 · 0.9.0-desktop2

上游基线 e3cdf66 的 [Windows CI](https://github.com/p1ggy929/BigBike/actions/runs/53128710216) 通过。本轮先检查 [PR #7](https://github.com/p1ggy929/BigBike/pull/7)，提交 d93346e 只增两份规划文档，14 项、70 步，链接检查通过，无冲突或阻塞意见，本地合并 84198c0。计划中的 C00 反映旧状态，PR #6 已合并。没有执行 C 阶段教学。合并结果与本轮开发一次推送。接手时按 [AGENTS.md](AGENTS.md) 核实远端 SHA、PR 与本次 Windows CI。

### 下一步从 V1.0-03 开始

先看[清单](BigBike-开发清单.md)、[手册 V1.0](BigBike-双平台开发Prompt手册.md#v10)和[升级演练](docs/qa/V1.0-02.md)。准备同一修订的双端候选包、匹配专服和可核验的回退索引。核对权限、架构、资源许可与第三方声明、安装说明、签名与公证。现有试玩 ZIP 只用于隔离测试。未发布、未打标签、未做发行签名或公证。后续仍需 30 分钟稳定性验证和最终发行审查。

### 本轮入口与结果

本机日志根目录为 builds/desktop.1EV3b1V5/，最终导出位于 out/0.9.0-desktop2/Release/，两端试玩 ZIP 在 playtest2/。Godot 4.5.1 Standard、协议 14，林间桥 v4、雾岭 v1。三个目标的 source_sha256 同为 9e109b4185771c5482abfccf2705d8d236adfc2cdcd92ec030d3fb29940f200b。不同构建号不可混联。不要把本机日志或二进制提交进 Git。

- [性能基线](docs/qa/V0.9-01.md)与[场景合批](docs/qa/V0.9-04.md)　用 test_lan.py 的 --bench-dir 分开记录源码和 Release。M5 均衡档 1080p，初始换关峰值 43.555 ms，最终 24.721 ms。雾岭构建 36.292 → 18.871 ms。视口 GPU 读数不可用。
- [桌面操作](docs/qa/V0.9-02.md)　菜单按 F6 或手柄 Back 打开设置，支持死区、转向反转、提示开关与独立恢复。新增本机 controls.cfg。骑行中的 Back 仍切换协作信号。关掉提示仍显示补救倒计时。
- [试玩准备](docs/qa/V0.9-03.md)　每人全新解压，Start.command 或 Start.cmd 使用独立 PlaytestData；选择同意才写计时。未招募真人。按观察表独立记录，反馈不得包含身份或房间凭据。
- [体验验收](docs/qa/V0.9-05.md)　desktop1 静音退出时有 WAV 实例残留，desktop2 改为分别停止静音声部，同路线未再报告残留。audio-physics.log、audio-resume.log、release-phase.log 通过。完整源码 --finish 见 finish-final.log。多房间共用测试档案有只读告警，第一轮加速练习另见 Jolt 作业池告警。
- [候选矩阵](docs/qa/V1.0-01.md)和[升级回退](docs/qa/V1.0-02.md)　compat-final.log、deploy-final.log、upgrade1.log 通过。用 Mac 两套真实应用隔离演练 0.8.0-coop1 → 0.9.0-desktop2 → 0.8.0-coop1，恢复后重新联机骑到雾岭 CP01。专服用 Mac 引擎启动 Linux PCK。
- **未测**　Windows 真人桌面与性能、真实只读卷、实体手柄、Linux 二进制、实体跨平台换腿、授权双外网、非静音长时运行。Windows CI 不覆盖现场验收。各编号 QA 均列有复测入口。

## 限时接力

- **判定**　[曲柄](native/physics/crank.gd)只在有效发力时重置 `relay`。房主或专用服 60 Hz 计时，首次踩踏前为 −1。第 90 帧开始危险，第 131 帧仍可补踩，第 132 帧[输入层](native/ride/ride_controls.gd)拒绝迟到踩踏，[关卡](native/ride/course_run.gd)记一次跌落并恢复检查点。双方合刹或双轮离地只冻结尚未进入危险的计时。练习暂停及长断暂停冻结物理。
- **体验**　[车辆](native/physics/bike.gd)通过[操控模型](native/physics/handling.gd)逐渐向上一脚侧倾，补踩后平滑扶正。[面板](native/hud.gd)依据同一份快照显示红条、剩余秒数和接力脚。关提示保留警告。[领骑和 AI](native/ride/riding_line.gd)在滑行时距上一次有效发力达到 1.2 秒后安排轻踩。真人操作见[说明](native/README.md#限时接力)。

历史交付、首次失败与修复见[更新日志](CHANGELOG.md)和[上一版交接](https://github.com/p1ggy929/BigBike/blob/e3cdf66/BigBike_HANDOFF.md)。以下复测命令对应当前构建。

## 从仓库根目录复测

将 `GODOT` 设为 Godot 4.5.1 Standard 可执行文件的绝对路径。源码回归先导入资源。以下命令在新终端执行，将临时目录放在仓库内，导出时需使用匹配模板。

```sh
mkdir -p "$PWD/builds"
export TMPDIR="$(mktemp -d "$PWD/builds/qa.XXXXXXXX")"
export BB_QA_DIR="$TMPDIR" HOME="$TMPDIR/home"
mkdir -p "$HOME"
python3 tools/test_desktop_report.py
python3 tools/test_physics.py
# 可选，打开原生窗口，截图保存到 BB_QA_DIR
"$GODOT" --path native --fixed-fps 60 --resolution 1280x720 --log-file "$TMPDIR/relay.log" --script res://tests/relay.gd
"$GODOT" --path native --fixed-fps 60 --resolution 1280x720 --log-file "$TMPDIR/experience.log" --script res://tests/ride_experience.gd
python3 tools/test_lan.py --app "$GODOT" --project native --foundation-only --pair-dir "$TMPDIR/archives"
python3 tools/test_lan.py --app "$GODOT" --project native --transfer-only
python3 tools/test_lan.py --app "$GODOT" --project native --resume-only
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --clean-ride --campaign
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --dedicated --finish --campaign --pair-dir "$TMPDIR/campaign"
python3 tools/test_lan.py --app "$GODOT" --project native --finish
python3 tools/test_lan.py --app "$GODOT" --project native --route forest
python3 tools/test_lan.py --app "$GODOT" --project native --route forest-jump
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --retry-only
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --dedicated --finish --pair-dir "$TMPDIR/pair"
python3 tools/compare_pair.py "$TMPDIR/pair/one.log" "$TMPDIR/pair/two.log" --dedicated --first-leg right
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --rooms --secure
python3 tools/test_lan.py --app "$GODOT" --project native --route forest --rooms --secure --finish --pair-dir "$TMPDIR/secure-pair"
python3 tools/compare_pair.py "$TMPDIR/secure-pair/one.log" "$TMPDIR/secure-pair/two.log" --dedicated --first-leg left
python3 tools/test_lan.py --app "$GODOT" --project native --route forest-jump --mixed-quality --capture-dir "$TMPDIR/mixed"
python3 tools/test_lan.py --app "$GODOT" --project native --route mist
```

macOS 如需复测基线导出包，在同一终端继续执行。

```sh
export BB_OUT="$TMPDIR/out"
tools/build.sh 0.9.0-desktop2 Release both
tools/build.sh 0.9.0-desktop2 Release linux
REL="$BB_OUT/0.9.0-desktop2/Release"
python3 tools/candidate.py "$REL" "$TMPDIR/candidate.json"
python3 tools/package_playtest.py "$REL" "$TMPDIR/playtest"
python3 tools/test_playtest.py "$TMPDIR/playtest" "$TMPDIR/first-launch"
python3 tools/test_lan.py --app "$BB_OUT/0.9.0-desktop2/Release/macos/BigBike.app/Contents/MacOS/BigBike" --finish
```

Windows 对应的 PowerShell 命令如下。仅做源码验证可停在两项 Python 回归之后。

```powershell
$work = New-Item -ItemType Directory -Force -Path (Join-Path $PWD ("builds/qa-" + [guid]::NewGuid()))
$env:TMPDIR = $work.FullName
$env:BB_OUT = Join-Path $work.FullName "out"
python tools/test_physics.py
python tools/test_lan.py --app "$env:GODOT" --project native --finish
python tools/test_lan.py --app "$env:GODOT" --project native --route forest
python tools/test_lan.py --app "$env:GODOT" --project native --route forest-jump
python tools/test_lan.py --app "$env:GODOT" --project native --route mist
./tools/build.ps1 0.9.0-desktop2 Release windows
python tools/test_lan.py --app "$env:BB_OUT/0.9.0-desktop2/Release/windows/BigBike.exe" --finish
```

## 修改入口与边界

- **联网**　房主或专用服权威，物理 60 Hz，快照 30 Hz，播放缓冲 50 ms。[握手](native/session.gd)校验协议、构建、赛道和物理参数。短断卸力，持续失联暂停，同一客户端 30 秒内可尝试回座，双方重新准备。
- **玩法**　[控制映射](native/ride/ride_controls.gd)把输入交给[车辆](native/physics/bike.gd)和[曲柄](native/physics/crank.gd)。[松岭配置](native/levels/pine_ridge.tres)默认每圈 12 门，CP03 和终点的纵向坐标为 57、100 米，绕圈路程另算。[关卡状态](native/ride/course_run.gd)负责复位、过门与结算。
- **引导与练习**　[转向提示](native/turn_guide.gd)和[地图](native/course_map.gd)只读。改路线时联查 [AI](native/ride/practice_partner.gd)、[行车线](native/ride/riding_line.gd)、专项和测试驾驶器。`--finish` 走训练场，两条林间桥路线分别用 `--route` 复测。
- **存档**　旧 progress.json 原样保留，last-ride.json 存最新摘要，ride-history 保存骑行记录。[合作进度](native/ride/coop_progress.gd)使用 user://coop-v1.json 与 .bak。practice-v1.json、改键和音画为个人数据。每个测试进程使用独立档案目录，避免并发写同一文件。见[模块说明](native/README.md#调整赛道与扩展模块)。
