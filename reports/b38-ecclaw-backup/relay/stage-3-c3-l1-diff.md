# Stage 3 · C3 验证与门禁（单成员组拖成员 = 拖整组）

> 链：`docs/relay.json`（status=running / current_stage=3 / max_stages=4）
> 依据：`docs/relay/next-relay-prompt.txt` APPENDIX A4、`docs/relay/stage-1-c3-inventory.md`、`docs/relay/stage-2-c3-implementation.md`、`docs/plan-relay-next3.md` Stage 3 节
> 本环**产品码零改动**：只写本文件 + `docs/relay/p-*.json`（台账中间态，**不入 git**）+ 台账 `docs/relay.json`（只经闸门）。
> 门禁环境：`ECCLAW_SANDBOX=1`（铁律 15，独立虚拟桌面，不抢前台）；日志根 `C:\Temp\ecclaw-verify\`。

---

## 一、契约扫描（结论：契约未变）

| 命令 | 实际输出 | 判读 |
|---|---|---|
| `git status --short -- electron` | `?? electron/shared/clear-data.js` ／ `?? electron/shared/types.js` | 两项均为**历史遗留 untracked**（非本链产物、非已跟踪文件），**不算改动** |
| `git diff --stat -- electron` | **空输出** | `electron/**` 下**零已跟踪改动** ⇒ **IPC 契约未变** |
| `git status --short -- electron src tools` | 仅 `?? electron/shared/clear-data.js`、`?? electron/shared/types.js`、`?? src/logo_ec.psd` | `src/` / `tools/` 无改动；`src/logo_ec.psd` 是既有遗留 untracked（不提交） |

⇒ 与 stage-2 的契约扫描结论一致（stage-2 §一「IPC 契约零改动」得到独立复核）。
`electron/shared/types.ts` / `electron/preload/index.ts` / `electron/main/index.ts` 均未被触碰。

---

## 二、门禁表（读产物行，不认 `$LASTEXITCODE`）

| # | 门禁 | 命令 | 实际结果 | 计数 | 日志（绝对路径） |
|---|---|---|---|---|---|
| 1 | 类型检查 | `pnpm typecheck`（主仓根） | **PASS**（产物行 `TYPECHECK_RC=0`） | 无报错输出 | `C:\Temp\ecclaw-verify\stage3-c3-typecheck.log` |
| 2 | 构建 | `pnpm build` | **PASS**（产物行 `BUILD_RC=0`；`✓ built in 226ms`） | renderer `index-CAyiUlC8.js` 1,439.33 kB / `index-Bl4M_Yl1.css` 94.86 kB | `C:\Temp\ecclaw-verify\stage3-c3-build.log` |
| 3 | 纯函数自测 | `tsc src/lib/tab-groups.ts --outDir C:\Temp\ecclaw-verify\c3-lib-stage3` → `node C:\Temp\ecclaw-verify\stage2-c3-selftest.cjs C:\Temp\ecclaw-verify\c3-lib-stage3\tab-groups.js` | **PASS** | **13 PASS / 0 FAIL** | `C:\Temp\ecclaw-verify\stage3-c3-selftest.log`（自测脚本沿用 stage-2 的 `C:\Temp\ecclaw-verify\stage2-c3-selftest.cjs`；**重新编译**当前源码到 `c3-lib-stage3`，未复用 stage-2 的旧产物） |
| 4 | 受影响族五套 | `ECCLAW_SANDBOX=1 ECCLAW_LOG_DIR=C:\Temp\ecclaw-verify\stage3 node tools/run-gui-suites.cjs phase95-e2e phase96-e2e phase97-e2e phase98-e2e phase81-e2e` | **PASS（复核后）** | 批次 **535 PASS / 1 FAIL / 2 SKIP**；单跑复核后 **535 PASS / 0 FAIL / 2 SKIP** | 批次：`C:\Temp\ecclaw-verify\stage3-c3-suites.log`；逐套：`C:\Temp\ecclaw-verify\stage3\gui-phase{95,96,97,98,81}-e2e.log`；单跑：`C:\Temp\ecclaw-verify\stage3-c3-suites-rerun.log` + `C:\Temp\ecclaw-verify\stage3-rerun\gui-phase95-e2e.log` |

> 日志隔离：跑批用 `ECCLAW_LOG_DIR=C:\Temp\ecclaw-verify\stage3`（新目录），**未覆盖 stage-2 的 `gui-*.log`**；单跑复核另落 `stage3-rerun\`。

### 2.1 受影响族逐套（与 stage-2 基线对拍）

| 套件 | 本轮（批次） | stage-2 基线 | 差分判读 |
|---|---|---|---|
| `phase95-e2e` | 389 PASS / 1 FAIL / 1 SKIP | 390 / 0 / 1 | **1 个红点** ⇒ 触发「本轮相关族必须单跑复核」，见 §2.2；**单跑复核后 390 PASS / 0 FAIL / 1 SKIP 全绿** |
| `phase96-e2e` | 60 PASS / 0 FAIL / **1 SKIP** | 59 / 0 / 2 | PASS +1 / SKIP −1 ⇒ **SKIP 抖动**（OS 级真按键断言），**非回归**（AGENTS.md：SKIP ≠ 回归） |
| `phase97-e2e` | 33 PASS / 0 FAIL | 33 / 0 / 0 | 一致 |
| `phase98-e2e` | 25 PASS / 0 FAIL | 25 / 0 / 0 | 一致 |
| `phase81-e2e` | 28 PASS / 0 FAIL | 28 / 0 / 0 | 一致 |
| **合计** | **535 PASS / 1 FAIL / 2 SKIP** | 535 / 0 / 3 | 断言总数同为 538；单跑复核后 **零红** |

**新增 20 条 C3 断言全绿**：`tools/suites/phase95-e2e.cjs` C3 段（:2345 起）在批次与单跑两次均全部 `[*] PASS`（单跑日志 `C:\Temp\ecclaw-verify\stage3-rerun\gui-phase95-e2e.log` `RESULT: 390 PASS / 0 FAIL`）。

### 2.2 唯一红点的单跑复核（判定：**跑批期抖动，非回归**）

- 红点：`[*] FAIL 重启后标签顺序恢复（后开的 p144b 排在 p144 前） · null`
  （`C:\Temp\ecclaw-verify\stage3\gui-phase95-e2e.log` 第 369 行；属 phase149/144 的**启动顺序恢复**断言，**与 C3 断言无关** —— C3 段在该行之后才开始）。
- 单跑复核：`ECCLAW_SANDBOX=1 ECCLAW_LOG_DIR=C:\Temp\ecclaw-verify\stage3-rerun node tools/run-gui-suites.cjs phase95-e2e`
  ⇒ **390 PASS / 0 FAIL / 1 SKIP**，同一行变绿：
  `[*] PASS 重启后标签顺序恢复（后开的 p144b 排在 p144 前） · ["http://127.0.0.1:52481/p144b","http://127.0.0.1:52481/p144"]`。
- **根因判读**：该断言依赖**全局 settings 顶层键 `browserTabOrder`**；同批次里**真实 profile 实例（@9238）**与**隔离实例**先后写同一份 settings（批次日志可见 `keys=8` → `keys=2`），隔离实例重启时若读到被另一实例覆盖的键集 ⇒ 顺序还原落空 ⇒ 报 `null`。属**跨实例 settings 竞争**，与本链 C3 改动（拖拽通道 + 纯函数，无契约、无落点/提交改动）无因果关系。
- 处置：按 AGENTS.md「跑批期抖动族处理 SOP」—— **不回退产品、不改断言阈值**；仅如实记录，留给后续链在**隔离 settings 或错峰写**方向加固（本环**产品码零改动**，未做任何加固）。
- 跑批前自检：无同名 runner 在跑（唯一的 node 进程是 `rea-agents` MCP 服务，非跑批器）；`8897/8898` mock **未监听**（`netstat` 无命中），本轮受影响族**不依赖**它们（phase95/96/97/81 用真实 profile 沙箱实例，phase98 自带实例）⇒ 未起 mock（如实写明，不假称已起）。

---

## 三、L1 决策：**不跑全量，沿用 run183**

| 判据 | 结论 |
|---|---|
| `electron/shared/types.ts` / `electron/preload/index.ts` / `electron/main/index.ts` | **零改动**（§一 契约扫描）⇒ 不满足 AGENTS.md 的 L1 触发条件之一 |
| 累计 5 阶段未跑全量 | **未触发**（上一轮全量基线为 run183，紧邻本链） |
| 落点/提交面 | 复用既有 `host:tabs-reorder`，**调用面与契约都没变** |
| ⇒ 决策 | **不跑全量 L1**，沿用基线 **run183 = 3076 PASS / 0 FAIL / 3 SKIP（107 套）** |

理由（原文口径）：契约未变 ⇒ 全量回归不会因本链改动产生新红点；本链以「**受影响族 L0 全绿 + 纯函数自测全绿 + 契约扫描零改动**」作为回归证据（§二）。
若后续任一环动了 `electron/**`，必须补跑全量 **run184** 并与 run183 **逐套对拍**（零新红为硬判据）。

---

## 四、C3 最终功能口径（一句话）

> 在**横排**标签栏上，拖动「分组里只有一个非固定成员」的那个标签页，会**整组一起挪位置**（垂直标签栏不生效，被「固定」的标签页不走这条路），拖完该标签页**仍留在原分组**。

（对齐达笔 chunk `mermaid-GHXKKRXX-BVo0TXde.js` @1173559：`!T && I.groupId != null && ($i.get(I.groupId) ?? 0) <= 1 ? Mn(k,"group",I.groupId) : Mn(k,"tab",I.id)`。）

---

## 五、下一链候选短清单（**本环在仓库/快照里当场核对过现状**，非照抄上一链）

| 候选 | 证据状态（本环实测） | 成本估计 | 是否推荐 |
|---|---|---|---|
| **C2** 拖拽「实时让位」预览 | **已取证**：达笔 chunk @1189738 / @1189771 给分组容器写内联 CSS 变量 `--group-preview-left` / `--group-preview-right`（px，由组内各标签的 `left/width` 实时算出），并按轴 `transform: translateX/Y(offset)`。**ecclaw 侧确认缺口**：`grep -rn "group-preview\|previewOffset" src/` = **0 命中**；`src/styles.css` 拖拽态只有 `.wb-tab.dragging { opacity: 0.5 }`，**无逐格 translate 让位** | **高**：需实时测矩形 + CSS 变量管道 + 单标签逐格 translate；断言难（需读 computed style / 位移矩阵） | **候选（需排期）**，下一链第一顺位但要预留整环 |
| **C8** `browser-cert-warning-*.js`（证书警告页） | **本环已展开一层**（上轮是 needs evidence）：快照 `browser-cert-warning-CWEeSF6X.js`（4,340 B）内含 `ERR_CERT_AUTHORITY_INVALID` 等 **6 条中文证书错误文案映射** + `--cw-*` 样式变量。**ecclaw 侧确认缺口**：`grep -rn "certificate-error\|CERT_\|certWarning\|certificate" electron/ src/` = **0 命中** ⇒ 目前只有 Electron 原生插页，无自定义警告页 | **中高**：需 app 级 `certificate-error` 处理 + 自绘插页 + 事件/护栏口径对齐 | **候选（需先补证据**：达笔该页服务的是宿主浏览器还是别的上下文；ecclaw 原生插页是否已覆盖同场景） |
| **C9** `browser-detached-*.js` / `browser-toolbar-*.js` | **本环已展开一层**（上轮是 needs evidence）：快照 `browser-detached-Bg-4f2HR.js`（2,111 B）导入 mermaid chunk / ToastHost / ipc-contract ⇒ 疑似**分离窗口**；`browser-toolbar-1Mkkxm0V.js`（780 B）是一个 `createRoot` 挂载 ⇒ **独立工具栏壳**。**ecclaw 侧确认缺口**：`electron/main/index.ts` 只有**一个** `new BrowserWindow`（:173），**无分离窗口 / 独立工具栏** | **高**：新窗口生命周期 + 新 IPC 通道（**会动契约 ⇒ 必跑全量 L1**） | **候选（低优先，需先做取证）**；若做，务必按「契约改动 ⇒ run184 全量对拍」执行 |
| **C1** 达笔明文密码页 | `browser-passwords-DInHm68y.js`（146,598 B）走 `window.__passwords` 预加载桥、**明文**回渲染层 | — | **不做（安全红线）**：明文过桥；ecclaw 亦无密码管理器后端 |
| **C4–C7** 分组面板 / 下载内容 / 历史记录 / 垂直标签栏 | 已由 phase142 / phase122 / phase121 / phase141 对齐（功能与断言均已入仓） | — | **不重做** |
| **C10** 清理数据对话框「已保存的密码」项 | ecclaw 无密码管理器 ⇒ **无后端不给控件**（[[ecclaw_settings_real_data_rules]]） | — | **不做（无后端）** |

**给下一链的短清单（按性价比）**：**C2**（缺口已实证、但整环成本高）→ **C8**（缺口已实证、需补一层证据）→ **C9**（需先取证，且会动契约）→ C1/C4–C7/C10 已裁决，不再探。

---

## 六、已知风险与限制

1. **C3 断言依赖「拖拽中的 class 形态」**（沿用 stage-2 §七 第 4 条）：新断言用「分组徽标带 `dragging` class」与「被拖标签带 `dragging` class」区分两条通道。**若后续给标签条加了新的 dragging 样式或改 class 名，`tools/suites/phase95-e2e.cjs` 的 C3 段断言需同步更新**（否则会假红）。
2. **成员计数排除 pinned**（ecclaw 侧口径，与达笔「含 pinned」有意不同）：若某组 = 1 个非固定成员 + 1 个固定页成员，拖**非固定**成员走整组通道，但落点提交里 `moveGroupTo` 的成员只含非固定成员 ⇒ **固定页不随之挪动**（沿用既有 `moveGroupTo` 的 pinned 语义，本链未改）。
3. **垂直标签栏不启用该入口**（对齐达笔 `!T`）：垂直态落点轴是 `y`，本链不碰垂直态整组落点语义。
4. **折叠组**：折叠时成员标签不渲染 ⇒ 无从拖起（既有行为）。
5. **`groups` 参数可选**：不传时纯函数只按归属判定；渲染侧传了 `groupsRef.current` ⇒ 组被删即 `null`。
6. **`browserTabOrder` 是全局 settings 键 ⇒ 跨实例竞争**（§2.2）：真实 profile 实例与隔离实例并发写会互相覆盖，可能让 phase149/144 的启动顺序还原断言偶发报红。**本环未加固**（产品码零改动），后续链如要根治，应考虑「按实例隔离顺序键」或「跑批错峰」。
7. **本环未跑全量 L1**（理由见 §三）；若任一后续环动了 `electron/**`，必须补 run184 逐套对拍。
8. **本环未做任何产品码/测试码改动**：门禁为「复跑 + 裁定」，不是「修绿」。

---

## 七、非技术语言简述（铁律 14）

**本阶段做完了什么**：我核对了这一轮改动有没有碰到程序对外公开的接口 —— 答案是没有，所以不必再花二十多分钟把全部一百来组老测试重跑一遍。随后把该跑的检查全跑了一遍：类型检查和打包都通过，单独写的判定小逻辑自测十三项全过，相关的五组界面测试重跑后也都通过；过程中出现过一次红，按规矩单独重跑了一遍确认是偶发抖动、不是这次改动带来的。顺带在代码仓库和参考程序快照里实地查了下一批可做的候选，把有据的排前面、没证据的标出来。

**下阶段要做什么**：最后一阶段是收尾：把这轮成果写进项目说明和任务台账，把接力台账标成完成，再留一份交接文档给下一次开工。收尾时不会改任何产品代码，也不会推送或发布。

---

## 八、本环留痕

- **台账**：两段式提交（闸门 `docs\relay\relay-ledger.ps1`，未手改台账）——
  ① `append_stage` id=3 status=in_progress（patch `docs\relay\p-n3-s3a.json`）⇒ `LEDGER_COMMITED` after=`E1FDF57345F2232E41984D1215ED492082643BEE5B3E2D043A9D3F9516FDF81F`；
  ② `stage_done=3` + `stage_fields` + `bump_current_stage` + `sessions_append` + `notes_append` + `ledger_docs_append`（patch `docs\relay\p-n3-s3b.json`）⇒ `LEDGER_COMMITED` after=`18D94696F89F826F28C3C5D975393E066CD9C655D4EC998DC49575880ED29D76`（`current_stage` 3→4，`stages` 3 全 done，`sessions` 2→3，`notes` 11→14）。
- **锁**：持有者 `88544396-364d-4f44-b79b-8722a3bfb189`（= `docs\relay\.relay.lock` 的 holder），期间已 `-Action renew` 续心跳；**未 release**（stage 4 收尾环由控制器执行时释放）。
- **git**：仅本地精确入库 `docs/relay/stage-3-c3-l1-diff.md` + `docs/relay.json`；**未** push / tag / stash / checkout / reset / clean；**未**提交 `docs\relay\p-*.json`、锁文件、`prompt-ecclaw-phase59-next.md`、`electron\shared\*`、`src\logo_ec.psd`。
- **写集自检**：本环只写了 `docs\relay\stage-3-c3-l1-diff.md`、`docs\relay\p-n3-s3{3a,3b}.json`、`docs\relay.json`（只经闸门）、`C:\Temp\ecclaw-verify\` 下的日志与自测产物；**未碰** `src\` / `tools\` / `electron\` / README.md / task.md / 上一链与本链既有产物。
