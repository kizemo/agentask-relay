# Stage 2 · C3 实施（单成员组拖成员 = 拖整组）

> 链：`docs/relay.json`（本环只做 Stage 2 实施；台账由控制器回写，**本环未碰台账**）
> 依据：`docs/relay/stage-1-c3-inventory.md`（范围已固定）、`docs/relay/next-relay-prompt.txt`（A5/A6）
> 目标：标签条上补齐达笔同款「单成员组拖成员标签 = 拖整组」第二入口（**横排生效、垂直标签栏不生效**），**IPC 契约零改动**。

---

## 一、实施摘要（本环改了 3 个文件）

| # | 文件 | 改了什么 |
|---|---|---|
| 1 | `src/lib/tab-groups.ts` | ① `GroupableTab` 补**可选** `pinned?: boolean`（向后兼容，既有调用零改动）；② 新增**纯函数** `singleMemberGroupId`（见 §二） |
| 2 | `src/views/Workbench.tsx` | ① 抽出**唯一**整组拖拽 starter `startGroupDrag(e, groupId)`，`onGroupChipPointerDown` 改为调用它；② `onTabPointerDown` 新增分支：该标签有组 ∧ 该组非 pinned 成员数 == 1 ∧ `!vertical` ⇒ 设 `groupDragRef.current` 并 **return**（**不设** `dragRef.current`） |
| 3 | `tools/suites/phase95-e2e.cjs` | 新增 **20 条断言**（并入既有套件，**未新建套件文件**），覆盖：单成员组走整组通道 / 多成员组仍走单标签通道 / 固定页不进新分支 / 垂直标签栏不进新分支 / 通道互斥的可观察差异 |

落点与提交**零改动**：仍走既有 `collectGroupSlots → resolveGroupSlotDrop → moveGroupInOrder → api.host.reorderTabs(next)`（`moveGroupTo` 原样未动）。
**IPC 契约零改动**：`electron/**` 一行未碰。

---

## 二、纯函数语义与 pinned 口径

```ts
export function singleMemberGroupId<T extends GroupableTab>(
  tabs: T[],
  assignment: GroupAssignment,
  tabId: number,
  groups?: TabGroup[]
): string | null
```

**语义**：该标签属于某组 ∧ 该组的**非 pinned 成员数恰为 1**（它自己是组里唯一成员）⇒ 返回该 groupId；否则 `null`。

| 入参 | 口径 |
|---|---|
| `tabs` | 参与判定的标签列表。**需带 `pinned` 标记才生效**；缺 `pinned` 字段时按「非固定」算（兼容旧调用方） |
| `assignment` | 标签 id → 组 id（`assignment[tabId]` 取组） |
| `tabId` | 被拖标签 |
| `groups` | **可选**；给了就校验组是否还在 ⇒ **组已删 → null**（不传则只看归属） |

**pinned 口径（本环裁定，与达笔有意不同）**：

- 达笔的成员计数 map 统计**含 pinned**，但达笔的固定页住在**独立容器**里，不占组成员名额；
  ecclaw 的固定页**仍留在分组里** → 若照抄「含 pinned」会把「1 个成员」算成 2 ⇒ **分支静默失效**；
- 故 ecclaw 侧口径 = **成员数排除 pinned**；
- 且 **pinned 标签自己**永远不进这条通道（对齐达笔 pinned 分支先 `return`）——
  实现上由纯函数早退（`target.pinned` ⇒ `null`）保证，渲染侧不需要再单独判 pinned。

**达笔对齐点**：chunk @1173559 原文
`!T&&I.groupId!=null&&($i.get(I.groupId)??0)<=1?Mn(k,"group",I.groupId):Mn(k,"tab",I.id)`
—— 本环把 `!T`（垂直标签栏）留在渲染侧（`!vertical`），其余两条件全部下沉到纯函数。

---

## 三、通道隔离（dragRef / groupDragRef 互斥）

- 新分支**只设** `groupDragRef.current = { groupId, startX, startY, active: false }`，**并 return** ⇒ `dragRef.current` 保持 `null`；
- 徽标入口与成员入口**共用同一个 starter** `startGroupDrag`（没有第二份同形代码，也没有新建第四条基建）；
- 两条 window 级 `pointermove` / `pointerup` 监听各自以自己那把 ref 为门 ⇒ 只有一条通道会激活；
- e2e 用「拖拽中的形态」把两条通道区分开（可观察、不靠最终顺序）：
  - 整组通道 ⇒ **分组徽标** class 含 `dragging`；
  - 单标签通道 ⇒ **被拖标签** class 含 `dragging`。

---

## 四、门禁表（实际结果 + 日志路径 + 产物行计数）

| 门禁 | 命令 | 实际结果 | 日志 | 产物行计数 |
|---|---|---|---|---|
| 类型检查 | `pnpm typecheck`（主仓根） | **PASS**（exit 0） | `C:/Temp/ecclaw-verify/stage2-c3-typecheck.log` | 无报错输出 |
| 构建 | `pnpm build` | **PASS**（exit 0） | `C:/Temp/ecclaw-verify/stage2-c3-build.log` | renderer `index-CAyiUlC8.js` 1,439.33 kB，exit=0 |
| 纯函数自测 | `node C:/Temp/ecclaw-verify/stage2-c3-selftest.cjs`（先 `tsc src/lib/tab-groups.ts --outDir C:/Temp/ecclaw-verify/c3-lib`） | **PASS**（exit 0） | `C:/Temp/ecclaw-verify/stage2-c3-selftest.log` | **13 PASS / 0 FAIL** |
| 受影响族套件 | `ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs phase95-e2e phase96-e2e phase97-e2e phase98-e2e phase81-e2e` | **PASS** | `C:/Temp/ecclaw-verify/stage2-c3-suites.log` + `C:/Temp/ecclaw-verify/gui-phase95-e2e.log` 等 | **ALL 535 PASS / 0 FAIL / 3 SKIP** |

受影响族逐套（`SKIP ≠ 回归`，均为沙箱内 OS 级真按键断言跳过）：

| 套件 | 结果 | 备注 |
|---|---|---|
| `phase95-e2e` | **390 PASS / 0 FAIL / 1 SKIP** | 本环前基线 370 PASS / 0 FAIL → **+20 条新断言全绿** |
| `phase96-e2e` | **59 PASS / 0 FAIL / 2 SKIP** | 未改动其覆盖面 |
| `phase97-e2e` | **33 PASS / 0 FAIL** | — |
| `phase98-e2e` | **25 PASS / 0 FAIL** | 自带实例族 |
| `phase81-e2e` | **28 PASS / 0 FAIL** | 文件库族 |

**新增 20 条断言的落点**（`gui-phase95-e2e.log` 第 370–389 行，全部 `[*] PASS`）：

- 准备：单成员组的成员标签已开 / 单成员组已建（徽标计数 = 1）/ 取到坐标；
- **单成员组**：拖成员 → 徽标 `dragging`（整组通道）、成员标签**不** `dragging`（未走单标签通道）、拖完仍留在原组；
- **多成员组**：拖成员 → 成员标签 `dragging`（仍走单标签通道）、徽标**不** `dragging`、归属不变（计数仍 = 3）；
- **固定页**：拖固定页 → 固定页 `dragging`、徽标**不** `dragging`；取消固定后恢复单成员组；
- **垂直标签栏**：切到垂直后拖单成员组成员 → 成员标签 `dragging`、徽标**不** `dragging`；切回水平；
- 还原标签栏位置设置（`browserTabPosition` 写回原值）。

**纯函数自测覆盖**：无组→null / 多成员→null / 单成员→groupId / pinned 自己→null / 组内固定页不占名额 / 组已删→null（传 groups 与不传两种口径）/ 目标标签不在列表→null / 无 pinned 标记的兼容口径。

**跑批环境说明**：`8897/8898` mock 只被护栏族（`phase3m` / `scope` / `whitelist` / `two-stage` 等）使用，本轮受影响族（`phase95/96/97/98/81`）**不依赖**它们 —— `phase95` 自带本地小站（随机端口）、`phase98` 自带隔离实例，故未起 mock（铁律 15：沙箱跑批、不抢前台）。

---

## 五、未做 / 已知限制

1. **不动 IPC 契约**：`electron/**` 零改动 ⇒ 无新通道、无新设置键。
2. **垂直标签栏不启用该入口**（对齐达笔 `!T`）：垂直态落点轴是 `y`，本环不碰垂直态的整组落点语义。
3. **组内固定页的边界**：若某组有 1 个非固定成员 + 1 个固定页成员，拖**非固定**成员仍走整组通道，但 `moveGroupTo` 的 `members` 只含非固定成员 ⇒ 固定页**不随之挪动**（沿用既有 `moveGroupTo` 的 pinned 语义，本环未改）。
4. **折叠组**：折叠时成员标签不渲染 ⇒ 无从拖起（既有行为）。
5. **`groups` 参数可选**：不传 `groups` 时纯函数只按归属判定；渲染侧传了 `groupsRef.current` ⇒ 组被删即 `null`。
6. **未跑全量 L1**：见 §六。
7. 本环**未做 git 写操作**（禁 add/commit/push/stash/checkout/reset/clean）；台账 `docs/relay.json` **未碰**（由控制器经闸门回写）。

---

## 六、L1 决策理由（不跑全量）

- 本环**未改** `electron/shared/types.ts` / `electron/preload/index.ts` / `electron/main/index.ts` ⇒ **未触发** AGENTS.md 回归分级里 L1 的触发条件（共享契约改动 / 累计 5 阶段未跑全量）；
- 落点与提交复用既有 IPC（`host:tabs-reorder`），**契约与调用面都没变**；
- ⇒ 沿用上一轮基线 **run183 = 3076 PASS / 0 FAIL / 3 SKIP / 107 套**，本环不重复跑 25 分钟全量；
- 本轮以「**受影响族 L0 全绿 + 纯函数自测全绿**」作为回归证据（§四）。

---

## 七、给 Stage 3 的提示

1. **复核契约**：确认本环 `electron/**` 仍零改动（`git diff --stat -- electron` 应为空）⇒ L1 仍不触发；若发现契约被动过 → 必须补跑全量 L1 并做差分判读。
2. **重跑受影响族**：`ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs phase95-e2e phase96-e2e phase97-e2e phase98-e2e phase81-e2e`；
   重点看 `phase95` 的 **390 PASS / 0 FAIL / 1 SKIP**（新增 20 条 C3 断言所在），若 PASS 数掉但 FAIL 未增 → 先看 SKIP 行。
3. **候选再评估**：Stage 4 收尾时用 `tools/axe-census.cjs`（或达笔 chunk 比对）再评估 C3 之外是否还有同族缺口（例如「多成员组拖成员是否也该整组挪位」—— 达笔口径是**否**，因 `count<=1` 才走整组通道，**不要**自行扩大）。
4. **遗留提醒**：`phase95` 的 C3 断言依赖「拖拽中的 class 形态」区分两条通道，若后续给标签条加了新的 dragging 样式，需同步更新这两条断言（`tools/suites/phase95-e2e.cjs` 的 C3 段）。

---

## 八、非技术语言简述（铁律 14）

**本阶段做完了什么**：在标签栏上补齐了一个入口 —— 当某个分组里只剩一个标签页时，直接拖这个标签页，整组会作为一个整体挪位置，而不是只挪那一个标签页。这跟参考产品（达笔）的行为一致：横着排的标签栏有这行为，竖着排的没有；被「固定」住的标签页也不走这条路。判断规则被单独写成一个可单独测试的小函数，并在原有的工作台自动化测试里加了 20 条新检查，全部通过，程序编译与类型检查也都通过。

**下阶段要做什么**：下一阶段要复核这次改动有没有碰到程序对外的接口（答案是没有，所以不必再跑一次耗时的全量回归），重跑一遍受影响的那几组自动化测试确认仍然全绿，再回头看看同类功能还有没有别的缺口可以补。最后一阶段负责把这一轮的结果写进项目文档并收尾交接。
