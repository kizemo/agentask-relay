# ecclaw · 项目级 Agent 铁律（唯一源）

> 本文件是 ecclaw 仓库稳定规则的唯一权威源，CLAUDE.md 通过 `@AGENTS.md` 引入。
> 全局个人红线（禁删文件、临时目录、额度纪律等）见 `~/.claude/CLAUDE.md`，此处不复述。
> 逐阶段证据与当前状态看 `task.md` 状态段 + 最新 `handoff-ecclaw-phase*-final-*.md`，本文件不记录易变状态。

## 项目是什么
- Electron 应用（electron-vite + TypeScript）：内嵌浏览器宿主 + 文档预览线 + MCP 工具桥。
- 文档预览核心文件：`electron/main/document-preview.ts`；输出为带标记纯文本块（如 `[单元格对齐]`、`[图片页]`）。
- 回归套件按轮递增命名 `runNN-*`（最新见 task.md 状态段）；每轮收尾块现编（`tsout-head` 惯例）。

## 回归分级（2026-11-21 起，替代「每阶段必跑全量」）
- **目的**：跨阶段累积性回归守卫（改共享契约会静默打断旧阶段套件）。**产出不是 PASS 数，是与上一轮逐套差分后的「新增红点清单」**。
- **L0 受影响族**（默认每阶段跑，2–4 分钟）：只跑与本轮改动文件相关的套件。映射：host/浏览器线 → `phase95`–`phase98` + `phase81`（文件库）；文档预览线 → 对应 `phase4x`/`phase3x` 族；画布线 → `phase88`–`phase94`；共享契约改动 → 加 `phase88`。
- **L1 全量**（`run165` 实测 **86 套**，约 25 分钟；含仓内 9 套 + 旧套件 77 套）触发条件二选一：改了 `electron/shared/types.ts` / `electron/preload/index.ts` / `electron/main/index.ts`；或累计 5 阶段未跑过全量。
- **差分判读用工具（已入仓，第一百零四阶段起）**：`node tools/regress-diff.cjs <上一轮summary> <本轮summary> [--related=<本轮相关族>] [--logs=<原始日志目录>] [--prefix=runNN] [--json=out.json]` → 直接输出「新增红点 + 待单跑复核清单 + 自愈项 + PASS 减少但 FAIL 未增 + 同名同数的既有噪声 + 计数口径漏计（给 `--logs` 时自动回原始日志校正）」。
  - 旧版（`C:/Temp/ecclaw-verify/regress-diff.cjs`）**留在原处不动**，已废弃：它把「与上一轮同名但**数不同**」也判成「同名同数 → 既有抖动，不必单跑」（第一百零三阶段实证 bug）。
- **红点归属三档**：① 本轮相关族 → **必须单跑复核**；② 与本轮无关族且与上一轮同名同数 → 既有抖动/固有噪声，**不必单跑**（省一轮）；②′ 与本轮无关族但**同名数不同** → **仍算新增红点，必须单跑复核**；③ `PASS=0 且 FAIL=0` → 日志前缀漏计，读原始日志确认。
- **SKIP 语义**：条件断言被跳过（harness 的 `skipCheck` 分支，日志 `[*] SKIP`）**不等于回归**；PASS 数变少但 FAIL 未增时，先看原始日志的 SKIP 行 —— 有 SKIP → 条件断言跳过；无 SKIP → 真断言缺失/套件中途挂，**必须单跑复核**。summary 行建议一并记 SKIP（`name: PASS=x FAIL=y SKIP=z`）。
- **跑批期抖动族处理 SOP**（第一百零四阶段定稿）：① 探针取证（排除 reload / DOM 重建 / handler 丢失）→ 确认产品侧无缺陷即**不回退产品**；② **单跑复核**该族（单跑全绿 = 跑批期抖动）；③ **加固断言**：固定等待改**轮询至多 3s 等期望状态**、补「期望状态」断言（别只判「主区非空」—— 主区停在别的视图也算过）；④ 差异记进 handoff 证据，不静默放过。
- **不重复起套件、不重复跑旧套件**（2026-11-21 用户明确指出「为什么又在测以前完成的任务」）：新增断言**并入已有的相关套件**（例：视图状态断言并入 `phase76-e2e.cjs`），不要另起一份断言重叠的新套件文件；旧阶段套件只在「**本轮改过它**」或「**它属受影响族**」时才跑；「已通过且本轮未触碰」的族直接跳过。
- 跑批窗口内**禁止碰应用数据**；全量回归放后台跑，同时只做只读工作（文档收官）。

## 每轮改码铁律
1. MCP 工具数恒 27，未获用户批准不得增减；无新增依赖。
2. **每轮可改多个产品文件**（用户 2026-11-21 批准）：改动面以**实现该功能/修复的最小闭环**为准 —— 跨层功能天然要动「共享契约 → 主进程 → 视图」，此时多文件是必需而非 sprawl；判据是**每个改动文件都能对应到本轮目标**，且**不顺手重构、不夹带无关改动**。文档预览线仍应尽量收敛在 `document-preview.ts` 单文件。
3. 不跑真站套件 `phase3s` / `phase3q`（会操作真实淘宝/生意参谋登录态）。
4. `F:\soft` 下真实 Office/PDF 档一律只读（是探针语料，不是工作对象）。
5. 探针/自测/临时产物只写 `C:\Temp\ecclaw-verify\`；跑自测需 `export NODE_PATH="F:/soft/00selfmade/ecclaw/node_modules"`。
6. 改 `electron/main/*.ts` 后必须 `npx electron-vite build`，再用 `Start-Process` 脱离会话重启 Electron；**跑 GUI 回归时改用沙箱启动器** `tools/start-sandbox-electron.ps1`（铁律 15：别抢用户前台）。
7. GUI 验证走 CDP，不用 computer-use（本应用截屏全黑）。
8. 禁 `git add -A` / `git add .`；只精确点名提交；Conventional Commits；收官提交序列 feat → docs → docs 回填 hash，不 amend。
9. `handoff-*.md` / `prompt-*.md` 不提交；历史遗留的已跟踪 prompt 修改（如 `prompt-ecclaw-phase59-next.md`）继续不提交（prompt 已不落盘，见「文档分工」）。
10. 无人值守跑批禁用 AskUserQuestion：选题自选，并在 README / task.md 状态段 / handoff-final 三处标注「用户未显式勾选」。
11. 浏览器标签页会话持久化（第一百零五阶段）：用户数据目录下多出 `openclaw/.openclaw/host-session.json`，**只存 url + partition**（不落 cookie / 标题 / 页面内容）→ 应用启动会自动恢复上次的标签页，跑批期若某套件对标签页数量敏感，先看是不是这条新行为。
    - **第一百二十阶段起**该文件每个标签页条目多两个布尔标记 `pinned`（固定）/ `muted`（静音）—— 仍是「无浏览内容」，不违反上一句红线；套件若断言会话文件字段集，把这两个算进去。
12. 浏览器访问历史（第一百零八阶段）：用户数据目录下多出 `openclaw/.openclaw/host-history.json`（**url + 标题 + 访问/键入计数，无 cookie / 页面内容**；LRU 上限 300 条）→ 启动后用户与 agent 的导航都会增量写它，套件若对工作台地址栏下拉（`wb-omni`）或 `historySuggest` 结果敏感，先看这条（跑批期历史会被写脏属预期，e2e 联想断言要排在回归之前跑）。**第一百二十一阶段补充**：同一文件新增「历史记录页」的读接口（按 URL 聚合列表）与删除接口（删该 URL 整条、立即落盘）→ e2e 断言历史删除会**真的改 `host-history.json`**（后续联想/历史断言的口径随之变化属预期）。
    - **第一百二十二阶段补充**：用户数据目录下多出 `openclaw/.openclaw/host-downloads.json`（**文件名 + 下载地址 + 来源页 + 大小 + 状态 + savePath，无文件内容、无 cookie**；LRU 上限 **200** 条）。注意 `ECCLAW_DOWNLOADS_DIR` 只改**下载文件落点**，**不改这份记录的位置** → 跑批期下载会往真目录写文件，e2e 一律用沙箱启动器的第三参覆盖到 `C:/Temp/...`；套件若断言「下载内容」页的行数/文件名，注意**同名去重会递增**（`base (1).ext`）→ 测试要用带时间戳的独立基名，别复用固定名。
13. 「删除浏览数据」对话框偏好（第一百一十九阶段）：用户数据目录下多出 `openclaw/.openclaw/host-clear-data-prefs.json`（**只存勾选状态 / 时间范围 / Cookie 范围，不存任何浏览内容**；**只在真的点「删除数据」时落盘，点「取消」不写**）→ 套件若断言「删除浏览数据」弹窗的**默认勾选**，必须**先把该偏好文件复位成缺省**（否则上一轮跑批的残留会让断言变红）。
14. **收尾必须附「非技术语言简述」（用户 2026-11-24 要求固化）**：每轮任务写完 handoff 之后，必须在会话里用**非技术语言**简要说明两件事 ——「本阶段做完了什么」「下阶段要做什么」，各 2~4 句，不出现文件名 / 函数名 / IPC / 套件名等术语。**本条即该要求的固化处**，后续每轮照办，不必再临时问用户。
15. **GUI 回归一律在沙箱里跑（用户 2026-11-25 要求固化）**：**禁止**在跑测试时抢前台（`SetForegroundWindow` / `ShowWindow(9)` / `keybd_event` / `AppActivate`）—— 会把用户正在用的窗口拽到前台、干扰同机其它任务。
    - **启动**：`powershell -ExecutionPolicy Bypass -File tools/start-sandbox-electron.ps1 9223` → 实例跑在**独立虚拟桌面**（`CreateDesktop` + `CreateProcess(lpDesktop)`）上，窗口不闪现在用户桌面、不抢焦点；已带 `--disable-backgrounding-occluded-windows / --disable-renderer-backgrounding / --disable-background-timer-throttling`（否则虚拟桌面窗口被判后台 → 定时器被节流 → e2e 假红）。
    - **停**：`powershell -ExecutionPolicy Bypass -File tools/stop-sandbox-electron.ps1 9223`（只杀该端口的实例）。
    - **套件**：跑批环境加 `ECCLAW_SANDBOX=1`；套件内的抢前台动作按该变量跳过，**依赖 OS 级真按键的断言记 `[*] SKIP`**（沙箱里按键只发给当前输入桌面，虚拟桌面收不到）——**SKIP ≠ 回归**（见「回归分级」）。
    - **摘要**：回归 summary 行要带 `SKIP=z`（`name: PASS=x FAIL=y SKIP=z`），否则 SKIP 会被误读成「断言缺失」。
    - 例外：需要真机前台交互的**一次性人工验证**（非自动化套件）才允许前台化，且**先跟用户打招呼**。

16. **画布视口缩放下的坐标口径（第一百二十三阶段）**：React Flow 视口带 `scale()` → `getBoundingClientRect()` 给的是**屏幕 px**，而元素 `style.left/top/width/height` 要的是**CSS px**，两者差一个 **zoom**。凡在画布上量位置（拖拽选区、遮罩、对齐、命中判定）必须**先求 zoom 再换算**（容器无边框无内边距时 `zoom = rect.width / el.clientWidth`），否则画布放大后元素整体偏移（实测 zoom=2.5 时裁剪框变成 x=0.2247 / w=0.7753，而拖拽本应是 x=0.03 / w=0.42）。相关：CDP `Input.dispatchMouseEvent` 的坐标与 `getBoundingClientRect()` **同空间**（实测 1:1），两者可互算。

17. **画布撤销历史落盘（第一百二十四阶段）**：用户数据目录下多出 `openclaw/.openclaw/canvas/<docId>/history.json`（**操作项 + 文档版本号，无媒体内容**；每栈上限 100 格、整份 4MB，超了从最老一格开始丢）→ 与 11/12/13 同族：**用户数据目录多出文件，套件可能敏感**。语义铁律：**历史 `revision` 与文档当前版本不等即整份作废**（fail-closed）；**文档不存在时不写历史**（不造孤儿目录）；**回放失败不动栈**。套件若断言画布文档目录里的文件清单，把这个文件算进去。
18. **GUI 套件不许自己 `spawn` Electron（第一百二十五阶段）**：自带实例的套件（`phase98/99/100/102/103/105/106` 等）**必须**走 `tools/start-sandbox-electron.ps1 <port> <desktop> <dlDir> <userData>`（第 4 参隔离 profile），**禁止**直接 `spawn(electron.exe)` —— 直起会把窗口开在**交互桌面**并激活，等于抢用户前台（违反铁律 15）。主进程侧配套：`ECCLAW_SANDBOX=1` 时窗口 `show:false` + `showInactive()`（显示但不激活）。新增/重写套件时照此办。
19. **GUI 套件启动逻辑入仓（第一百二十六阶段）**：起/停沙箱实例的代码**只写一份** —— 仓内共享库 `tools/lib/launch-sandbox-instance.cjs`（`launchSandboxInstance` / `waitForCdpTarget` / `stopSandboxInstance` / `stopSandboxPort` / `resetTempDir` / `killElectronByUserDataDir`）+ `tools/lib/cdp-client.cjs`（`connect` / `client` / `waitFor`）；**套件本体放 `tools/suites/<phaseNN>-e2e.cjs`**（不再只存在于 `C:/Temp/ecclaw-verify`）；仓内跑批器 = `node tools/run-gui-suites.cjs [套件名…]`（顺序执行、每套日志落 `C:/Temp/ecclaw-verify/gui-*.log`、末尾总汇总）。
    - 新增/重写 GUI 套件**必须**落 `tools/suites/` 并用共享库起实例；**禁止**再从 `C:/Temp` 复制粘贴一份启动逻辑。
    - 套件收尾一律 `stopSandboxInstance(inst.pid)`，且实例变量放**模块作用域**（崩溃路径也要杀，否则残留实例锁住隔离 profile → 下一个套件 `rmSync` 成片 EPERM）；**禁止**写 `try { execFileSync(...) } catch {}`（未 import 的 `ReferenceError` 会被一起吞掉 → 实例不杀）。
    - 跑批端口冲突是常态：每个套件用**自己的**端口 + 自己的隔离 profile；用户自己开着的实例端口**不得杀**（本轮惯例：另起 `9238` 之类空闲端口，必要时把套件的 CDP 常量改成读 `ECCLAW_CDP_PORT`）。

20. **套件该连哪种 profile（第一百二十九阶段）**：**隔离 profile 只适合「自带实例、自己造夹具」的套件**（`tools/suites/` 里 phase98–106、phase127/128、画布族 phase88–94）；**依赖真实 profile 状态的旧套件必须连用户实例**（文件库里预置的夹具、宿主事件库、灰度 rollout、`APPDATA/ecclaw/openclaw/.openclaw/{mcp/host-server.mjs, host-bridge.json}`）。
    - 给旧套件一个隔离 profile 的实例 → 报「文件库里没有这个文件」/「桥接端点未刷新」→ **整族假红**（本轮实测：86 套里 37 套红、432 个红点，全是这一类环境错配）。
    - 旧套件跑批口径 = 连真实 profile 实例 + 真实 APPDATA 桥接文件 + `ECCLAW_SANDBOX=1`（抢前台动作跳过）+ 下载目录指向该实例启动时的那个；**端口仍要避让用户实例**（旧套件的 CDP 常量已改读 `ECCLAW_CDP_PORT`，不设则默认 9223）。
    - **判读铁律**：`PASS` 数突然从几十掉到 2~3 且 `rc=2`（日志 FATAL 于第 2~3 条断言）= **环境缺夹具**，不是产品缺陷；先看日志首条 FATAL 的报错文案，再决定是补夹具还是改产品。

21. **旧套件全量入仓 + 三表分流（第一百三十阶段）**：旧套件（原先只在 `C:/Temp/ecclaw-verify/*-e2e.cjs`）已全部迁进 `tools/suites/`，只读夹具进 `tools/fixtures/`；套件里**不再写死路径** —— 统一用 `tools/lib/suite-paths.cjs` 的三个根：`USERDATA`（真实 profile，可被 `ECCLAW_USERDATA_DIR` 覆盖）、`FIXTURES`（仓内只读夹具）、`TMP`（运行期产物，铁律 5，可被 `ECCLAW_VERIFY_DIR` 覆盖）。
    - 跑批器 `tools/run-gui-suites.cjs` 按**三张表**分流：`SELF`（自带实例，直接跑）/ `ISOLATED`（跑批器起**一个**隔离 profile 沙箱实例给全族连）/ `REAL`（连**真实 profile** 实例：优先复用用户已开着的 9223，没有就自起一个真实 profile 的虚拟桌面实例、跑完必停；MCP 宿主桥的套件还要显式收 `host-server.mjs` + `host-bridge.json` 两个参）。
    - 新增/改写套件一律照这三个根写，**别再写死** `C:/Users/...` 与 `C:/Temp/ecclaw-verify`（自检：`grep -n "AppData\|ecclaw-verify" tools/suites/*.cjs` 应无命中）。

22. **画布图层顺序 = 文档 `nodes` 数组下标（第一百三十阶段）**：**数组下标越大 = 画得越靠上**（后画的压前面）→ 渲染侧 `zIndex: idx`、导出侧 `computeDrawOrder`（**父节点一定先于子节点**，否则老文档里排在父前的子节点会被分组底色盖住）。
    - React Flow v12 的 `calculateZ` = `node.zIndex ?? 0`，但 `elevateNodesOnSelect` 选中时 **+1000** → **必须关掉**，否则屏幕层叠 ≠ 导出层叠（"看着对的图导出就错"）。
    - 调层语义四条：只有**顶层节点**能单独调层 / 分组**连同子孙整体**移动 / 上移下移 = 与紧邻上下一个对象**换位**（不是数一格）/ 方向别写反（`forward` 往后挪、`backward` 往前挪）。

### 收尾自检清单（每轮最后一件事）
- [ ] handoff 已落盘（含改动清单 / 测试证据 / 下一步 / 避坑）
- [ ] 会话内已给出「非技术语言简述」（本阶段做了什么 + 下阶段要做什么）—— 见铁律 14
- [ ] 接力 prompt 会话内直出（不落盘），<30 行、只写指针

## 八步法（每阶段流程）
探针先行 → 选题 → 改码 → 自测 → build → 回归（L0 受影响族；达触发条件再跑 L1 全量）→ 文档收官（README §5.x + task.md 交付表与状态段）→ 提交。
- 选题前必跑 `node tools/axe-census.cjs F:/soft --json C:/Temp/ecclaw-verify/axe-census-NN.json`（结构元素频次普查），不要再手写一次性探针。
- 候选清单必然过期（已 19 次命中）：任何「未做/已做/无档」声明先落盘实测再执行。
- 禁止用几何启发式做版面判定（中文文档假阳性高）。

## 文档分工
- `README.md` §5.x：逐阶段交付记录与覆盖矩阵（CRLF，收尾脚本按 EOL 自适应）。
- `task.md`：任务台账 + 状态段（LF）。
- `handoff-*.md`：跨会话交接，多会话串行不覆盖；写路径索引，不复述全文。
- 接力 prompt：**不落盘**（用户 2026-11-10 定）—— 任务收尾时直接写在会话里给出，不再生成 `prompt-*-next.md` 文件；内容仍按 <30 行、只写指针（承接哪份 handoff + 本轮变化）的口径，具体内容以 handoff 为准。
  - 本条覆盖全局「两件套（handoff + prompt）」里的 prompt 部分：**handoff 仍必须落盘**，只有 prompt 改为会话内直出。
  - 仓库里既有的 `prompt-*.md` 是历史遗留，不提交、不再新增。

## 范围锁（防项目偏移）
- 开局指令若指向其他项目/目录（含用户转发的历史 prompt），先拒绝执行、核对归属，再行动。
- 收到过期 prompt（引用的 phase 已收官）：以 task.md 状态段与最新 final handoff 为准，并向用户点明偏移。


<!-- BEGIN RELAY-PORT -->
## 自动接力（Relay）—— 硬规则

本项目（ecclaw）启用会话自动接力。状态机：`docs\relay.json`；通用协议：`docs\AGENT-RELAY.md`；本项目裁决：`docs\RELAY-ADAPTATION.md`（优先级高于通用协议，低于本文件其余家规）；装置：`docs\relay\start-relay.ps1`（启动器）+ `docs\relay\relay-lock.ps1`（互斥锁）+ `docs\relay\relay-spawn.ps1`（起环驱动，仅 CLI 运行时用）。

### A. 启动：只在本项目内、由用户指令激活

1. **激活触发**：仅当用户在**本项目会话**内明确下达「启动接力链 / 继续接力 / 自动推进」指令时才可起链。**禁止**由项目外的监督会话代起本仓库的链，也**禁止**为别的项目起链时把本仓库顺带拉进来（跨项目起链会落进私有 workspace，读不到仓库）。
2. **起链必须走启动器**，不得手写 `session_create`：`pwsh -NoProfile -ExecutionPolicy Bypass -File "<仓库根>\docs\relay\start-relay.ps1" -Target "<目标批次>" -PlanDoc "<仓库相对路径的计划文档>" -MaxStages <N>`。启动器负责工作区校验、并发闸门、锁获取、台账初始化（只新建不覆写）、生成 `docs\relay\next-relay-prompt.txt`。
3. **启动器退出码**：`0` 可起链（`content` = `docs\relay\next-relay-prompt.txt` 全文）；`2` 工作区非法；`3` 已有链在跑 / 存在 `in_progress` 阶段 / 台账耗尽或 blocked（**不得起环**，如实汇报）；`4` 锁拿不到（**不得起环**，另一会话正在跑）。
4. **起环后转交锁**：拿到 `session_id` 立刻 `docs\relay\relay-lock.ps1 -Action adopt -SessionId <id>`；起环失败则 `-Action release`，不留死锁。
5. **起环方式**：运行时 = `mcode`。Start the next link with the built-in `session_create` tool: pass only `agent_name` / `title` / `workspace_dir` (backslash absolute path) / `model` / `content`; never pass `effort` / `defer_first_turn` / `parent_session_id`. 起环参数、禁止字段与失败回滚一律以 `docs\relay\ACTIVATION-PROMPT.txt` 为准。

### B. 每环自律

6. 开工第一步读 `docs\relay.json`。`status != "running"` ⇒ 不接力，正常收尾。
7. 本环身份 = `current_stage`；只允许写该阶段声明的写集，且必须先过 `docs\RELAY-ADAPTATION.md` 的并发检测。
8. 锁的持有者每几轮跑一次 `docs\relay\relay-lock.ps1 -Action renew` 续心跳（TTL 默认 1800 秒）；超时未续视为环已死，后继会话 `acquire` 会回收并留 `.stale.*` 存证。
9. `status == "running"` 且本环 acceptance 达成 ⇒ **回复用户之前**必须：先只追加方式回写 `relay.json`（本环 `status/session_id/model/tool_calls/finished_at` + `current_stage += 1` + `stages` 追加下一环），**回写前必须重读盘**，回读核对条数与署名；再按 §A.5 的起环方式起下一环（模型策略见 `docs\RELAY-ADAPTATION.md` 第 5 节），把返回的 `session_id` 回写 `next_session_id`；再 `relay-lock.ps1 -Action adopt -SessionId <新 id>` 转交锁。
10. 命中人工验收点 / 停链条件 / 写集冲突 ⇒ 写 `status="blocked"` + `note`，**不起新会话**，停下等人，并 `relay-lock.ps1 -Action release` 释放锁。
11. **终态口径**：全部阶段完成且 `blocked_on` 无未结项 ⇒ 写 `status="done"`（`current_stage > max_stages` 是完成信号，不是故障）；命中停链条件且尚未完成 ⇒ 写 `status="blocked"`。不得自行加长 `max_stages`。
12. `docs\relay.json` 的 `status` 改成 `running` 只有人能做。**agent 不得自行起链** —— 唯一例外是满足 §A 全部条件（用户在本项目内明确指令 + 启动器放行 + 拿到锁）。
<!-- END RELAY-PORT -->

