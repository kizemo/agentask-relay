# Stage 3 · 验证与门禁（工作台标签排序线收官 · 2026-11-28）

> 链：`docs/relay.json`（status=running / current_stage=3 / max_stages=4）
> 计划：`docs/plan-relay-next2.md` Stage 3 · 本环：**relay-03of04**
> 上环：`handoff-relay-stage2-tab-order-2026-11-28.md` · 实施证据：`docs/relay/stage-2-implementation.md`
> 本环只做验证与门禁：**产品码零改动**，只新增本文件 + 台账回写。

## 一、契约未变复核（本环独立复核，不采信上环自述）

```text
$ git status --short -- electron src
 M src/lib/tab-groups.ts
 M src/views/Workbench.tsx
?? electron/shared/clear-data.js
?? electron/shared/types.js
?? src/logo_ec.psd

$ git diff --stat -- electron src
 src/lib/tab-groups.ts   | 105 +++++++++++++++
 src/views/Workbench.tsx | 222 +++++++++++++++++++++++++++++++++++-
 2 files changed, 326 insertions(+), 1 deletion(-)
```

**结论：IPC 契约未改（PASS）。**

- `electron/` 下**零已跟踪文件改动**；三个 `??` 是**历史遗留未跟踪文件**，且都在
  `docs/RELAY-ADAPTATION.md` §3 禁止触碰清单里（`electron/shared/clear-data.js` /
  `electron/shared/types.js` / `src/logo_ec.psd`），**不属于本链写集**，未动。
- 本链实际改动 = `src/lib/tab-groups.ts` + `src/views/Workbench.tsx`（+ stage 2 已并入的
  `tools/suites/phase95-e2e.cjs`）。全部在**渲染侧 / 纯函数**，无 IPC 通道、无主进程契约改动。

## 二、门禁证据表（逐项）

| # | 门禁 | 结果 | 证据（`C:/Temp/ecclaw-verify/`） | 本环复核 |
|---|---|---|---|---|
| G1 | 契约扫描 | **PASS** | 本文 §一 命令原文 | 亲自执行 |
| G2 | `pnpm typecheck` | **PASS**（退出 0，无 TS 报错） | `stage2-typecheck.log`（19:37:43） | 读日志 |
| G3 | `pnpm build` | **PASS**（3 段构建全绿，产物 `out/`） | `stage2-build.log`（19:37:48） | 读日志 |
| G4 | 纯函数自测 | **PASS 15 / FAIL 0** | `phase149-selftest.cjs` | **亲自重编译重跑**：`npx tsc src/lib/tab-groups.ts --outDir C:/Temp/ecclaw-verify/tg149v ...` → `node phase149-selftest.cjs` → `PASS=15 FAIL=0` |
| G5 | `phase95-e2e` | **370 PASS / 0 FAIL / 1 SKIP** | `gui-phase95-e2e-r3.log`（19:51:57） | 读产物行 |
| G6 | `phase96-e2e` | **59 PASS / 0 FAIL / 2 SKIP** | `gui-phase96-e2e.log`（19:53:56） | 读产物行 |
| G7 | `phase97-e2e` | **33 PASS / 0 FAIL** | `gui-phase97-e2e.log`（19:56:06） | 读产物行 |
| G8 | `phase98-e2e` | **25 PASS / 0 FAIL** | `gui-phase98-e2e.log`（19:56:34） | 读产物行 |
| G9 | `phase81-e2e` | **28 PASS / 0 FAIL** | `gui-phase81-e2e.log`（19:57:14） | 读产物行 |
| G10 | 全量 L1（107 套） | **不要求（见 §三）** | 基线 `run183-full.log`（2026-11-27 23:43） | — |

SKIP 明细（不计回归）：phase95 = 1（OS 级/环境相关），phase96 = 2（既有口径）。
G5–G9 五份日志均为 **2026-11-28 19:51–19:57**，与 stage 2 改动同批，非陈旧绿。

## 三、L1 决策（逐字理由）

> **IPC 契约未变**：`git status --short -- electron src` 显示 `electron/` 下零已跟踪文件改动；
> 仅 `src/lib/tab-groups.ts` 与 `src/views/Workbench.tsx` 被修改（外加 `tools/suites/phase95-e2e.cjs`）。
> 按 `docs/plan-relay-next2.md` Stage 3 与 Stage 2 门禁（「若改了 IPC 契约 ⇒ 必须跑全量 L1（run184）」），
> 契约未变 ⇒ **不跑全量 107 套 L1（run184）**；沿用基线 **run183 = 3076 PASS / 0 FAIL / 3 SKIP**，
> 理由按计划要求写死于此。

补充口径：基线 `run183-full.log` 末行 `=== ALL: 3076 PASS / 0 FAIL / 3 SKIP（0 个套件有红）===`；
套件表里 `two-stage-e2e` / `whitelist-e2e` 的 `PASS=0` 是既有「自包含套件未起」现象，**未被计红**，
与 run182 对拍口径一致（上一链已确认零新红），本环不改基线。

## 四、下一链候选再评估（达笔对齐剩余缺口）

探针源：`C:/Temp/ecclaw-verify/asar/dist/renderer/assets/`（达笔渲染层 chunk，2026-11-17 快照，
165 个 asset，其中 `browser-*` 21 个）。**达笔 chunk 名与业务无关**（phase114/120 铁律：真身在渲染层 chunk）。

| # | 候选 | 铁证 / 状态 | 裁定 |
|---|---|---|---|
| C1 | 达笔 `browser-passwords-*.js`（密码页/保存密码） | **安全红线**：chunk 走 `window.__passwords` 预加载桥，`reveal(id)` 直接返回 `{id, password}` **明文**给渲染层（`browser-passwords-DInHm68y.js`：`window.__passwords` / `reveal` / `{id:s,password:i.password}`）；chunk 内 `localStorage` / `indexedDB` / `sessionStorage` / `savePassword` **均 0 命中** → 明文经桥直出。ecclaw 无密码管理器后端。 | **不做（security red line）** |
| C2 | 拖拽「实时让位」预览（单标签逐格 translate + 整组 `--group-preview-left/right`） | 已取证：stage-1 §2.3（chunk `mermaid-GHXKKRXX-BVo0TXde.js` @1178655 `tn = useMemo`）。成本高、断言难，stage 1 判定留作候选。 | **候选（成本高，下一链可选）** |
| C3 | 单成员组「拖成员标签 = 拖整组」第二入口 | 已取证：stage-1 §2.1（`!T && groupId != null && ($i.get(groupId) ?? 0) <= 1` → `Mn(k,"group",groupId)`）。stage 2 只做了**徽标入口**，成员入口未做（stage-2 §四 已如实记）。 | **候选（增量小：`onTabPointerDown` 加分支）** |
| C4 | `browser-group-panel-*.js`（标签分组） | 已由 **phase142** 对齐（分组徽标/面板/9 色/折叠/整组关闭）。 | **已对齐，不重做** |
| C5 | `browser-downloads-*.js`（下载内容页） | 已由 **phase122** 对齐。 | **已对齐，不重做** |
| C6 | `browser-history-*.js`（历史记录页） | 已由 **phase121** 对齐。 | **已对齐，不重做** |
| C7 | 垂直标签栏 | 已由 **phase141** 对齐。 | **已对齐，不重做** |
| C8 | `browser-cert-warning-*.js`（证书警告） | chunk 4,340 B，仅探到 `window.__certWarning` 桥；**ecclaw 侧现状未取证**，本环未展开。 | **needs evidence** |
| C9 | `browser-detached-*.js` / `browser-toolbar-*.js` | 2,111 B / 780 B；单轮关键词扫描无命中，语义未定（疑似分离窗口 / 工具栏）。 | **needs evidence** |
| C10 | 清理数据对话框「已保存的密码」项 | ecclaw 无密码管理器 → 无后端不给控件（[[ecclaw_settings_real_data_rules]]）。 | **不做（无后端）** |

**给下一链的短清单（按性价比）**：C3（小增量，直接补 stage 2 缺口）→ C2（成本高，需排期）→
C8/C9 先取证再定。C1/C4–C7/C10 已裁决，不再探。

额度口径：本环遵守「短而有据」——未为凑数展开 C8/C9 的深挖，明确标 `needs evidence`，
不把未核实项写成结论。

## 五、本环产物与未做

- 新增：本文件。
- 台账：只经 `docs/relay/relay-ledger.ps1` 回写 `stage_done=3` + `bump_current_stage`（见回执）。
- **未跑**：全量 L1 run184（理由见 §三）；**未改**任何产品码 / 套件 / 契约。
- 禁止事项遵守：无 git commit/push/tag/stash/checkout/reset；无删除。

---

<!-- 归档：上一链（phase145 chain，2026-11-27）的 stage-3-l1-diff 原文保留如下，勿与当前链混淆 -->

# 接力 Stage 3（新一轮 · 2026-11-27）：L1 全量对拍 run181 + 达笔拖拽排序候选评估

> 阶段：**第一百四十五阶段**（L1 全量对拍 + 候选评估）
> 会话：桌面端 `phase146`（接力链 stage 3，session `48536794-d96a-41f2-a800-36a133470a7f`）
> 上一环基线：stage 2 收官（`docs/relay/stage-2-group-persist.md` / `handoff-ecclaw-phase144-final-2026-11-27.md`）
> 基线 commit：`c0b2e79`（docs(relay): stage3 已起）｜基线 L1：**run180 = 3002 PASS / 4 FAIL / 3 SKIP**（107 套）

## 一、本轮范围（stage 3 = 两件事）

1. **L1 全量对拍 run181** —— 对拍对象 = phase143（拖拽入组）+ phase144（分组跨重启持久化）**交付态**，
   基线 run180 = 3002 PASS / 4 FAIL / 3 SKIP。
2. **达笔拖拽排序候选评估** —— 达笔渲染层 `gs()` / `sT(e)` / `Us(k)` 同族：
   标签排序 / 整组拖动 / 组内插入位置（phase144 有意未做）。**本轮只探针取证 + 立项结论，不落码**（理由见 §四·4）。

## 二、L1 全量对拍 run181

### 2.1 跑批环境（三个前置全绿才开跑）

| 前置 | 实测 |
|---|---|
| fixture-writer / fixture-server（8897 / 8898） | **均在 LISTENING**（PID 10404 / 335696）→ 不缺 mock |
| 同名跑批器 `C:/Temp/ecclaw-verify/gui-runner.lock` | **不存在** → 无第二个 runner（并发跑批会互杀 REAL 实例 → 整族假红） |
| 执行位置 | **主检出** `F:\soft\00selfmade\ecclaw`（worktree 只读；改动必须落主仓） |
| 命令 | `pnpm build`（rc=0）→ `ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs` |
| 产物 | `C:/Temp/ecclaw-verify/run181-build.log`、`C:/Temp/ecclaw-verify/run181-full.log` |

### 2.2 计数对拍

| 项 | run180（基线） | run181（本环） | 差 |
|---|---|---|---|
| 套件数 | 107 | 107 | 0 |
| **PASS** | 3002 | **3065** | **+63** |
| **FAIL** | 4 | **4** | **0** |
| **SKIP** | 3 | **2** | **-1** |
| 有红套件 | 3（phase89 / phase3r / phase4s） | 3（同 3 个） | **0** |

逐套差分（107 套逐条比对，只有 2 套不同，其余 105 套**逐套完全一致**）：

| 套件 | run180 | run181 | 差 | 归因 |
|---|---|---|---|---|
| `phase95-e2e` | 288 PASS / 0 FAIL / 1 SKIP | 350 PASS / 0 FAIL / 1 SKIP | **+62 PASS** | phase141 垂直标签栏 / phase142 标签分组 / phase143 拖拽入组 / phase144 分组持久化 的新增断言（全部并入 phase95，**未新建套件文件**） |
| `phase96-e2e` | 59 PASS / 0 FAIL / **2 SKIP** | 60 PASS / 0 FAIL / **1 SKIP** | **+1 PASS / -1 SKIP** | 一条原本 SKIP 的断言本轮跑通 |
| 其余 105 套 | — | — | **0** | 零回归 |

合计校验：3002 + 62 + 1 = **3065** ✓；SKIP 3 - 1 = **2** ✓

### 2.3 红套件定性

| 套件 | run180 | run181 | 失败断言数 | 定性 |
|---|---|---|---|---|
| `phase89-e2e` | 19 PASS / 1 FAIL | 19 PASS / 1 FAIL | 1 | **既有长期红**（断言过期），非本环回归 |
| `phase3r-e2e` | 29 PASS / 2 FAIL | 29 PASS / 2 FAIL | 2 | 同上 |
| `phase4s-e2e` | 37 PASS / 1 FAIL | 37 PASS / 1 FAIL | 1 | 同上 |

失败断言逐条比对（run180 vs run181，共 4 条，**断言文本全部同名**）：

- `B3 kinds=[observe,approval] = 两类之和`、`C3 summary 不带 kinds 时按全量聚合` —— 断言文本逐字相同，
  只有**事件计数随会话时长漂移**（单类之和 3549 → 3577；observe/approval/page 4157/1549/2349 → 4196/1577/2379）
  → 与本环改动无关（phase143/144 只碰工作台标签条与分组持久化，不碰事件汇总）。
- 其余 2 条（phase89 / phase4s 各 1 条）同样逐字一致。

→ **结论：4 个红全部是既有的长期红（断言过期），本环零新红、零回归。**
按铁律「只改断言不回退产品」——本轮**不动**这些断言：它们是跨阶段历史问题，应在专门的断言刷新轮统一处理；
混进本环对拍会让「本环是否引入回归」这条判据失去可比性。

## 三、达笔拖拽排序候选：探针铁证

> 探针源：`C:/Temp/ecclaw-verify/asar/dist/renderer/assets/mermaid-GHXKKRXX-BVo0TXde.js`（len 1200790）
> —— **达笔工作台真身在渲染层 chunk**（不是 `browser-*`）。

### 3.1 `gs(k)` —— 落点判定（返回 `{beforeId, groupId, targetIndex}`）

- `I = k.tabs.findIndex(id === k.id)`；`F = wm(k.tabs, I, k.deltaX)`（按横向位移算目标下标）。
- **垂直命中组内**：垂直布局 `T` 且自己所在分组段 `ie` 的横向区间覆盖拖拽中心 `he`（容差常量 `rT`）→
  `Ce = true`，`F` 被夹到本组下标区间 `[je[0], je[je.length-1]]`。
- **`beforeId` 口径（本轮最关键的一条）**：
  `He` = 去掉自己后的 id 列表 → `He.splice(F, 0, k.id)` → `Me = He.indexOf(k.id)` →
  `Ne = Me + 1 < len ? He[Me+1] : null` → **`beforeId` = 落位后紧跟在自己后面的那个标签 id**
  （**after-anchor 插入点语义**，不是"插到谁前面"）。
- `Ce` 为真 → 返回 `{beforeId: Ne, groupId: G（本组不变）, targetIndex: F}`。
- 否则：先遍历 `k.tabs` 算每组 `[l, r]` 横向包围区间（跳过自己与未分组），再遍历 `k.top`
  （顶层槽位：未分组标签 `kind:'tab'`、分组段 `kind:'group'` 带 `firstTabId`）：
  - 落在**空组**区间 → `{beforeId: je.firstTabId, groupId: je.id}`
  - 落在某组区间 → `ct` = 该组 id
- 最终返回 `{beforeId: Ne, groupId: ct, targetIndex: F}`（`ct` 可为 `null` = 未分组）。

### 3.2 `sT(e)` —— 组内连续重排

遍历标签序：未分组（`groupId == null`）直接 push；遇到某组**首个**标签 → 把**该组全部成员**按原序整体 push
→ **保证组内连续**（达笔的分组是一段连续的顶格位，不是散落的成员集合）。

### 3.3 `Us(k)` —— 整组拖动

在顶层槽位数组 `k.top` 里把 `kind == 'group' && id === k.id` 的**整段**挪到新下标，
返回其后一段的 `firstTabId` 作 `beforeId`（同样是 after-anchor 语义）。

### 3.4 提交语义（渲染层 chunk 提交段）

- `kind === 'tab'`：`const { beforeId, groupId } = gs(G)` →
  状态更新 = `[...pinned, ...sT(非 pinned 非自己数组.splice(beforeId 下标, 0, { ...tab, groupId }))]` →
  `e().drag({ kind:'tab', tabId, beforeId, groupId, diagnostic })`。
- `kind === 'group'`：`const beforeId = Us(G)` → `[...pinned, ...sT([...Be.slice(0, $e), ...ct(本组成员), ...])]`。
- 顶层槽位构建：未 pinned 的标签 → `{kind:'tab', id, left, width, firstTabId:id}`；
  `classList.contains('tab-group')` 的 → `{kind:'group', id: groupId, left, width, firstTabId, paddingLeft}`。

### 3.5 ecclaw 现状差距（决定实施形态）

| 事项 | ecclaw 现状 | 差距 |
|---|---|---|
| 标签顺序 | **主进程** `electron/main/browser-host.ts` `tabs()` → `out.sort((a,b) => a.tabId - b.tabId)`（= 打开顺序，phase110 定的稳定序） | 主进程**没有 order 数组** → 真排序**必须**主进程持顺序状态 + 新 IPC（契约变更 → 触发全量 L1） |
| 分组归属 | **渲染侧** `src/views/Workbench.tsx` `useState`（phase144 落 settings 顶层键 `browserTabGroups`） | 顺序（主进程）与分组（渲染侧）**双源** → 落码前必须定谁是权威 |
| 拖拽基建 | phase143 已有 pointer 拖拽（`collectDropZones` / `resolveDrop` / 4px 阈值 / `draggable={false}`） | 落点判定**只有「落哪个组」语义，没有 beforeId 概念** |

## 四、落地方案（下一环实施计划，本轮只定方案）

### 4.1 纯函数（放 `src/lib/tab-groups.ts`，可 node 秒级自测）

- `resolveOrderDrop(rects, x)` —— 拖拽落点 → `beforeId`（after-anchor 语义；对齐 `gs()` 的 `Ne` 口径）。
- `moveTabInOrder(order, tabId, beforeId)` —— 扁平序里把 tabId 挪到 beforeId 之前（`beforeId = null` → 末尾）。
- `moveGroupInOrder(order, members, beforeId)` —— 整组挪位（成员整块搬，对齐 `Us()`）。

### 4.2 主进程 + IPC（**契约变更 → 下一环必须再跑一次全量 L1（run182）**）

- `electron/main/browser-host.ts`：新增 `tabOrder: number[]`（createTab 追加、destroyTab 摘除），
  `tabs()` 改按 `tabOrder` 排序（**默认空序 = 现状 tabId 升序 → 老断言全绿**）；
  新增 `reorderTabs(order: number[])`（校验 id 存在 → 写序 → `emitTabs()`）。
- `electron/shared/types.ts`：`host` 块加 `reorderTabs(order: number[]): Promise<HostTabInfo[]>`。
- `electron/preload/index.ts`：暴露 `reorderTabs`。
- `electron/main/index.ts`：`ipcMain.handle('host:tabs-reorder', ...)`。

### 4.3 渲染侧

- `src/views/Workbench.tsx`：复用 phase143 的 pointer 基建，落点分三路
  （**落徽标 = 入组**（保持 phase143 语义）／**落他组标签 = 入组**（保持 phase143 语义）／**落同组标签 = 排序**）；
  提交 = 渲染侧算出目标扁平序 → 一次 IPC 交主进程 → 主进程 `emitTabs()` → 标签条重排。
- 组内连续由 `buildSegments` 现有能力兜住（phase142 起「强制组内连续」）。

### 4.4 为什么本轮不落码（决策记录）

1. **对拍口径**：run181 必须与基线 3002/4/3 严格可比 → 对拍对象锁定为 phase143+144 交付态。
   同环落码排序会改 IPC 契约 → 对拍对象变成 phase145 → run181 失去可比性，得再补一次 run182；
   **拆成两环**才能得到「排序前 / 排序后」两次可比的全量数字。
2. **改动面**：排序要动主进程顺序状态 + preload + shared/types + 渲染侧拖拽落点，
   而标签条是断言最密的地方（phase95-e2e ⑫ 段 phase110 顺序稳定 7 条、phase120 / phase142 逐字断言）——
   一次落码 + 一次全量对拍在同环内做完，回归定位会被自己引入的改动污染。
3. **立项结论**：候选**成立**（铁证齐：`gs()` / `sT()` / `Us()` 三段语义全部落到具体函数与常量）→
   **下一环（stage 4 收尾后的新链 stage 1 / phase146+）实施**。

## 五、门禁

- `pnpm build` → **退出 0**（跑批前置，主检出实跑）。
- **全量 L1 run181 = 3065 PASS / 4 FAIL / 2 SKIP（107 套）** → 与基线 run180 3002/4/3 对拍：
  **零新红、零回归**；4 条失败断言逐条比对与基线同名（断言过期）。
- **产品代码零改动**（`src\` / `electron\` / `tools\` 全未动）→ `pnpm typecheck` 沿用 phase144 证据（退出 0）；
  IPC 契约未变。
- 本环无新增纯函数（候选未落码）→ 无新增自测产物。

## 六、下一环

- 台账：stage 3 → `stage_done`（`docs\relay\relay-ledger.ps1` 两段式写回，`current_stage` 3 → 4）。
- 下一环（stage 4）= 收尾交接：汇总本链四阶段证据 → 交接两件套 → 台账 `status=done`。
- **下一链 stage 1 = 拖拽排序实施**（§四 方案已就绪；实施后必须跑全量 L1 run182 与 run181 对拍）。
