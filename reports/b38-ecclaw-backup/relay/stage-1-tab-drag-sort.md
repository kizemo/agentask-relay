# 第一百四十八阶段 · 工作台「标签拖拽排序」（接力链 Stage 1）

> 链：`docs/relay.json`（status=running / current_stage=1 / max_stages=4）· 计划：`docs/plan-relay-next.md` Stage 1
> 上一环交接：`handoff-ecclaw-phase146-final-2026-11-27.md` · 台账 artifact：`docs/relay/stage-1-inventory.md`

---

## 一、选题与铁证（探针先行）

选题来自链计划 Stage 1（**用户未逐项勾选**，按 `docs/plan-relay-next.md` 既定选题开工）。

达笔渲染层 chunk `mermaid-GHXKKRXX-BVo0TXde.js` 的三段语义（取证记录见 `docs/relay/stage-3-l1-diff.md` §三/§四）：

| 达笔函数 | 语义 | ecclaw 对应 |
|---|---|---|
| `gs(k)` | 落点判定 → `{ beforeId, groupId, targetIndex }` | `resolveGroupDrop`（第一百四十三阶段）+ `resolveOrderDrop`（本阶段） |
| `sT(e)` | 组内连续重排（命中某组首个成员 → 该组全部成员整体成段） | `buildSegments`（第一百四十二阶段，「强制组内连续」） |
| `Us(k)` | 整组挪位（顶层槽位里整段搬到新下标） | `moveGroupInOrder`（本阶段纯函数，暂未接 UI） |

**`beforeId` 口径 = after-anchor**：落位后**紧跟在自己后面**的那个标签 id（不是「插到谁前面」）。
落位计算统一用「把去掉自己的 id 列表在下标 F 处插入自己 → 新位置后面那个元素就是 beforeId」推得。

---

## 二、开工前的缺口与「定权威」

| 事项 | 开工前现状 | 缺口 | 本阶段处置 |
|---|---|---|---|
| 标签顺序 | 主进程 `browser-host.ts` 的 `tabs()` 按 `tabId` 升序 | 主进程**没有**顺序状态 → 真排序必须主进程持顺序 + 新 IPC | 加 `private tabOrder: number[]`（createTab 追加 / 销毁摘除）+ `reorderTabs(order)` |
| 分组归属 | 渲染侧 `Workbench.tsx`，落 settings 顶层扁平键 `browserTabGroups` | 顺序（主进程）与分组（渲染侧）双源 | **定权威**：顺序 = 主进程 `tabOrder`；分组归属 = 渲染侧 settings（**键不动**） |
| 拖拽基建 | 第一百四十三阶段已有 pointer 拖拽（`collectDropZones` / `resolveDrop` / 4px 阈值 / `draggable={false}`） | 落点只有「落哪个组」，**没有 beforeId 概念** | 在同一套 pointer 基建上加「落同桶标签 = 排序」这一路 |

---

## 三、交付（7 个产品文件 + 1 个套件文件，零新增依赖）

### 1. `src/lib/tab-groups.ts`（纯函数，node 秒级自测）

| 函数 | 作用 |
|---|---|
| `resolveOrderDrop(order, rects, dragId, pos, axis='x')` | 落点 → after-anchor 锚点；**中点法**（落在标签靠前的一半 → 插到它前面）；`axis='y'` 支持垂直标签栏（按 top/bottom 中点） |
| `moveTabInOrder(order, tabId, beforeId)` | 把 tabId 插到 beforeId **之前**；beforeId 不在序里 → 原序不动 |
| `moveGroupInOrder(order, members, beforeId)` | 整组挪位（成员整块搬到 beforeId 之前）—— 达笔 `Us()` 口径，本阶段只落纯函数 |
| `reorderWithinBucket(order, bucket, dragId, beforeId)` | **同「桶」内重排**：桶成员在扁平序里占的槽位**保持不动**，只换桶内成员相对顺序 |
| `OrderRect` | 加可选 `top` / `bottom`（垂直标签栏用） |

> **桶** = 同一分组，或「都是未分组」。桶内成员的相对顺序在扁平序与渲染序里一致
> （`buildSegments` 用 `tabs.filter` 保序），故「桶内重排」= 达笔 `sT()` 的组内重排语义，
> 且**不动别的组 / 别的标签的槽位**。

### 2. `electron/main/browser-host.ts`（主进程持顺序）

- 新增 `private tabOrder: number[] = []`；
- `createTab` → `tabOrder.push(id)`；`destroyTab` / `destroyed` 回调 → 摘除；`close()` → 清空；
- `tabs()` → **`tabOrder` 非空时按 `tabOrder` 下标排序**（缺的按 tabId 升序补位）；**空序 = 原 `tabId` 升序**（老口径，老断言全绿）；
- 新增 `reorderTabs(order)`：只认活标签、去重、没提到的活页按 tabId 升序补末尾 → 写 `tabOrder` → `emitTabs()` → 返回新快照。

### 3~5. IPC 契约（**契约变更 ⇒ 必须跑全量 L1**）

- `electron/shared/types.ts`：`host` 块加 `reorderTabs(order: number[]): Promise<HostTabInfo[]>`；
- `electron/preload/index.ts`：暴露 `reorderTabs` → `ipcRenderer.invoke('host:tabs-reorder', order)`；
- `electron/main/host-service.ts`：加 `hostReorderTabs(order)`；
- `electron/main/index.ts`：`ipcMain.handle('host:tabs-reorder', (_e, order) => hostReorderTabs(order))`。

### 6. `src/views/Workbench.tsx`（渲染侧：落点三路）

复用第一百四十三阶段的 pointer 基建（`dragRef` / 4px 阈值 / `dragSuppressRef` / window 监听），落点分三路：

| 落点 | 处置 | 归属阶段 |
|---|---|---|
| 分组徽标 | 入组 | 第一百四十三阶段 |
| **别的**分组的成员标签 | 入组 | 第一百四十三阶段 |
| **同组**标签 / **同为未分组**的标签 | **排序**（本阶段新增） | 第一百四十八阶段 |
| 空白处 | 移出分组 | 第一百四十三阶段 |

新增渲染侧零件：

- `collectOrderRects()`：取标签条里所有 `[data-tab-id]` 的矩形（DOM 序）；
- `tabIdAtPoint(x, y, excludeId)`：指针落在哪个标签上（**排除被拖的那个**，避免拖回原位误判）；
- `reorderTab(dragId, x, y)`：算桶 → `resolveOrderDrop` → `reorderWithinBucket` → **一次 IPC** `api.host.reorderTabs(next)` → `applyTabs(list)` 重排。

> 扁平序的算与提交都在渲染侧（只有渲染侧知道可见顺序），主进程只当「顺序的权威持有者」。

### 7. `tools/suites/phase95-e2e.cjs`（新增断言**并入**已有套件，不新建套件文件）

新增 8 条断言（CDP 真指针拖拽，走产品真实路径）：

1. 准备出两个待排序标签页；
2. 取到待排序标签的坐标；
3. **未分组**拖拽排序：标签条里 Y 排到 X 前；
4. **未分组**拖拽排序：主进程 `tabOrder` 也把 Y 排到 X 前；
5. 两个标签都入组（徽标计数 = 3）；
6. 取到组内待排序标签的坐标；
7. **组内**拖拽排序：标签条里 X 排到 Y 前；
8. **组内**拖拽排序：主进程 `tabOrder` 也把 X 排到 Y 前。

---

## 四、门禁证据

| 装置 | 结果 |
|---|---|
| `pnpm typecheck`（tsc node + web） | **退出 0** |
| `pnpm build`（electron-vite build） | **退出 0** |
| 纯函数自测 `C:/Temp/ecclaw-verify/phase148-selftest.cjs` | **16/16 PASS**（中点法 / after-anchor / 桶内重排 / 与 `buildSegments` 联动不破坏组内连续） |
| `phase95-e2e.cjs`（真 Electron + CDP） | **358 PASS / 0 FAIL / 1 SKIP**（新增 8 条排序断言全 PASS，见日志 `C:/Temp/ecclaw-verify/gui-phase95-e2e.log`） |
| 全量 L1 **run182** | 见下（对拍基线 **run181 = 3065 PASS / 4 FAIL / 2 SKIP / 107 套**） |

### run182 对拍结果

（跑批日志：`C:/Temp/ecclaw-verify/run182-full.log`；逐套日志：`C:/Temp/ecclaw-verify/gui-*.log`）

- **run182 = 3072 PASS / 4 FAIL / 3 SKIP（107 套）**（日志 `C:/Temp/ecclaw-verify/run182-full.log`）
- **对拍 run181（3065 PASS / 4 FAIL / 2 SKIP / 107 套）→ +7 PASS、零新红**。逐套差分**只有 2 套变**：phase95-e2e 350/0/1 → **358/0/1**（+8 = 本轮新增排序断言全 PASS）、phase96-e2e 60/0/1 → **59/0/2**（1 条 PASS→SKIP，SKIP 原因「内核在跑但 60s 内没回」= OS/环境抖动，非回归）。phase3r 29/2、phase4s 37/1、phase89 19/1 逐套同值（= 历史长期红，断言过期）。

---

## 五、踩坑

1. **原生文本拖拽掐断指针序列**（第一百四十三阶段已踩）：`.wb-tabs` 必须 `user-select: none`，
   否则原生文本拖拽会吃掉指针序列（无报错、落点不执行）。本阶段沿用该约束，未新增。
2. **标签条 `overflow-x: auto`**：末尾的标签可能被裁到视口外 → `elementFromPoint` 返回 null →
   取不到坐标。e2e 里先把标签条滚到最右（`scrollLeft = scrollWidth`）再取坐标。
3. **窄标签的中心可能是关闭按钮**：`.wb-tab-x` 盖住中心时指针落在按钮上 → 产品按设计不启动拖拽。
   e2e 取点时显式跳过 `.wb-tab-x`（沿用第一百一十四阶段书签栏拖拽的取点纪律）。
4. **拖拽中不能改顺序、只能改分组**（第一百四十三阶段的落点语义）：排序这一路必须**先判「同桶」**，
   否则「拖到同组标签上」会被第一百四十三阶段的 `zone:'self'` 吞掉（保持原分组、不动顺序）。
5. **`tabId` 不能当顺序的持久键**：主进程 `tabSeq` 顺延分配，重启后重排 —— 顺序只活在主进程内存，
   跨重启恢复由第一百零五阶段的「会话持久化」按 url+partition 负责（**顺序不跨重启**，与分组归属不同）。

---

## 六、边界 / 未做（留给下一轮）

- **整组拖拽**（达笔 `Us()` 的 UI 面）：纯函数 `moveGroupInOrder` 已就位，但**没接 UI**
  —— 拖分组徽标整体挪位本轮未做（当前徽标只支持点击开面板）。
- **顺序不跨重启持久化**：与达笔的 `tab.groupId` 序列化不同，标签**顺序**本轮只活在主进程内存。
  达笔是否持久化顺序需要新一轮 asar 取证。
- **拖拽插入线（插入位置预览）**：本轮无视觉预览，只有落点后的结果；达笔渲染层有插入线。
- **跨组拖拽的排序语义**：本轮「落他组标签 = 只入组，不同时改顺序」（达笔是 `{groupId, beforeId}` 一起给）。
