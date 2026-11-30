# Stage 1 · 取证与候选裁定（工作台标签排序线收官 · 2026-11-28）

> 链：`docs/relay.json`（status=running / current_stage=1 / max_stages=4）
> 计划：`docs/plan-relay-next2.md` Stage 1 · 上一链收官：`docs/relay/stage-3-closeout.md`
> 本环**产品码零改动**，只做达笔 asar 取证与候选裁定。

## 一、取证方法与可复现命令

探针源（2026-11-17 解包快照，仍在 `C:/Temp/ecclaw-verify/`）：

| 件 | 路径 | 用途 |
|---|---|---|
| 达笔渲染层 chunk | `C:/Temp/ecclaw-verify/asar/dist/renderer/assets/mermaid-GHXKKRXX-BVo0TXde.js`（1,230,842 B） | 标签条拖拽真身（phase114/120 起实证：达笔 UI 真身在渲染层 chunk，chunk 名与业务无关） |
| 达笔渲染层 CSS | `.../mermaid-GHXKKRXX-CuKaQx1s.css` | 拖拽态样式 |
| 达笔主进程 | `C:/Temp/ecclaw-verify/dabi-main.js`（约 3.9 MB） | TabStore / 会话持久化 |
| 达笔渲染入口 | `C:/Temp/ecclaw-verify/dabi-index.js` | panel session 恢复路径 |

探针脚本（本环新写，可重跑）：

- `C:/Temp/ecclaw-verify/probe-tab-order-1.cjs` → `probe-tab-order-1.txt`（`Us()` 定义/调用点）
- `C:/Temp/ecclaw-verify/probe-tab-order-2.cjs` → `probe-tab-order-2.txt`（拖拽起点 / 徽标 / 插入线候选词 / panel session）
- `C:/Temp/ecclaw-verify/probe-tab-order-3.cjs` → `probe-tab-order-3.txt`（持久化主进程侧 / CSS 拖拽规则）
- `C:/Temp/ecclaw-verify/probe-tab-order-4.cjs` → `probe-tab-order-4.txt`（session 序列化 / `ul()` / `drag-target` CSS）

## 二、三项铁证

### 2.1 整组拖拽的 UI 面 —— 拖「分组徽标」

原文（chunk @1173648）：

```js
function ul(k, I) { k.button !== 0 || !k.isPrimary || Mn(k, "group", I.id) }
```

- 分组徽标 = `<button data-group-chip={id} className="tab-group-chip">`，其 `onPointerDown: Ne => ul(Ne, k.group)`；
- `Mn(k, kind, targetId)` 是统一的指针拖拽启动器（另一路：标签体 `Mn(k,"tab",id)` / 固定页 `Mn(k,"pinned",id)`）；
- **横排布局下另有一条入口**：拖「某组成员标签」时，若该组只有 1 个成员
  （`!T && I.groupId != null && ($i.get(I.groupId) ?? 0) <= 1`）→ 也走 `Mn(k,"group", groupId)`，
  即单成员组拖成员标签 = 拖整组。

落点判定走 `Us()`（chunk @1175651 定义 / @1178055 调用）：

```js
function Us(k) {
  const I = k.top.findIndex(He => He.kind === "group" && He.id === k.id)
  const F = wm(k.top, I, k.deltaX)          // 顶层槽位里的目标下标
  const G = k.top.slice(); const [ie] = G.splice(I, 1); ie && G.splice(F, 0, ie)
  const he = G.findIndex(He => He.kind === "group" && He.id === k.id)
  const Ce = he + 1 < G.length ? G[he + 1] : null
  return Ce ? Ce.firstTabId : null          // after-anchor：落位后紧跟其后的槽位首标签
}
```

提交（chunk @1178376）：

```js
const Me = Us(G)
c.setState(Ne => {
  const Fe = Ne.tabs.filter(Ue => Ue.pinned)
  const ct = Ne.tabs.filter(Ue => !Ue.pinned && Ue.groupId === G.id)      // 本组成员整块
  const Be = Ne.tabs.filter(Ue => !Ue.pinned && Ue.groupId !== G.id)      // 其余（含别组整段）
  const je = Me == null ? Be.length : Be.findIndex(Ue => Ue.id === Me)
  const $e = je < 0 ? Be.length : je
  return { tabs: [...Fe, ...sT([...Be.slice(0, $e), ...ct, ...Be.slice($e)])] }
})
e().drag({ kind: "group", groupId: G.id, beforeId: Me, diagnostic: ... })
```

**结论**：达笔「拖分组徽标（或单成员组的成员标签）」= 整组挪位；落点是**顶层槽位**的 after-anchor
（`Us()` 返回下一槽位 `firstTabId`），不是逐标签中点法；pinned 页不参与；提交后仍过 `sT()` 保组内连续。

### 2.2 顺序是否跨重启持久化 —— 有，且顺序 = `tabs` 数组序

- 主进程 `TabStore` 持权威顺序：`order=[]`，`snapshot()` 按 `this.order` 发标签
  （dabi-main.js @2279088 / @2281758）；`enforceGroupContiguity(order, groupOf)` 收敛组内连续。
- 渲染侧恢复走 IPC 而非 localStorage：`Z.browser.getState("user")` →
  `{ tabs: {tabs, groups, activeTabId}, mode, alwaysOnTop, internalPageBases }` →
  `setState({tabs: v.tabs, groups: v.groups, activeTabId: v.activeTabId, ...})`
  （dabi-index.js @217418）。**旧记忆里「localStorage 存 panel session」在本 build 已不成立，按本条修正。**
- 主进程持久化（dabi-main.js @2426511 起）：
  - `SESSION_VERSION=2` / `MAX_PERSISTED_TABS=2000` / `MAX_SESSION_PAYLOAD_BYTES=32 MiB`；
  - 载荷 = `{version, tabs(数组序), groups, activeTabId, closedGroups?}`，`assertValidSession` 保持数组序；
  - 写入 = `prepareSessionPlain`（含 `normalizeSessionForWrite` / `fitSessionPayload`）→
    `safeStorage` 加密（可用时必须加密）→ `serializeSessionEnvelopeFromBlob`（信封含 `savedAt` + `contentDigest`）；
  - 落盘 = `writeDurableFile` + `fsync`，临时文件**回读校验**后才替换，并保留上一份（`.prev.tmp-<pid>-<epoch>`）；
    启动时 V2 不可读会**跳过保存**并保留原文件（日志前缀 `[browser-tabs]`）。

**结论**：达笔**持久化了标签顺序**（顺序即 `tabs` 数组序），且带完整性与防回退保护。
ecclaw 现状（phase148 §五.5）：顺序只活在主进程 `tabOrder` 内存 → **不跨重启** → 按计划「达笔有持久化才做」→ **本链要做**。

### 2.3 拖拽插入线预览 —— 达笔没有「插入线」，是实时让位预览

- 渲染层无插入线 DOM/CSS：全量词表 `insert-line` / `drop-line` / `drop-indicator` /
  `dropLine` / `dropIndicator` 在本 chunk **0 命中**；唯一 `insert-line` 命中是**书签栏** `bm-bar-insert-line`。
- 实际预览机制（chunk @1178655 `tn = useMemo(...)`）：
  - 单标签拖动：按落点 `en.targetIndex` 给**受影响标签**逐个算 translate 偏移
    （`t{id}` ±`宽度+间距`；组段 `g{id}` / 折叠组 `c{id}` 也一并让位）→ 视觉上「让出一个槽位」；
  - 整组拖动：`--group-preview-left` / `--group-preview-right` CSS 变量驱动 `.tab-group`
    的 `:before` 底色与 `:after` 2px 指示条，`.tab-group.drag-target` 高亮。
- **修正**：phase148 §六「达笔渲染层有插入线」不准确 —— 是**实时让位 + 目标高亮**，不是插入线。

**结论**：字面「插入线」**不做**（不存在可对齐对象）；实时让位预览列为下一链候选（成本高、断言难，本链不做）。

## 三、三项裁定

| # | 取证项 | 裁定 | 依据 / 理由 |
|---|---|---|---|
| D1 | 整组拖拽 UI 面 | **做**（本链 Stage 2） | 达笔体：拖徽标 / 单成员组成员；落点 = 顶层槽位 after-anchor（`Us()`）；ecclaw 纯函数 `moveGroupInOrder` 已就位（phase148） |
| D2 | 顺序跨重启持久化 | **做**（本链 Stage 2） | 达笔持久化完整会话，顺序 = `tabs` 数组序；ecclaw 顺序只在主进程内存 → 计划条件「达笔有 → 做」成立 |
| D3 | 拖拽插入线预览 | **不做**（本链） | 达笔无插入线；让位预览成本高、收益低于 D1/D2，留作下一链候选 |

## 四、本链 Stage 2 的确切范围（只做 D1 + D2）

### D1 整组拖拽（第四条独立通道）

- 渲染侧：`src/views/Workbench.tsx` 的分组徽标（`wb-group-chip`）加 `onPointerDown` → 复用现有
  pointer 基建（4px 阈值 / `dragRef` / `dragSuppressRef` / `.wb-tabs { user-select: none }`），
  **不与前三条落点通道复用**（入组 / 同桶排序 / 空白移出），否则「拖徽标」会被误判成「入组」；
- 落点：顶层分段序列里的 after-anchor（`OrderRect` 复用，按**组块矩形** = 徽标 + 成员包围盒）；
  纯函数在 `src/lib/tab-groups.ts`：新增 `resolveGroupDrop` 一类纯函数，最终调已就位的 `moveGroupInOrder`；
- 提交：一次 IPC `host.reorderTabs(next)`（**契约不变**，phase148 已存在）；
- 对齐细节：pinned 不参与；折叠组的成员不渲染但组块仍可拖；拖后组内连续由 `buildSegments` 保证。

### D2 顺序跨重启持久化（零 IPC 改动）

- 落点：**渲染侧** settings 顶层扁平键 `browserTabOrder`（同 phase144 `browserTabGroups` 口径，
  主进程 `ecclaw-settings.json`）；
- 键：**不能用 tabId**（主进程 `tabSeq` 重启后重排）→ `partition + '\0' + url`；
  同一键多开按出现顺序配对；还原 = 标签加载完成后按存序算扁平序 → 一次 `api.host.reorderTabs(next)`；
- 写回时机沿用 phase144 的「运行时状态变化 → 存盘」口径；坏数据 fail-closed（不排序，不阻塞启动）；
- **不新增 IPC、不改 `electron/shared/types.ts`** → 不触发全量 L1（Stage 3 沿用 run183 = 3076/0/3 基线并写明理由）。

### 写集（Stage 2 唯一允许改动）

| # | 文件 | 性质 |
|---|---|---|
| 1 | `src/lib/tab-groups.ts` | 纯函数（组块落点 / 顺序序列化/解析） |
| 2 | `src/views/Workbench.tsx` | 徽标拖拽通道 + `browserTabOrder` 读写 |
| 3 | `tools/suites/phase95-e2e.cjs` | 新增断言**并入**（整组拖拽 + 顺序跨重启），不新建套件 |
| 4 | 文档 | 本文件 / `docs/relay/stage-2-group-drag-order.md` / README §5.x / task.md / handoff / prompt |

**不改**：`electron/shared/types.ts`、`electron/preload/index.ts`、`electron/main/host-service.ts`、
`electron/main/index.ts`、`electron/main/browser-host.ts`（若落码时判定必须改主进程 → 视为契约变更，Stage 3 必须跑 L1 并说明）。

## 五、风险与坑

1. **徽标既是点击入口又是拖拽把手**：面板打开（`click`）必须与拖拽互斥 → 4px 阈值 + `dragSuppressRef` 抑制 click。
2. **折叠组的组块几何**：折叠时不渲染组内标签 → 组块矩形只能取徽标矩形（可用 area）；还原/断言时先展开。
3. **`overflow-x: auto`**：标签条末尾标签可能在视口外 → e2e 先滚到最右（phase148 已踩）。
4. **多开同 URL**：`partition + '\0' + url` 键会重复 → 按出现顺序配对（phase144 `restoreGroupAssignment` 同口径）。
5. **多源顺序**：主进程 `tabOrder` 是权威；渲染侧只算目标序并提交，持久化存的是**已提交序**，不得在校验失败时回写。
6. **不要用 localStorage**：达笔本 build 走主进程 IPC（旧记忆条目已修正）；ecclaw 同理走 settings 落盘。

## 六、本环门禁证据

- 产品码零改动（本环只新增/覆写 `docs/` 与本文件）；
- `pnpm typecheck` / `pnpm build`：见对话回执与 `C:/Temp/ecclaw-verify/stage1-typecheck.log` / `stage1-build.log`。

---

<!-- 归档：上一链（phase148 标签拖拽排序）的 stage-1 范围盘点原文保留如下，勿与新链内容混淆 -->

# Stage 1 · 范围盘点（第一百四十八阶段 · 工作台「标签拖拽排序」）

> 台账 artifact（`docs/relay.json` → `ledger_docs[0]`）· 详细证据见 `docs/relay/stage-1-tab-drag-sort.md`
> 计划来源：`docs/plan-relay-next.md` Stage 1 · 铁证：`docs/relay/stage-3-l1-diff.md` §三/§四

## 一、这一阶段要解决什么

工作台标签条**只能改分组、不能改顺序**（第一百四十三阶段只做了「落哪个组」）。
本阶段补上**排序**：落点在「同组标签 / 同为未分组的标签」上 → 改顺序；其余落点语义不变。

## 二、写集（唯一允许改动的文件）

| # | 文件 | 改动性质 |
|---|---|---|
| 1 | `src/lib/tab-groups.ts` | 新增纯函数（`resolveOrderDrop` / `moveTabInOrder` / `moveGroupInOrder` / `reorderWithinBucket` + `OrderRect` 扩字段） |
| 2 | `electron/main/browser-host.ts` | 新增 `tabOrder` 状态 + `reorderTabs()`；`tabs()` 改按 `tabOrder` 排序（空序 = 原 tabId 升序） |
| 3 | `electron/shared/types.ts` | `host` 块加 `reorderTabs`（**IPC 契约变更**） |
| 4 | `electron/preload/index.ts` | 暴露 `reorderTabs` |
| 5 | `electron/main/host-service.ts` | 加 `hostReorderTabs` |
| 6 | `electron/main/index.ts` | 加 `ipcMain.handle('host:tabs-reorder', ...)` |
| 7 | `src/views/Workbench.tsx` | 渲染侧落点三路（新增排序一路）+ `collectOrderRects` / `tabIdAtPoint` / `reorderTab` |
| 8 | `tools/suites/phase95-e2e.cjs` | 新增 8 条排序断言（**并入已有套件，不新建套件文件**） |
| 9 | 文档 | `README.md` §5.153 / `task.md` 阶段节 + 状态段 / 本链两件交接件 / `docs/relay/stage-1-tab-drag-sort.md` |

**零新增依赖**；**不动** `browserTabGroups` 键；**不跑** 真站套件 `phase3s` / `phase3q`。

## 三、验收判据

| # | 判据 | 证据装置 |
|---|---|---|
| A1 | `pnpm typecheck` 退出 0 | 主检出实跑 |
| A2 | `pnpm build` 退出 0 | 主检出实跑（产物 `out/`） |
| A3 | 纯函数自测全绿 | `C:/Temp/ecclaw-verify/phase148-selftest.cjs`（16 条） |
| A4 | `phase95-e2e` 全绿且新增排序断言真跑 | `C:/Temp/ecclaw-verify/gui-phase95-e2e.log` |
| A5 | **全量 L1 run182** 与基线 run181（3065 PASS / 4 FAIL / 2 SKIP / 107 套）逐套对拍，**零新红** | `C:/Temp/ecclaw-verify/run182-full.log` + `gui-*.log` |
| A6 | 台账回写只经 `docs/relay/relay-ledger.ps1`（CAS + 只追加） | `LEDGER_COMMITED` 回显 |

## 四、跑前先查的坑（已处置）

- 标签条 `overflow-x: auto` → 末尾标签被裁 → e2e 先把标签条滚到最右再取坐标；
- 窄标签中心可能是关闭按钮 `.wb-tab-x` → 取点显式跳过；
- 落点判定必须**先判同桶**，否则被第一百四十三阶段的 `zone:'self'` 吞掉。

## 五、本阶段产出（交接给下一环）

- `docs/relay/stage-1-tab-drag-sort.md` —— 详细证据 + 语义口径 + 踩坑 + 边界；
- `docs/relay/stage-1-inventory.md` —— 本文件（范围盘点 / 写集 / 验收判据）；
- `handoff-ecclaw-phase148-final-2026-11-27.md` —— 交接；
- `prompt-ecclaw-phase149-next.md` —— 下一环指针；
- README §5.153 / task.md 阶段节 + 状态段。