# BigBike 开发交接

## 当前交付 · 0.9.0-desktop5

**手册已推进至 V1.0-05，暂缓发行。** 开发基线 f78a01d 的 [Windows CI](https://github.com/p1ggy929/BigBike/actions/runs/53211156805) 通过。本轮各编号前和交付前查询 open PR（含草稿）均为空，main 与 origin/main 一致。最终交付的 SHA 与 Windows CI 请按 [AGENTS.md](AGENTS.md) 在推送后核验。Windows 工作流现在对解压出的程序执行启动与回环测试。

### Windows 重建校验修复

c0e6b54 已在 main，[Windows CI 53258920037](https://github.com/p1ggy929/BigBike/actions/runs/53258920037) 在 Release 重建 PCK 校验失败。[复现与修复](docs/qa/V1.0-05.md#windows-重建校验)确认 209 项中仅两个 SVG 的导入纹理不同。Windows 编辑器重建的 PCK 只在 Windows 回归中按独立 SHA-256 核对，原候选清单及打包检查不变。接手先核实修复提交的 Windows CI。新摘要需先逐项查明差异，禁止用重建包覆盖冻结包。

### 下一步优先补齐发行验收

先读[发行清单](RELEASE_CHECKLIST.md)、[开发清单](BigBike-开发清单.md)和[手册末章](BigBike-双平台开发Prompt手册.md#v10)。优先验证 Windows 真机安装、Mac 与 Windows 互换房主和腿位、真实双外网、Windows 升级回退和双机性能。需有授权的服务与可信证书。保留 Intel Mac、Linux 实机、手柄热插拔、真人体验、断电与只读盘验收。尚无发行凭据和资源对外分发结论。未发布、未打标签、未上传二进制。手册没有 V1.0-06，另行规划的林间桥教学尚未启动。

### 本轮入口与证据

日志根目录为 builds/release.vRg2rSo8/。最终三端输出在 out/0.9.0-desktop5/Release/，内部归档在 packages5/，解压在 clean5/。Godot 4.5.1 Standard，协议 14，林间桥 v4、雾岭 v1。三端源码摘要 3ad453dd47ed1fa2860f879801051219ff28a02a0f7f610584b7b5251f55568a。桌面 PCK 相同。混合构建号拒绝入房。

- [V1.0-03 打包](docs/qa/V1.0-03.md)　[打包工具](tools/package_release.py)核验架构、权限、真实 PCK 条目、引擎声明、资源和旧包。见[最终摘要](docs/qa/fixtures/desktop/0.9.0-desktop5-release.json)、package5.log、fresh-check.log。暂存区独立重建的载荷全部一致。Mac 仅临时签名，未公证，Windows 未签名。
- [V1.0-04 长测](docs/qa/V1.0-04.md)　林间桥复用上一份相同赛道的植被网格，保持风效、节点和可见距离独立。desktop2、desktop3、desktop5 各完成 30 轮双窗口切换、重连与退房。最终版双人骑行 1823.113 秒，每次大厅 1949 个节点。返回林间桥构建约 78 ms，旧版约 155 ms。双窗口骑行帧 P95 约 59 ms，单渲染窗口约 12.85 ms。不同运行条件不可混为同一性能结论，继续跟踪内存上升和换关峰值。
- [V1.0-05 发行与回退](docs/qa/V1.0-05.md)　desktop3 专服退出信号错误由 desktop4 修复。桌面源码私房退房曾向正在关闭的 WebSocket 发包，desktop5 按连接可写状态过滤发送，座位仍由原断线流程保留。closing-before.log、closing-after.log 与 [关闭测试](native/tests/closing_peer.gd)记录复现和修复。physics5.log、final-matrix.log、additional.log 全部通过。多房间共享测试目录仍有档案只读告警。
- **回退**　真实 Mac 应用及 Linux 专服均演练 0.8.0-coop1 → desktop5 → 0.8.0-coop1。旧 Mac ZIP 用 ditto 解压到空目录，普通 unzip 产生的 ._ 文件会影响签名校验。先留完整用户目录快照。Linux 使用 Apple 芯片上的断网 x86_64 容器，随包 Release 专服与两份无窗口测试对端联机，见 linux5.log。尚无实体双机和公网证据。

## 限时接力

- **判定**　[曲柄](native/physics/crank.gd)只在有效发力时重置 `relay`。房主或专用服 60 Hz 计时，首次踩踏前为 −1。第 90 帧开始危险，第 131 帧仍可补踩，第 132 帧[输入层](native/ride/ride_controls.gd)拒绝迟到踩踏，[关卡](native/ride/course_run.gd)记一次跌落并恢复检查点。双方合刹或双轮离地只冻结尚未进入危险的计时。练习暂停及长断暂停冻结物理。
- **体验**　[车辆](native/physics/bike.gd)通过[操控模型](native/physics/handling.gd)逐渐向上一脚侧倾，补踩后平滑扶正。[面板](native/hud.gd)依据同一份快照显示红条、剩余秒数和接力脚。关提示保留警告。[领骑和 AI](native/ride/riding_line.gd)在滑行时距上一次有效发力达到 1.2 秒后安排轻踩。真人操作见[说明](native/README.md#限时接力)。

历史交付、首次失败与修复见[更新日志](CHANGELOG.md)和[上一版交接](https://github.com/p1ggy929/BigBike/blob/f78a01d/BigBike_HANDOFF.md)。以下复测命令对应当前构建。

## 从仓库根目录复测

将 `GODOT` 设为 Godot 4.5.1 Standard 可执行文件的绝对路径。源码回归先导入资源。以下命令在新终端执行，将临时目录放在仓库内，导出时需使用匹配模板。

```sh
mkdir -p "$PWD/builds"
export TMPDIR="$(mktemp -d "$PWD/builds/qa.XXXXXXXX")"
export BB_QA_DIR="$TMPDIR" HOME="$TMPDIR/home"
mkdir -p "$HOME"
python3 tools/test_package_release.py
python3 tools/test_soak.py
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
tools/build.sh 0.9.0-desktop5 Release both
tools/build.sh 0.9.0-desktop5 Release linux
REL="$BB_OUT/0.9.0-desktop5/Release"
python3 tools/candidate.py "$REL" "$TMPDIR/candidate.json"
python3 tools/package_playtest.py "$REL" "$TMPDIR/playtest"
python3 tools/test_playtest.py "$TMPDIR/playtest" "$TMPDIR/first-launch"
python3 tools/test_lan.py --app "$BB_OUT/0.9.0-desktop5/Release/macos/BigBike.app/Contents/MacOS/BigBike" --finish
```

如需生成候选 ZIP，在上面新终端继续。BACK 为已保存三份原始归档的目录，当前 Mac 的位置如下。其他电脑需先备齐对应历史包。独立重建时核对新清单后再打包，若与冻结值不同先查差异。

~~~sh
BACK="$PWD/builds/coop.vMKOutlT/out/0.8.0-coop1/Release"
python3 tools/package_release.py "$REL" "$BACK" "$TMPDIR/packages" "$TMPDIR/clean" docs/qa/fixtures/desktop/0.9.0-desktop5.json
APP="$TMPDIR/clean/macos/BigBike.app/Contents/MacOS/BigBike"
python3 tools/test_lan.py --app "$APP" --soak-dir "$TMPDIR/soak"
python3 tools/test_lan.py --app "$APP" --route forest --rooms --secure --server-release "$TMPDIR/clean/linux" --server-engine "$GODOT" --finish --campaign
~~~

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
./tools/build.ps1 0.9.0-desktop5 Release windows
python tools/test_lan.py --app "$env:BB_OUT/0.9.0-desktop5/Release/windows/BigBike.exe" --finish
```

## 修改入口与边界

- **联网**　房主或专用服权威，物理 60 Hz，快照 30 Hz，播放缓冲 50 ms。[握手](native/session.gd)校验协议、构建、赛道和物理参数。短断卸力，持续失联暂停，同一客户端 30 秒内可尝试回座，双方重新准备。
- **玩法**　[控制映射](native/ride/ride_controls.gd)把输入交给[车辆](native/physics/bike.gd)和[曲柄](native/physics/crank.gd)。[松岭配置](native/levels/pine_ridge.tres)默认每圈 12 门，CP03 和终点的纵向坐标为 57、100 米，绕圈路程另算。[关卡状态](native/ride/course_run.gd)负责复位、过门与结算。
- **引导与练习**　[转向提示](native/turn_guide.gd)和[地图](native/course_map.gd)只读。改路线时联查 [AI](native/ride/practice_partner.gd)、[行车线](native/ride/riding_line.gd)、专项和测试驾驶器。`--finish` 走训练场，两条林间桥路线分别用 `--route` 复测。
- **存档**　旧 progress.json 原样保留，last-ride.json 存最新摘要，ride-history 保存骑行记录。[合作进度](native/ride/coop_progress.gd)使用 user://coop-v1.json 与 .bak。practice-v1.json、改键和音画为个人数据。每个测试进程使用独立档案目录，避免并发写同一文件。见[模块说明](native/README.md#调整赛道与扩展模块)。
