# Stage 2 · 实施（工作台标签排序线收官 · D1 + D2）

> 链：`docs/relay.json`（current_stage=2）· 计划：`docs/plan-relay-next2.md` Stage 2
> 裁定来源：`docs/relay/stage-1-inventory.md` §三/§四（D1 做 / D2 做 / D3 不做）
> 本环：relay-02of04。**门禁结论：未运行**（ctx-budget-guard 硬闸门 160K → Bash 被拒）。
> 实现已落盘，证据由下一环补跑；本文件不把未跑项写成绿。

## 一、契约决策

**IPC 契约未改。** 未触碰 `electron/shared/types.ts` / `electron/preload/index.ts` /
`electron/main/index.ts` / `electron/main/host-service.ts` / `electron/main/browser-host.ts`。
顺序持久化复用既有通用 `settings:get` / `settings:set` 顶层扁平键；整组挪位复用既有
`host.reorderTabs`（phase148 契约）。
⇒ 按计划 **不触发全量 L1**；Stage 3 沿用 run183 = 3076 PASS / 0 FAIL / 3 SKIP 并写明本理由。

补充实证（支持 D2 必要性）：`electron/main/browser-host.ts` 的 `persistNow()`（约 L782–L795）
按 `tabMap.values()` **创建序**写 `host-session`，主进程自身不保存用户顺序 → 重启后顺序必丢，
渲染侧必须还原。

## 二、改动（file:line，行为口径）

### 2.1 `src/lib/tab-groups.ts`（纯函数，新增两节）

- `GroupSlotRect` + `resolveGroupSlotDrop(slots, dragGroupId, pos, axis)`（约 L500–L545）
  顶层槽位 after-anchor：按**槽位中点**判定，跳过被拖组自身；返回落位后紧邻槽位首标签；
  `null` = 末尾。分组段整块算一个槽位（不是逐标签中点），对齐达笔 `Us()`。
- `PersistedTabOrder` + `serializeTabOrder` / `parseTabOrder` / `restoreTabOrder` /
  `tabOrderSignature`（约 L548–L612）
  - 键 = `tabGroupKey(partition, url)`（`partition + '\0' + url`，禁用 tabId）；
  - 数组序即顺序，允许重复键（同 URL 多开）；
  - 还原：同键按出现顺序配对，未配上的按当前序补末尾；**一个都对不上 → null**（fail-closed）；
  - 坏数据/空序 → null；指纹用于避免重复写回。
- 复用既有 `moveGroupInOrder`（phase148 已就位），未改其语义。

### 2.2 `src/views/Workbench.tsx`

- 常量 `TAB_ORDER_KEY = 'browserTabOrder'`（约 L160）。
- 新增 imports：`moveGroupInOrder` / `parseTabOrder` / `restoreTabOrder` / `serializeTabOrder` /
  `tabOrderSignature` / `resolveGroupSlotDrop` + 两个类型。
- **D2 effects**（约 L1180–L1240）：
  - 启动读回 settings → `orderLoaded`；
  - 还原 effect：标签就绪后 `restoreTabOrder` → 序不同才一次 `api.host.reorderTabs` → `orderReady`；
    无盘上状态/无变化 → 直接 `orderReady`；标签为空时等待（避免空序误判）；
  - 写回 effect：**必须 `orderReady`** 才写（否则启动默认序会覆盖盘上顺序）；指纹相同不写。
- **D1 整组拖拽**（约 L1240–L1370）：
  - `collectGroupSlots()`：非 pinned 标签经 `buildSegments` 分段；分组段矩形 = 徽标 ∪ 成员包围盒
    （折叠组只有徽标）；未分组标签各自成槽；
  - `moveGroupTo()`：非 pinned 扁平序里取组员 → `resolveGroupSlotDrop` → `moveGroupInOrder`；
    pinned 槽位按原下标保留，非 pinned 槽位按新序填回 → 一次 `reorderTabs`；
  - `onGroupChipPointerDown` / 独立 window `pointermove`+`pointerup`（4px 阈值，激活时设
    `dragSuppressRef`）；pointerup **只算槽位、不看标签命中** ⇒ 第四条独立通道。
- 徽标渲染（约 L2660）：`onPointerDown` 起拖；`dragging` 类；`onClick` 在 400ms 内抑制（防拖完误开面板）。

### 2.3 `tools/suites/phase95-e2e.cjs`（并入既有套件）

- `p149OrigOrder` 在 p148 段前捕获，收尾原样写回（同 phase144 分组口径）。
- D1（5 条）：拖拽坐标准备 / 拖中 `dragging` 态 / 组段整体挪到落点槽之前（且首成员下标确实前移）/
  成员连续且相对顺序不变 / 徽标计数仍 = 3 且不误开面板。
- D2（3 条）：settings `browserTabOrder` 存在且 `keys` 与主进程序逐项一致 / 键含 NUL 分隔符 / version=1。
- 隔离实例跨重启（2 条）：开第二个标签并反转主进程序 → 落盘首键正确；
  重启后 `host.tabs()` 中 `p144b` 排在 `p144` 前（证明渲染侧还原生效）。
- 原值还原（1 条）。

## 三、门禁证据（如实）

| 门禁 | 结果 | 证据 |
|---|---|---|
| 纯函数自测 | **未运行**（Bash 被 ctx 闸门拒） | 脚本已备：`C:/Temp/ecclaw-verify/phase149-selftest.cjs`（14 条） |
| `pnpm typecheck` | **未运行** | 预期日志 `C:/Temp/ecclaw-verify/stage2-typecheck.log` |
| `pnpm build` | **未运行** | 预期日志 `C:/Temp/ecclaw-verify/stage2-build.log` |
| `phase95-e2e`（ECCLAW_SANDBOX=1） | **未运行** | 预期日志 `C:/Temp/ecclaw-verify/gui-phase95-e2e.log` |
| 受影响族 L0 | **未运行** | phase95/96/97/98 + phase81 |
| 全量 L1 | **不要求**（契约未改） | 见 §一；Stage 3 沿用 run183 |

**结论：Stage 2 实施完成、验收未完成。** 下一环按
`handoff-relay-stage2-tab-order-2026-11-28.md` §二 补跑，再写台账 `stage_done=2`。

## 四、已知缺口（如实）

- 达笔「单成员组成员标签 × 横排 → 也拖整组」入口未实现（本环只做徽标入口）；需补时加在
  `onTabPointerDown`（组员数 = 1 且非垂直 → 走 `groupDragRef`）。
- 无插入线（D3 裁定不做）；也无实时让位预览（列为后续候选）。
- e2e 中 D1 落点依赖「组段前最近的未分组标签」在视口内；若被 `overflow-x` 裁掉需调 `scrollLeft`。