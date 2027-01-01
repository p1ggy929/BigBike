# BigBike 第二批 C · 林间桥自适应教学 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 两名新玩家不靠口头指导就能在林间桥起步、合刹、选路和重试。熟手与新手同车时，各自只看到需要的帮助，双方共享必要的协作信号。

**Architecture:** 权威端将缺失的路段事实补入 B 的有序事件流。每台客户端独立判定技能、持久化进度，再由一个调度器选择 HUD、场景和语音指令。实时危险直读当前权威状态，教学组件没有操作车辆或修改结算的权限。

**Tech Stack:** Godot 4.5.1 Standard、类型化 GDScript、Jolt、ENet、Python 3.10+、Windows x86_64 与 macOS Universal 2。

**Spec:** [2027-01-01 已通过的 C 设计](../specs/2027-01-01-adaptive-tutorial-design.md) · [B 验收](../../qa/ride-foundation.md) · [前序双路线](../../qa/V0.5-02.md) · 计划待审阅，任务均未执行。

## Global Constraints

- 根目录 `E:\BigBike\BigBike`。执行前读取[约定](../../../AGENTS.md)、[交接](../../../BigBike_HANDOFF.md)、[清单](../../../BigBike-开发清单.md)、[手册 V0.5-03](../../../BigBike-双平台开发Prompt手册.md#v05)。每项开始查看本地状态、分支、origin，执行 `git fetch origin main`，核查全部开放 PR 含草稿。仅本地保存，不自动切分支、暂存、提交、推送或合并 PR。保留用户文件及暂存区。
- 林间桥使用 11 个永久布尔值和 2 个无进度的情境提示。只分不会和已掌握。按 C 设计覆盖 B 文档的旧分级设想。AI 与真人共用本人进度，分段练习不写全程成绩。其他地图保留原功能，今后仅全新机制新增教学。
- 60 Hz 权威物理、30 Hz 运动快照、5 Hz 轨迹、回座 30 秒。沿用 90 帧进入危险、再 42 帧超时及暂停规则。禁止用墙钟重算接力。教学不改变输入、时间、碰撞、AI、机关、难度或奖励。
- 每端只有一条主教学提示、一个语音声部。危险与必要重启指令永远可见。普通语音起播间隔至少 8 秒，掌握提示约 2 秒。离线可用。暂不制作完整档案页、评分、Combo、徽章和随机事件。
- 以下路径为仓库相对路径。`T/` 代表拟新增的 `native/tutorial/`，`N/` 代表 `native/tests/`。带“上游”的文件在 `origin/main@a8f18fe` 核对，C00 后按整合树确认。新增脚本复核 Godot 生成的同名 `.gd.uid`。

## Review Focus

1. 第 131 帧缓存命中与第 132 帧超时不能同时记成功。自动卸力、重启确认键不算松脚。见 C04。
2. 同一人换腿后只补未掌握方向。另一人提前卸载，正确方不收个人纠错。见 C04、C06、C12。
3. 回座先来摘要、后到明细，或重置时仍有旧消息在途。不得补造成功、重复奖励或复活已清除进度。见 C03、C05、C06。
4. 分岔改选、腾空、重试或合流时清除旧箭头与排队声音，红条抢占后不续播过期口令。见 C07、C10、C11。
5. H/X、静音、字幕、改键和存档故障独立生效。静音时仍能通过视觉完成补救。见 C05、C08、C09、C11。

## 任务顺序与验收节点

| 节点 | 任务与直接依赖 | 可交验结果 |
| --- | --- | --- |
| 整合基线 | C00 先行 | B 与上游在同一工程运行，旧功能有对照证据 |
| 可信事实 | C01 ← C00，C02 ← C01，C03 ← C02 | 两端收到同一组可复核的机会结果，不含个人学习数据 |
| 本机学习 | C04 ← C03，C05 ← C04，C06 ← C05 | 11 项可判定、可恢复、可重置。此时用日志验证 |
| 玩家引导 | C07 ← C06，C08 ← C07，C09 ← C08，C10 ← C09，C11 ← C10 | 一个指令驱动独立 HUD、场景和本地声音 |
| 验收交接 | C12 ← C11，C13 ← C12 | 回放、双进程、成品包、真人与平台证据分开记录 |

按编号串行执行。每项第 1 步先建对应测试，第 2 步确认预期失败，第 3、4 步实现并集成，第 5 步复测、检查差异并记录。C00 和 C13 分别用基线对照与证据核查。若已有实现通过测试，保留实现并补充缺失边界，不人为制造失败。

## 执行环境和统一复测方法

以下命令供实施阶段使用。新 PowerShell 会话从仓库根目录执行，先确认引擎版本。每次调用新建隔离目录，失败日志保留。**先在 B 原树执行 `Invoke-CBaseline`，C00 完成后再执行 `Invoke-CBaseline -Integrated`。** C12 才加入 `-Tutorial`。

| 首次可用时间 | 命令或文件 |
| --- | --- |
| 当前 B 工作树 | `tools/test_physics.py`、`--foundation-only`、`--finish`、两条 forest 路线、`--experience-only`、`--recovery-only`、`--mailbox-only`、`tools/compare_pair.py --foundation` |
| C00 保留的上游参数 | `--retry-only`、`--signals-only`、`--dedicated`、`--rooms`、`--adventure --gate-relay`、`--route mist`、`--clean-ride --swap-legs` |
| 实施过程中新增 | C01～C12 的 `c_*.gd` 测试与截图脚本，C12 的 `--tutorial-only` 和 `tools/compare_tutorial.py`。下方 PowerShell 函数仅在粘贴到当前会话后可用 |

```powershell
$env:GODOT = (Resolve-Path '.tools/godot/Godot_v4.5.1-stable_win64_console.exe').Path
& $env:GODOT --version
function New-CQaRoot {
    $dir = (New-Item -ItemType Directory -Path (Join-Path $PWD ("builds/qa-c-" + [guid]::NewGuid()))).FullName
    $env:BB_QA_DIR = $env:TMPDIR = $env:TEMP = $env:TMP = $dir
    $env:BB_OUT = Join-Path $dir 'out'
    Write-Host $dir
}
function Test-CLesson([string]$Name, [int]$Fps = 60) {
    New-CQaRoot
    $log = Join-Path $env:BB_QA_DIR "$Name-$Fps.log"
    & $env:GODOT --headless --path native --fixed-fps $Fps --quit-after 80000 --log-file $log --script "res://tests/$Name.gd"
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $log) -or
        (Select-String -LiteralPath $log -Pattern 'ERROR:|FAIL ') -or
        !(Select-String -LiteralPath $log -SimpleMatch "PASS $Name")) { throw "Check $log" }
}
function Invoke-CLan([string]$Label, [string[]]$Flags, [string]$App = $env:GODOT, [switch]$Package) {
    New-CQaRoot
    $dir = $env:BB_QA_DIR
    $projectFlags = @()
    if (!$Package) { $projectFlags = @('--project','native') }
    python -u tools/test_lan.py --app $App @projectFlags @Flags --pair-dir "$dir/pair" *> "$dir/$Label.log"
    if ($LASTEXITCODE -ne 0) { throw "Check $dir/$Label.log" }
    Get-Content -LiteralPath "$dir/$Label.log" -Tail 8
}
function Invoke-CBaseline([switch]$Integrated, [switch]$Tutorial) {
    New-CQaRoot
    python tools/test_physics.py *> "$env:BB_QA_DIR/physics.log"
    if ($LASTEXITCODE -ne 0) { throw "Check $env:BB_QA_DIR/physics.log" }
    foreach ($mode in 'foundation-only','finish','experience-only','recovery-only','mailbox-only') {
        Invoke-CLan $mode @("--$mode")
    }
    foreach ($route in 'forest','forest-jump') { Invoke-CLan $route @('--route',$route) }
    if ($Integrated) {
        foreach ($mode in 'retry-only','signals-only','dedicated','rooms') {
            Invoke-CLan $mode @('--route','forest',"--$mode")
        }
        Invoke-CLan gate @('--route','forest','--adventure','--gate-relay')
        Invoke-CLan mist @('--route','mist')
    }
    if ($Tutorial) { Invoke-CLan tutorial @('--route','forest','--tutorial-only') }
}
```

- `tools/test_physics.py` 先做资源导入。新建资源后在新 QA 目录再次运行 `& $env:GODOT --headless --path native --import`。普通过程测试显式传入 QA 根目录，测试模式路径无效即报错，严禁落入真实存档。macOS 按[交接命令](../../../BigBike_HANDOFF.md#从仓库根目录复测)逐组新建目录，设置 `GODOT / TMPDIR / BB_QA_DIR / BB_OUT`，将 Python 换为 `python3`，其余参数一致。
- 新测试按 `N/b_inputs.gd` 的 SceneTree 形式构建夹具和 `check(ok: bool, label: String)`。每项注明的测试名对应 `N/<名称>.gd`，在 `tools/test_physics.py` 的运行列表和 `markers` 同时注册。仅所有断言成功才打印 `PASS <名称>` 并退出 0。下文 `check` 为应写入测试的核心断言，变量取自该步夹具。缺失接口或业务断言失败才算有效初测，资源路径和导入故障先排除。
- 每项结束执行 `git diff --check`、`git --no-optional-locks status --short -uall` 和 `git diff --cached --stat`。单独核查新增文件。将基线 SHA、平台、命令、首次失败、修复、复测、日志路径和未测项追加到 `docs/qa/adaptive-tutorial.md` 对应编号。每个编号的第 5 步通过后才打勾。

## 一、整合与事实采集

### C00 · 先建立可复测的整合基线

**文件**　核对 `native/{session,build_info,test_driver}.gd`、`native/ride/course_run.gd`、`native/physics/crank.gd`、`native/net/{ride_observer,ride_sync}.gd`、`tools/{test_physics,test_lan,compare_pair}.py` 及两侧说明文档。新建 `docs/qa/adaptive-tutorial.md`。

**输入与输出**　B 的 `856a292` 与上游 `a8f18fe` 从 `c65eae5` 分开。输出可运行的本地整合树、实际版本与 C 前对照报告。规划时 [PR #6](https://github.com/p1ggy929/BigBike/pull/6) 目标 main、不可合并，未返回评审或组合状态。开始时重新查询。

- [ ] **1 记录原树。** 读 `git merge-base HEAD origin/main`、`git log --left-right --oneline HEAD...origin/main` 和两侧相对共同祖先的差异。运行 B 原树矩阵，留存脚本数量、24 组帧率、两线重试和按局日志。原有缓坡偶发保护暂停须单列。
- [ ] **2 建立对照。** 若上游已完整包含 B，以合入后的实际文件为准。若仍分叉，在新建的仓库内 QA 目录中用 `git archive` 分别展开两份受控文件，仅在副本验证上游原生回归和差异。列出本地额外修改，先在副本验证整合，再按文件或区块应用到当前工作区，不覆盖用户改动，不执行自动合并。
- [ ] **3 逐层整合。** 保留上游分段模式、木闸接力、专用服座位、私房、改键、重启确认及团队结算，把 B 的事件采集、可靠补发和个人归档接入同一条生命周期。每次真实重生只发一条 retry，分段完成只发 drill。B 的严格交替与上游团队显示分别核对，个人档案只从摘要累计一次。
- [ ] **4 验证连接。** 核对握手、RPC 集合、运动压缩键、通道用途、两名远端座位和测试驱动选项。未整合的 12 与 1009 均不能冒充新协议。若需新号，使用执行时未占用的本地测试号并记录，协议变化不改物理规则。专用服不创建个人档案。缺模板时保留源码对照。
- [ ] **5 复测。** `Invoke-CBaseline -Integrated`。要求无脚本报错，松岭两位房主各 24 门，双方每局各归档一次，林间桥双线、原教学、重试、回座和专用服回归通过。对照两侧独有用例清单，不能因合并测试列表丢掉任一侧断言。

### C01 · 建立技能、区域和提示配置

**文件与接口**　新建 `T/tutorial_catalog.gd`、`T/forest_lessons.gd`、`T/cue_catalog.gd`。提供 `validate() -> PackedStringArray`、`rules() -> Dictionary`、`zones(route: RefCounted) -> Array[Dictionary]`、`cue(id: StringName) -> Dictionary`。读取上游 `native/levels/forest_bridge/{forest_route,forest_challenges,gate_relay}.gd`。

- [ ] **1 写 c_catalog。** `check(skills.size() == 11 and prompts.size() == 2 and not prompts.fork.has("mastered"), "11+2")`。重复 ID、未知路段、缺失动作、坏音频引用分别造例。
- [ ] **2 初测。** `Test-CLesson c_catalog` 应缺少目录接口或无法识别非法引用。
- [ ] **3 定义表。** 按下文 C04 录入 ID、归属、累计方式、目标值，情境限定为 `fork/reset`。提示表包含动作 ID、文案模板、按键槽、语音候选、优先级、失效条件。逻辑错误禁用对应项并报告，单个音频缺失仅降级声音。
- [ ] **4 生成区域。** 按当前 Forest.ID 和真实段弧长绑定 `camp/rise/bends/logs/gate/creek/jump/summit`。在 bends 沿段每 2 米比较前后 7 米水平切向，按上游转弯判据 0.20 弧度合并相邻同向样点，每弯唯一 ID。记录入弯、出弯截面并在路线图核验左右各有机会。读取机关与坡唇常量，其他地图不自动注册林间桥教学。
- [ ] **5 复测。** `Test-CLesson c_catalog` 通过。检查左转缓坡、直行断桥、合流 CP06、越界窗口和非林间桥空配置。

### C02 · 用权威物理确认路段机会

**文件与接口**　新建 `T/lesson_facts.gd`，改 `native/ride/{course_run,ride_facts}.gd`、`native/session.gd`。`observe(frame: Dictionary, inputs: Dictionary) -> Array[Dictionary]` 每有效物理步一次，`clear_attempt() -> void` 清空未决窗口。通过现有 `RideEvents.append(tick, kind, leg, data)` 输出。

- [ ] **1 写 c_facts。** `check(held_rows.size() == 1 and early_landing.is_empty(), "one hold, no contact credit")`。覆盖同区停留、后退再过线、同帧出区和复位、空中越过缺口。
- [ ] **2 初测。** `Test-CLesson c_facts` 应缺少出弯、压缩或稳定驶出的证据。
- [ ] **3 补采事实。** 复用 B 的 stroke、release、miss、danger、lean、brake、crouch、takeoff、landing、branch、merge 和 retry。新增团队行 `kind="lesson_zone", leg=-1`，data 仅含标量 `zone, visit, attempt, entry_tick, side, acted_mask, fault_mask, outcome, reason`。左右位掩码为 1、2，合计 3。outcome 取 `ok/failed/unknown`，不发送掌握状态。entry_tick 为进入区域时的整局有效骑行帧。每局 visit 单增，区域每次有效进入至退出最多一行，穿越检测用前后弧长，进区前已按住的有效控制也计入。
- [ ] **4 确认每个区域的结果。** 取权威接触、打滑、刹车、下压和曲柄结果，按 C04 表在离区或明确失败时结束判定。双轮接地沿用 `bike.loads.min() > 0`。先判定本帧是否摔车，再记录结果，最后重生或发终局。暂停只冻结，主动复位、自动卸力和半途进入的残缺机会标 unknown。专用服照常生产事实，观察器不改车辆。
- [ ] **5 复测。** `Test-CLesson c_facts` 通过。核对同输入启停观察器时逐帧位置、速度、曲柄、门号、尝试、用时和团队结果保持一致。

### C03 · 接收、回座和协议兼容

**文件与接口**　改 `native/net/{ride_receiver,ride_sync}.gd`、`native/ride/ride_recorder.gd`、`native/build_info.gd`、`N/b_sync.gd`。新增 `_valid_zone(data: Dictionary) -> bool`，对外仍是 `accepted(row) / updated(head) / gap(first,last,track)`。

- [ ] **1 写 c_wire。** `check(ids == [1,2,3,4] and bad_rows == 0, "ordered valid only")`。输入 1、3、2、重复 2、4，另测旧局、非法腿、掩码 4、无效区域、错误类型和超长原因。
- [ ] **2 初测。** `Test-CLesson c_wire` 应因 B 接收白名单拒收新行或缺少校验而失败。
- [ ] **3 接通可靠链。** 扩展 TEAM、行校验、RideRecorder.DATA 及对应历史字段过滤。验证 `0 ≤ entry_tick ≤ row.tick`，按区域限定原因码和掩码，拒绝矛盾字段。沿用最近 256 条重发和 1000 字节批次上限，轨迹仍走独立通道。只接受权威来源，禁止客户端上传结果。
- [ ] **4 固定版本。** 新行改变接收契约，分配区别于 C00 的未占用测试协议并同步握手、导出清单和混版用例。验证前一整合版、B 1009、上游 12 均在开骑前明确拒绝。沿用 B 的缺号暂存与摘要补偿，缺失的技能证据不从累计量补造。
- [ ] **5 复测。** `Test-CLesson c_wire`、`Test-CLesson b_sync`、`Invoke-CLan foundation @('--foundation-only')`。核对窗口内外各一次恢复、重复终局、双方按序一致及批次实测字节数。

## 二、本机学习与恢复

### C04 · 11 项技能的逐项判定

**文件与接口**　新建 `T/skill_evaluator.gd`、`T/tutorial_progress.gd`。`evaluate(row: Dictionary, local_leg: int) -> Array[Dictionary]` 生成 `{skill, direction, result, reason, run_id, seq}`。`apply_row(row: Dictionary, results: Array[Dictionary]) -> PackedStringArray` 在一次事务内更新本行涉及的全部技能，返回首次达标 ID。`mastered(id: StringName) -> bool` 只读。

| ID 与阈值 | 有效机会和结果 | 边界与反例 |
| --- | --- | --- |
| S01 交替踩踏，连续 6 | 本人首脚计 1，后续本人有效脚之间必须有对侧有效脚 | 两人各 3 脚时本人计 3。本人真空踩清段，队友失误不记本人失败 |
| S02 松脚，连续 3 | 本人有效 stroke 后的首个主动 release，source 为 input | 长按到再次轮到本人且未松开记一次遗漏。无前脚、重复松键、重启确认、自动释放不计 |
| S03 限时接力，连续 5 | 有对侧前脚，本人在 danger 前完成普通接力 | 首脚不计。本人进入 danger 中断，随后补踩不补发及时成功 |
| S04 救车，累计 2 | 本人 stroke 且 rescue 为真 | 红条、长按、超时均不授予成功。明确轮到本人且超时才记救车失败 |
| S05 压弯，左右各 2 | 负责该方向的腿在弯区有效压弯且顺利出弯 | 同弯限一次。未负责方向不计，单侧满 2 停止该侧常规提示，两侧均满只奖励一次 |
| S06 合刹，累计 2 | 按上游 brake 条件打开需要减速的窗口，两腿有效制动重叠，降至该段建议速度或在闸前停稳 | 同一制动区不因反复点按刷次数。绿灯直过、可选接力未完成不计失败 |
| S07 湿桥，累计 2 | 从 creek 入口到出口完整通过，未出现失控打滑及复位 | 以权威 sliding 为滑移证据，滑移且随后偏离道路或跌落判失控。正常修正不追责，走断桥无结果 |
| S08 协作蓄力，累计 2 | load 区内双方下压重叠且 compression ≥ 0.04 米 | 0.039 不达标，持续 60 帧仅一次。压缩不足不能推断谁错 |
| S09 卸载，累计 2 | 同一有效蓄力机会内，双方分别在释放区至坡唇前主动松开，随后确认 takeoff | 过早或过迟只给可确认的一方纠错。无人获得该次团队成功，已获得的 S08 保留 |
| S10 落地，累计 2 | 落在断桥对岸 DECK 之后，确认双轮接地，稳定驶出落地区 | 建议以 DECK 后 5 米为出口，过线时双轮接地且着陆后无失控或复位。只有 landing、短暂碰地、落在区外均不足 |
| S11 冲刺，累计 1 | 末 34 米同次尝试中双方至少各一脚连续有效交替，且收到全程 finish | 在终局前缓存候选。纯滑行、退出、drill 或手动复位不计。原全程成绩保留 |

- [ ] **1 写 c_skills。** 为每行建立“少一次、刚好、再一次、无资格、重复”用例。`check(local_after_six == 3 and first_awards.count("S05") == 1, "personal and both turns")`。复用 `N/b_inputs.gd` 的 90／131／132 帧夹具。
- [ ] **2 初测。** `Test-CLesson c_skills` 应缺少判定器或出现按团队脚数提前掌握。
- [ ] **3 处理个人事件。** 仅按 `seats[local_index()] - 1` 绑定本机，区分操作者索引和解剖腿位。缓存待定输入只消费最终结果。同一救车脚可分别影响 S01、S04，S03 保持中断。只有本人失误才给个人失败。
- [ ] **4 处理区域与计数。** C02 使用上表的区域标准，客户端结合动作掩码和自己腿位归属。每个 `(run_id,seq,skill)` 至多更新一次，先处理整行再前移游标。S01～S03 遇重生、新局、无法补齐的事件缺口清连续段；S04～S11 已得次数跨局保留。unknown 不增失败。所有计数封顶，不产生等级。
- [ ] **5 复测。** `Test-CLesson c_skills` 和 `Test-CLesson c_facts`。确认 S05 单侧停教、AI 换腿补齐、正确卸载方免纠错、已掌握值无降级路径。

### C05 · 持久化、损坏恢复与教学重置

**文件与接口**　新增 `T/tutorial_store.gd`，扩展 `T/tutorial_progress.gd`。`open_root(path: String) -> Error`、`load_latest() -> Dictionary`、`enqueue(doc: Dictionary) -> void`、`drain() -> Error`、`close() -> void`。`snapshot() -> Dictionary`、`restore(doc: Dictionary) -> Error`、`reset_at(run_id: String, seq: int) -> void`。

- [ ] **1 写 c_storage。** `check(restored == saved and old_profile_bytes == after_bytes, "isolated snapshot")`。加入双写入者、临时文件中断、三份备份、未来版本、无可恢复备份、旧写回调晚到、重置后收到旧序号。
- [ ] **2 初测。** `Test-CLesson c_storage` 应报告缺少独立存储或重置后进度复活。
- [ ] **3 定义独立文件。** 在 `RideRecorder.storage_path()` 下建 `tutorial/tutorial-progress.json`，用专属锁。B 的 PlayerProfile v1 严格校验五字段，保持原样。版本 1 原子保存 revision、reset_epoch、重置局号与有效帧边界、11 项掌握和计数、左右弯次数、当前局 ID 与已处理 seq、闭局标记。偏好另存。首次无文件才初始化，禁止扫描旧历史回授。
- [ ] **4 落盘和恢复。** 复用 `native/ride/profile_store.gd` 的单写、同目录临时文件、回读校验、原子替换与最近 3 份有效备份机制，避开其专用档案和历史校验。首次掌握、检查点、断开、退出和终局立即排队，其他变化每 15 秒保存。失败保留脏状态并提示，未来版本停写，损坏保留原件。重置以新 epoch 和当前消费边界落盘，取消旧待写，成功后旧代备份不得恢复；失败时明确未完成。
- [ ] **5 复测。** `Test-CLesson c_storage`、`Test-CLesson b_storage`、`Test-CLesson b_profile`。重开仍掌握、重置不改档案与成绩、只读故障仍能骑行。

### C06 · 管理会话和渐进纠错

**文件与接口**　新建 `T/tutorial_manager.gd`、`T/tutorial_recovery.gd`，改 `native/session.gd`。`attach(receiver: RefCounted, root_path: String) -> void`、`bind_seat(index: int, seats: Array) -> void`、`shutdown() -> void`、`record(result: Dictionary) -> void`、`help_for(id: StringName) -> int`。输出 `signal learned(ids: PackedStringArray)` 和只读 `view() -> Dictionary`。

- [ ] **1 写 c_lifecycle。** `check(help_trace == [1,2,3,3,0] and still_mastered, "temporary only")`。同一次早松、掉桥、重生三条记录只算一次。验证同局重连、先摘要后明细、回座换尝试与重赛。
- [ ] **2 初测。** `Test-CLesson c_lifecycle` 应缺少恢复逻辑或重复激活鼓励。
- [ ] **3 绑定生命周期。** 在 B 接收器首次开局前绑定本机席位，accepted(start) 先暂存，updated 确认身份后开启；普通事件不能换局。按 C04 整行处理，回座补发可更新进度但不播历史音画。`gap(track=true)` 不影响技能，事件缺口放弃半个窗口并更新边界。终局先结清候选再关闭，专用服无本地管理器。HUD 重建不得重订阅或清档。
- [ ] **4 实现纠错。** 分技能按同一次动作机会去重。已掌握时第 1 次只说明原因，第 2 次恢复相关高亮与语音，第 3 次起完整指导。成功立即归零。未掌握维持完整提示。相关检查点重试保留、暂停冻结、新局清空。重置时清除未决动作、奖励和临时计数。记下本机最近确认的有效骑行帧，C02 的区域事实补存标量 `entry_tick`，在 C03 校验并归档。始于重置帧或更早的机会一律跳过，防止在途消息重新记入旧动作。
- [ ] **5 复测。** `Test-CLesson c_lifecycle`、`Test-CLesson b_lifecycle`。开关显示不影响进度，退出重进不补播，换腿和队友失误不串人。

## 三、场景与声画

### C07 · 统一选择当前指令

**文件与接口**　新建 `T/tutorial_director.gd`，改 `T/forest_lessons.gd`。`candidates(frame: Dictionary, view: Dictionary) -> Array[Dictionary]`、`select(items: Array[Dictionary], context: Dictionary) -> Dictionary`。指令字段 `id, action, priority, scope, skill, text_key, marker, voice_key, expires_tick`，scope 绑定局号、尝试、分支与区域。

- [ ] **1 写 c_director。** `check(winner.priority == 0 and after_air.id != "release", "preempt and expire")`。五种优先级同帧出现，模拟选路、改选、暂停、腾空、投票撤销和终局。
- [ ] **2 初测。** `Test-CLesson c_director` 应缺少选择器或离区后仍有旧动作。
- [ ] **3 构建候选。** 起步区轮踩和松脚，接力按本人动作，连续弯和碎石下坡按方向与速度，木闸按当前信号及可选接力状态，分岔提示左转缓坡、直行断桥。湿桥控速，断桥按 Approach、Load、Release、落地切换。合流清分支，冲刺到终点。复位按当前模式和票数显示。
- [ ] **4 排序与清理。** P0 危险、P1 必须立即执行、P2 新机制、P3 纠错、P4 首次掌握。相同动作融合纠错，平级取截止最早再按固定 ID。每次只输出一条主提示。危险、必要重启和协作状态独立保留。切换 scope 即废弃旧指令，危险解除重新求值，奖励可延至本局安全时刻。
- [ ] **5 复测。** `Test-CLesson c_director`。30 米内速度低于 27 km/h 先加速，最后 9 米转蓄力、1.4 米转释放、越过坡唇不再喊松手。安全路线不得触发跳跃课。

### C08 · 基础偏好与快捷开关

**文件与接口**　新建 `T/tutorial_settings.gd`，改上游 `native/presentation/desktop_options.gd`、`native/main.gd` 与 `native/hud.gd`。`load_from(path: String) -> Error`、`set_option(key: StringName, value: Variant) -> Error`、`toggle_hints() -> void`、`effective(muted: bool) -> Dictionary`、`signal changed`。

- [ ] **1 写 c_settings。** `check(before == after_two_toggles and muted.subtitles and not muted.audible, "restore choices")`。检查两份独立 QA 根、取消重置、确认重置及坏配置。
- [ ] **2 初测。** `Test-CLesson c_settings` 应缺少语音与字幕解耦或快捷恢复原值。
- [ ] **3 接入设置。** 仅视觉教学、伙伴语音、语音字幕三个开关，默认均开。独立人声音量默认 80%，限制 0～100%，另有二次确认重置。单独写 `tutorial-settings.cfg`，用隔离路径，启动时回读。当前设置即时应用，重置只调用 C05/C06。
- [ ] **4 替换重复开关入口。** H/X 共用一次非重复按下事件，临时关闭普通教学、字幕、提示音、奖励，后台仍学习。恢复沿用个人偏好且不补播。保留其他地图现有行为。总静音不影响字幕，关闭视觉教学仍可单开字幕。危险与必要协作状态绕开开关。
- [ ] **5 复测。** `Test-CLesson c_settings`，再运行物理脚本内的 desktop_input、desktop_options 验证。最小窗口可操作，改键捕获时 H 不误切换。

### C09 · 让本端 HUD 只显示当前需要的信息

**文件与接口**　新增 `T/tutorial_hud.gd`，接入 `native/hud.gd` 的 `_dashboard / _process / _rebuild`、上游 `native/ride/ride_coach.gd` 及 `native/ride/local_input.gd`。`present(cue: Dictionary, frame: Dictionary, prefs: Dictionary) -> void`、`show_mastery(ids: PackedStringArray) -> void`、`clear() -> void`。

- [ ] **1 写 c_hud。** `check(primary_count == 1 and danger_visible and not stale_reward, "one clear prompt")`。固定一熟一新两端画面、两种腿位、H/X、改键、手柄拔出和快速重赛。
- [ ] **2 初测。** `Test-CLesson c_hud` 应暴露原四项重赛清零、旧提示叠加或错误键位。
- [ ] **3 统一显示入口。** 林间桥只消费 C07 的结果。把旧 coach.hint、路段文案和木闸动作建议归并为候选，移除这条路径上的旧 successes/failures 判定和“空踩”文本匹配。保留计时、方向、信号、倒计时及其他地图兼容路径。练习只在有等价机会时使用共享进度，不增加全地图课程。
- [ ] **4 区分双方。** 从真实输入绑定渲染键名，手柄显示 RT、LT、A 等当前有效控件。本人已按住且需救车显示“先松开，再补踩”，另一端只显示“等队友接力”。合刹与下压展示当前参与情况。侧边首次掌握图标配短文字显示 2 秒，同批合并，危险时延后，离局清空。无队友等级、失误标签或个人排名。
- [ ] **5 复测。** `Test-CLesson c_hud`。在 960×540、1280×720、1920×1080 核查主提示、字幕、奖励、红条、重启提示不互相遮挡。保存样图供 C10 和 C13 对照。

### C10 · 踏板和道路引导跟随实际路线

**文件与接口**　新建 `T/scene_guidance.gd`、`N/c_capture.gd`，复用上游 `native/pedal_marker.gd` 和 `native/levels/ride_experience.gd`，改 `native/main.gd`、`native/hud.gd`。`show_cue(cue: Dictionary, frame: Dictionary, route: RefCounted) -> void`、`clear() -> void`。真实截图脚本独立于无窗口测试列表。

- [ ] **1 写 c_guidance。** `check(colliders == 0 and hidden_after_merge and marker_leg == my_leg, "local visual only")`。测试两个分支切换、出弯、复位、暂停、关提示和 20 次重建。
- [ ] **2 初测。** `Test-CLesson c_guidance` 应缺少标记生命周期或旧路线标记残留。
- [ ] **3 接入表现。** 复用随骑手投影的本人踏板圈。沿真实赛段 `sample(s)` 的中心、切线和路面法向放置弯向箭头、制动带、蓄力带和释放线。用图形加文字区分按下和松开，不只靠颜色。绘制节点无物理体，复用网格与材质，不逐帧创建节点。
- [ ] **4 截图。** 仿 `N/forest_art_capture.gd` 在独立 QA 目录用真实引擎捕获起步、红条、合刹、分岔、湿桥、蓄力、释放、落地、合流、掌握和全关状态。`New-CQaRoot` 后运行 `& $env:GODOT --path native --resolution 1280x720 --fixed-fps 60 --log-file "$env:BB_QA_DIR/capture.log" --script res://tests/c_capture.gd`，另测两种边界尺寸。
- [ ] **5 复测。** `Test-CLesson c_guidance` 通过。逐图确认没有跨分支箭头、腾空释放线、遮挡落点或断桥缺口被覆盖。比对原路线碰撞体和重复重建后的节点数量。

### C11 · 离线中文伙伴语音、字幕与提示音

**文件与接口**　新增 `T/tutorial_voice.gd`、`native/presentation/sounds/tutorial/`、`docs/qa/tutorial-voice.md`，更新 `T/cue_catalog.gd`、`native/presentation/{ride_audio,ride_presentation}.gd`。`offer(cue: Dictionary, now_ms: int, prefs: Dictionary) -> bool`、`cancel(scope: Dictionary) -> void`、`signal subtitle_changed(text: String)`。

- [ ] **1 写 c_voice。** 用模拟时钟和假播放端验证 `check(first and not at7999 and at8000 and peak_voices == 1, "voice timing")`。另测紧急打断、静音字幕、缺失资源、在途语音失效和连续同类防重复。
- [ ] **2 初测。** `Test-CLesson c_voice` 应缺少独立声部或普通播报绕过 8 秒限制。
- [ ] **3 制作与登记资源。** 先列 11 项技能、2 情境、纠错和鼓励的触发条件、台词、字幕、文件名、时长和来源。使用 Sound 生成原创普通话短句和非音乐提示音，同一位热情自然的骑行伙伴，无无线电效果。高频情境至少两个可替换短句，例如“该你啦”“接上这一脚”。避免在语音里写死按键。逐句试听、去前导静音、统一响度，导入本地 WAV 并核查导出清单。缺成品时仅标降级通过。
- [ ] **4 调度播放。** 普通语音按两次实际起播相隔 8000 ms，候选足够时不连用同一句。危险先打断并给即时提示音，短窗口容不下语句就只给音效与视觉提示。总静音覆盖教学人声与音效。独立关闭语音或丢失文件时仍按开关显示有效字幕；被打断立即清字幕。奖励只触发一次轻音，鼓励可被取消。专用服不加载音频。
- [ ] **5 复测。** `Test-CLesson c_voice`，再离线用真实音频设备检查导出包里“接力 → 合刹 → 蓄力 → 释放 → 落地”及错误恢复。记录实际起播时间、字幕消失时刻与听感。无声自动测试不作试听证据。

## 四、联合验收与交接

### C12 · 帧率对照、双端差异和故障注入

**文件与接口**　新增 `N/c_replay.gd` 和 `tools/compare_tutorial.py`，改 `native/test_driver.gd`、`tools/test_lan.py`、`tools/test_physics.py`。新增测试专用 `--tutorial-only`，要求 `--route forest` 和 `--pair-dir`。每局输出 `<pair-dir>/<run_id>/host-tutorial.jsonl`、`guest-tutorial.jsonl`，比较器签名 `python tools/compare_tutorial.py <pair-dir>`。

- [ ] **1 写对照。** `check(on.physics == off.physics and on.learned == off.learned, "no gameplay effect")`。建立同一录入序列、两端不同偏好和初始技能的样本。故意改一侧归属、漏一条事件或重复奖励，比较器必须非零退出。
- [ ] **2 初测。** `Test-CLesson c_replay` 和 `Invoke-CLan tutorial @('--route','forest','--tutorial-only')`。确认预期失败来自缺少对照或新模式，记录原测试的正常行为。
- [ ] **3 建立回放。** 30／60／144 FPS 分别用相同有效输入跑教学开关对照，以物理帧对齐车辆、踏板、腿位、检查点、复位、终局及每技能结果。剔除随机局号、绝对时间与渲染插值，保留真实物理差异。测试脚本用假播放端。将三档结果比较接入物理套件。
- [ ] **4 运行双端。** 仅测试驱动记录局号、序号、机会 ID、腿位、结果、提示 ID 和奖励次数。两端独立目录，交换房主与腿位，包含 AI 学会转联机、失败三次再成功、队友早松、关教学、分支改选、回座补发、旧局重放、重置、重复终点和重赛。比较共同事实和团队终局，分别按本端预期核查个人结果。缺口用例单列，不能要求两端 HUD 一致。记录不含地址、凭据、原始个人存档。
- [ ] **5 复测。** `foreach ($fps in 30,60,144) { Test-CLesson c_replay $fps }`。运行上面的 tutorial 命令，紧接 `python tools/compare_tutorial.py "$env:BB_QA_DIR/pair"`。要求非空样本、两种房主均覆盖、输出 `PASS tutorial pairs`，无重复授予、无危险漏显、无串局。真实窗口和实体双机另验。

### C13 · 发布候选验证与本地交接

**文件**　补齐 `docs/qa/adaptive-tutorial.md`、`docs/qa/tutorial-voice.md`、`BigBike_HANDOFF.md`、`BigBike-开发清单.md`、`BigBike-双平台开发Prompt手册.md`、`README.md`、`native/README.md`，保留上游已有 V0.5-03 验收记录。全量证据放隔离的 `builds/qa-c-*/`。

- [ ] **1 核对覆盖。** 按下表将设计条款映射到测试、命令、样本与结果。任何空样本、只跑一次主线、只有导出或仅有截图的场景保持未验。记录环境、源码版本、协议、地图配置和生成物摘要。
- [ ] **2 串行源码回归。** `Invoke-CBaseline -Integrated -Tutorial`。对照 C00 的 B、上游及整合数据，补测 `Invoke-CLan swap @('--route','forest-jump','--clean-ride','--swap-legs')`。记录物理及帧率、运动与统计包字节、相同场景帧耗时、写档耗时。失败保留首次现场，查明后新建目录复测，不放宽断言。
- [ ] **3 独立导出。** 下方标签只用于本地 QA。核查 Windows 和 macOS 相同构建、协议及资源，原生各自运行。两端重新核对松岭两局及真实双线，按每局日志给出的实际房主腿位运行 `python tools/compare_pair.py <host.log> <guest.log> --host-leg left --foundation`，右腿改用 `right`。每对完整日志须有 `matching_finish=true`，同一端同一局入账一次。分段练习不套用全程断言。
- [ ] **4 真人与跨端。** Windows 与 Mac 互换房主和左右腿做四种组合，分别用独立存档。两名新手无口头教学从林间桥起步走湿桥，再由熟手带新手过断桥。观察起步、木闸、选路、重试和首次独立补救，记下额外求助、过期指令、语音干扰及误解位置。无设备、真人或音频条件时写明未测和复测方法。
- [ ] **5 收口。** 按本地自动化、原生运行、同机双进程、实体双机、真人与外网分别列结论。检查文档链接、编号、差异、生成资源来源与暂存区。只有真实通过的任务可勾选。仅本地保留，勿将本轮证据写成远端 CI 通过。

```powershell
New-CQaRoot
$label = '0.5.0-c1-local'
python tools/build.py $label Release both
if ($LASTEXITCODE -ne 0) { throw 'Check export templates and build logs' }
$exe = (Resolve-Path (Join-Path $env:BB_OUT "$label/Release/windows/BigBike.exe")).Path
Invoke-CLan package-b @('--foundation-only') $exe -Package
Invoke-CLan package-finish @('--finish') $exe -Package
Invoke-CLan package-forest @('--route','forest') $exe -Package
Invoke-CLan package-jump @('--route','forest-jump') $exe -Package
Invoke-CLan package-c @('--route','forest','--tutorial-only') $exe -Package
python tools/compare_tutorial.py "$env:BB_QA_DIR/pair"
if ($LASTEXITCODE -ne 0) { throw 'Check packaged tutorial evidence' }
```

无双平台模板时分别执行 `Release windows` 与 `Release macos`，保留各自导出路径和日志。Mac 原生复测用 `BigBike.app/Contents/MacOS/BigBike` 的实际路径替换 Windows 程序，成品包命令均省略 `--project native`。只完成交叉导出不能勾选原生验收。

## 设计覆盖与故障隔离

| 设计要求 | 首要证据 | 出现异常时先查 |
| --- | --- | --- |
| Q1、Q2 整合与地图边界 | C00 基线，C01 目录，C12 双线，C13 雾岭与松岭 | 地图 ID、trial 结束路径、旧提示是否重复发出 |
| Q3、Q9 个人与协作归属 | C02～C04 逐机会数据，C06 换腿，C12 双端 | 座位映射、自动卸力、掩码、事件缺口 |
| Q4、Q5 纠错与路段调度 | C06 连续失败轨迹，C07 抢占，C10 截图 | 同次失败是否重复、scope 是否过期 |
| Q6、Q7 首次奖励和伙伴语音 | C05 重读，C09 HUD，C11 试听及时间戳 | 保存边界、冷却、静音、缺失资源 |
| Q8 控制与重置 | C05 存档故障，C08 控件，C09 改键 | 个人设置、临时快捷状态、重置代次 |
| Q10 单一管理与无物理副作用 | C03 线协议，C06 生命周期，C12 三档回放，C13 包验收 | 重复订阅、旧 coach 写入、专用服误建本端 |

**故障隔离顺序**　显示问题先关掉有问题的标记或声部，保留危险和必要操作。判定证据不完整时停发该技能结果，保留已确认进度。存档故障停止覆盖原件并保留待写状态。涉及协议或物理差异时停止该版本验收，使用 C00 对照包复现，按任务差异逐项定位，不重置用户工作区或删除历史档案。
