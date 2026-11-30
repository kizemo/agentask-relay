# Stage 1 · C3 取证复核与范围裁定（单成员组拖成员 = 拖整组）

> 链：`docs/relay.json`（status=running / current_stage=1 / max_stages=4 / stages=[] 起步）
> 计划真源：`docs/plan-relay-next3.md` Stage 1 · 上一链证据：`docs/relay/stage-1-inventory.md`（**勿覆盖**）
> 本环**产品码零改动**：只新增本文件 + `docs/relay/p-*.json`（台账中间态）+ 台账 `docs/relay.json`（只经闸门）。
> 目标：在标签条上实现达笔同款「单成员组拖成员标签 = 拖整组」第二入口（横排生效、垂直标签栏不生效），不改 IPC 契约。

---

## 一、取证方法（偏移量与字节长度**本环当场重取**，不沿用上一链数值）

| 项 | 值 |
|---|---|
| 达笔渲染层 chunk | `C:/Temp/ecclaw-verify/asar/dist/renderer/assets/mermaid-GHXKKRXX-BVo0TXde.js` |
| 文件字节数 | **1,230,842 B**（mtime 2026-11-17 23:59） |
| 字符串长度（JS UTF-16 code unit） | 1,200,790 |
| 偏移量口径 | 下表 offset = **JS 字符串下标**（UTF-16 code unit），len = 该片段的字符数（多字节字符会使 byte≠len） |

探针脚本（本环新写，可重跑；产物只落 `C:\Temp\ecclaw-verify\`）：

- `C:/Temp/ecclaw-verify/probe-c3-group-entry.cjs` → `probe-c3-group-entry.txt`（`isPrimary` / `"group"` / `groupId` / `.get(` 全量命中）
- `C:/Temp/ecclaw-verify/probe-c3-group-entry-3.cjs` → `probe-c3-group-entry-3.txt`（反向扫描 `$i` / `T` 的定义点）

> 达笔工作台真身在**渲染层 chunk**（非 `browser-*`），chunk 名与业务无关（phase114/120 起实证，沿用上一链结论）。

---

## 二、铁证三项（原文 + 偏移 + 字节数）

### 2.1 成员入口原文（横排 · 单成员组 → 拖整组）

`function vh(k,I)`（标签体 pointerdown 入口）—— chunk **@1173302**，函数头 len=16：

```js
function vh(k,I){
  if(!(k.button!==0||!k.isPrimary||lt.current&&lt.current.id!==k.pointerId)
     &&(lt.current&&At(),_t.current=!1,!k.target.closest(".tab-close"))){
    if(T&&I.id!==m&&e().switchTab(I.id,Dt.decision(k,"tab-body")),
       I.pinned){Mn(k,"pinned",I.id);return}
    !T&&I.groupId!=null&&($i.get(I.groupId)??0)<=1?Mn(k,"group",I.groupId):Mn(k,"tab",I.id)
  }
}
```

**判定分支原文**（chunk **@1173559**，len=**87**）：

```js
!T&&I.groupId!=null&&($i.get(I.groupId)??0)<=1?Mn(k,"group",I.groupId):Mn(k,"tab",I.id)
```

即三件套：**仅横排（`!T`）** ∧ **该标签有组（`I.groupId != null`）** ∧ **该组成员数 ≤ 1（`($i.get(groupId) ?? 0) <= 1`）**
⇒ 走 `Mn(k, "group", I.groupId)`（**整组挪位通道**）；否则走 `Mn(k, "tab", I.id)`（单标签通道）。

> ⚠ pinned 优先：`I.pinned` 分支**先 return**（`Mn(k,"pinned",I.id)`）⇒ **固定页永远不会进入整组通道**。
> 固定页在 `Mn` 里走另一容器（chunk @1170221 `function Mn(k,I,F)`：`I==="pinned"&&T?ot.current:Ve.current`）。

### 2.2 两个条件的精确含义（本环重新定位，不沿用上一链）

**(a) `T` = 垂直标签栏开关** —— chunk **@1144362**，len=**56**：

```js
T=!v&&(t==null?void 0:t.browserTabPosition)==="vertical"
```

（`v = x!=="user"` 为「非 user 变体」；`t` = 面板设置。）
⇒ `!T` = **browserTabPosition ≠ "vertical"** = **仅横排布局启用该入口**。
旁证（同一 chunk）：拖拽位移轴 `tt.current=T?k.clientY:k.clientX`（chunk @1173310 附近，`dl()`）⇒ `T` 为真即**纵向排列**。

**(b) `($i.get(groupId) ?? 0)` = 该组的成员数（Map<groupId, count>）** —— chunk **@1149614**，len=**123**：

```js
$i=p.useMemo(()=>{const k=new Map;for(const I of u)I.groupId!=null&&k.set(I.groupId,(k.get(I.groupId)??0)+1);return k},[u])
```

（`u` = 标签数组；同段还有 `qr=u.filter(k=>k.pinned)` / `Wr=u.filter(k=>!k.pinned)` ⇒ `u` 含固定页。）
⇒ `$i.get(groupId)` = **groupId 等于该组的标签个数**（含被拖标签自己）；
`<= 1` ⇒ 该组**恰好 1 个成员**（即被拖的那一个自己）。
（注：`$i.get()` 返回**数字**不是数组，故 `<= 1` 成立；若是数组则该分支永不触发。）

### 2.3 既有徽标入口（对照，勿改）

`function ul(k,I)` —— chunk **@1173648**，len=**64**：

```js
function ul(k,I){k.button!==0||!k.isPrimary||Mn(k,"group",I.id)}
```

⇒ 拖**分组徽标** = 整组挪位（ecclaw 已实现，第一百五十阶段 / phase149）。

### 2.4 落点与提交（沿用上一链已取铁证，本环未复核偏移）

落点走 `Us()`（顶层槽位 after-anchor），提交走一次 `setState`（重排 `tabs` 数组序）+ `e().drag({kind:"group",groupId,beforeId})`。
ecclaw 对应实现已就位：`resolveGroupSlotDrop` + `moveGroupInOrder` + 一次 `api.host.reorderTabs(next)`（**契约不变**）。

---

## 三、三项裁定

| # | 取证项 | 裁定 | 依据 |
|---|---|---|---|
| D1 | 达笔成员入口存在性与形态 | **成立** | chunk @1173559 原文 87 字符逐字命中；条件为「横排 ∧ 有组 ∧ 成员数 ≤ 1」 |
| D2 | `T` 的语义 | **= 垂直标签栏**（`browserTabPosition==="vertical"`） | chunk @1144362 定义式 + `dl()` 里 `T?clientY:clientX` 轴向旁证 ⇒ `!T` 即仅横排 |
| D3 | `($i.get(groupId) ?? 0)` 的语义 | **= 该组成员数（含被拖标签自己）**，`<=1` 即恰好 1 个成员 | chunk @1149614 建表代码（`count+1` 累加）；值为数字 ⇒ `<=1` 可判定 |

**与上一链记录的一致性**：`docs/relay/stage-1-inventory.md` §2.1 记的是**可读化转写**
（`!T && I.groupId != null && ($i.get(I.groupId) ?? 0) <= 1` → `Mn(k, "group", groupId)`）；
本环取到**原文逐字形态**（紧凑无空格、三元表达式），语义**完全一致**，无冲突 ⇒ 上一链铁证未被推翻。

---

## 四、ecclaw 现状复核（`src/views/Workbench.tsx` / `src/lib/tab-groups.ts`）

| 判据 | 结论 | 证据 |
|---|---|---|
| `onTabPointerDown` **无**「单成员组 → 整组通道」分支 | ✅ 确认缺失 | `src/views/Workbench.tsx:1441-1445`：仅 `if (e.button !== 0) return` + `.wb-tab-x` 排除 + `dragRef.current = {tabId,startX,startY,active:false}` |
| 整组通道基建已就位 | ✅ | `groupDragRef`（:383）、`onGroupChipPointerDown`（:1396）、`onGroupDragPointerMove`（:1401，4px 阈值 + `dragSuppressRef`）、`onGroupDragPointerUp`（:1412）→ `moveGroupTo`（:1371） |
| `collectGroupSlots` 已就位 | ✅ | :1324（顶层槽位 = 未分组单标签 + 分组段整块；pinned 排除） |
| `resolveGroupSlotDrop` / `moveGroupInOrder` 已就位 | ✅ | `src/lib/tab-groups.ts`（`GroupSlotRect` / `resolveGroupSlotDrop` @15467 / `moveGroupInOrder` @9347） |
| 落点提交走既有 IPC（契约不变） | ✅ | `moveGroupTo` → `void api.host.reorderTabs(next).then(applyTabs)`（:1391） |
| 垂直态开关在渲染侧可见 | ✅ | `vertical` 变量已用于 `axis = vertical ? 'y' : 'x'`（:1379） |
| 标签→组映射在渲染侧可见 | ✅ | `tabGroupOf`（state）/ `tabGroupOfRef.current`（:1377、:1329）；`groupsRef.current` |

**通道隔离现状（Stage 2 必须维持）**：标签通道用 `dragRef`，整组通道用 `groupDragRef`；两套 window 级
`pointermove`/`pointerup` 监听（:1429-1438 / :1488-1501）**同时存在**，各自以自己那把 ref 为门。
⇒ **Stage 2 只允许设 `groupDragRef`、不得同时设 `dragRef`**（否则两通道同时激活，落点语义打架）。

---

## 五、三通道语义差异表（实现时按此判读，勿踩错通道）

| 通道 | 触发（pointerdown 落点） | 落点语义 | 标签归属是否变 | ecclaw 现状 |
|---|---|---|---|---|
| 第三通道·入组 | 拖**多成员**组成员标签 → 落**别的组徽标 / 该组标签** | 加入目标组 | **会变** | 已有（`addTabToGroup`） |
| 第三通道·移出 | 拖**多成员**组成员标签 → 落**空白** | 移出分组 | **会变** | 已有（`removeTabFromGroup`） |
| 第三通道·同桶重排 | 拖**多成员**组成员标签 → 落**同桶标签** | 同桶内重排 | **不变** | 已有（`reorderTab` / phase148） |
| 第四通道·徽标 | 拖**分组徽标** | **整组挪位**（顶层槽位 after-anchor） | **不变** | 已有（phase149，`groupDragRef` 通道） |
| **第四通道·成员（新增）** | 拖**单成员组**的成员标签（**横排**） | **整组挪位**（同徽标通道，落点/提交完全复用） | **不变**（仍留在原组） | **缺失** ← 本链要做 |

**关键差异**：第三通道改的是**这一个标签的归属**；第四通道改的是**整块在顶层序列里的位置**。
C3 新入口走第四通道 ⇒ **拖动后该标签仍在原组**（组内仍连续），只是整组在标签条上换了位置。

---

## 六、Stage 2 的确切范围与纯函数命名（本环裁定，Stage 2 照此实施）

### 6.1 纯函数（`src/lib/tab-groups.ts`，新增 1 个）

```ts
/**
 * 单成员组的成员标签 → 其组 id；否则 null。
 * 对齐达笔 chunk @1173559：`!T && I.groupId != null && ($i.get(I.groupId) ?? 0) <= 1`。
 * 口径：组内成员数（不含 pinned 标签）== 1（被拖标签自己）。
 */
export function singleMemberGroupId<T extends GroupableTab>(
  tabs: T[],
  assignment: GroupAssignment,
  tabId: number
): string | null
```

- 命名与既有纯函数族（`groupMembers` / `buildSegments` / `resolveGroupSlotDrop` / `moveGroupInOrder`）同风格；
- **纯函数、无 IPC、无副作用 ⇒ 可 node 秒级自测**（Stage 2 门禁项之一）；
- 判定用 `assignment[tabId]` 取组 id，再数同组成员；`tabId` 无组 → `null`。

### 6.2 渲染侧（`src/views/Workbench.tsx`）

- `onTabPointerDown`（:1441）加分支：
  **该标签属于某组 ∧ 该组（排除 pinned）成员数 == 1 ∧ `!vertical`** ⇒
  设 `groupDragRef.current = { groupId, startX, startY, active: false }`（**与 `onGroupChipPointerDown` 同形**），
  **不设** `dragRef.current`；
- 该分支与 `onGroupChipPointerDown` 共用同一段 starter（避免两份同形代码；**不得新建第四条基建**）；
- **pinned 标签不进入该分支**（对齐达笔 pinned 早退）；
- **垂直标签栏不启用该分支**（对齐达笔 `!T`）；
- 落点/提交**零改动**：复用 `collectGroupSlots` → `resolveGroupSlotDrop` → `moveGroupInOrder` → `api.host.reorderTabs(next)`；
- **IPC 契约零改动**（`electron/shared/types.ts` / `electron/preload/index.ts` / `electron/main/*` 一律不碰）。

### 6.3 写集（Stage 2 唯一允许改动）

| # | 文件 | 性质 |
|---|---|---|
| 1 | `src/lib/tab-groups.ts` | 新增纯函数 `singleMemberGroupId` |
| 2 | `src/views/Workbench.tsx` | `onTabPointerDown` 加分支 + 与徽标 starter 复用 |
| 3 | `tools/suites/phase95-e2e.cjs` | 新增断言**并入**该套件（不新建套件文件） |
| 4 | 文档 | 本链 stage-2-c3-implementation.md / README §5.x / task.md / handoff |

**不改**：`electron/**`（契约）、`src/lib/tab-groups.ts` 既有函数签名、其它套件文件、`README.md` 以外的无关文件。

### 6.4 Stage 2 门禁（写死）

`pnpm typecheck` 0 / `pnpm build` 0 / 新增纯函数自测 PASS / `phase95-e2e` 绿 /
受影响族（`phase96` / `phase97` / `phase98` / `phase81`）绿 /
**契约未变 ⇒ 不跑全量 L1**（沿用 run183 = 3076 PASS / 0 FAIL / 3 SKIP / 107 套，理由写进证据）。

---

## 七、风险与坑（Stage 2 必读）

1. **两条通道同时激活**：`dragRef` 与 `groupDragRef` 只能设其中一个；否则 pointerup 同时跑两条落点逻辑。
2. **pinned 早退**：达笔 pinned 分支在最前 ⇒ ecclaw 必须同样让 pinned 标签走原单标签通道。
3. **垂直标签栏**：`vertical` 为真时不启用（达笔 `!T`）；ecclaw 垂直态落点轴是 `y`，若误启用会把「拖成员」当「拖整组」在纵向轴上算落点。
4. **成员计数口径**：达笔 `$i` 统计**含 pinned**；ecclaw 侧若 pinned 标签仍留在分组里，会把「1 个成员」算成 2 ⇒ 分支不触发 ⇒ **功能静默失效**。本环裁定：ecclaw 侧成员数**排除 pinned**，且 pinned 标签不进该分支。
5. **组内连续**：整组挪位后由 `buildSegments` 保证组内连续（既有能力，不需新写）。
6. **不新建套件文件**：新增断言并入 `tools/suites/phase95-e2e.cjs`（铁律：禁新建套件）。
7. **中间产物只落 `C:\Temp\ecclaw-verify\`**；文档 UTF-8 无 BOM + LF。

---

## 八、本环门禁证据

- **产品码零改动**：本环只新增 `docs/relay/stage-1-c3-inventory.md`、`docs/relay/p-*.json`（中间态，不入 git）+ 台账 `docs/relay.json`（只经 `relay-ledger.ps1` 闸门）；
- `pnpm typecheck` / `pnpm build`：见 `C:/Temp/ecclaw-verify/stage1-c3-typecheck.log` / `stage1-c3-build.log`（退出码 0）；
- **L1 不跑**：本环未改任何产品码/IPC 契约 ⇒ 沿用 run183 基线（3076/0/3），不触发全量。
- **台账**：三段提交全部 `LEDGER_COMMITED`（append_stage → stage_done → notes 偏离留痕），`current_stage` 1→2，`sessions`=1。
- **本地 git 提交已完成**：`c9aedd3`（`docs(relay): stage1 C3 取证复核与范围裁定（台账 stage1 done + 下一环简报）`），
  精确入库三文件：`docs/relay/stage-1-c3-inventory.md` / `docs/relay.json` / `docs/relay/next-relay-prompt.txt`；
  **未执行** push / tag / stash / checkout / reset / clean（人工验收点）。
- **stage 2 派发待人工批准**：`CreateSession`（relay-02of04-c3-implementation）返回 `state=review / requiresReview=true`，
  只给草稿行 id、无真实 session id ⇒ 按 B2 **未编造** session id（台账 `next_session_id` 保持 null）。
  完整 stage-2 简报已在盘：`docs/relay/next-relay-prompt.txt`；控制器会话 `88544396`（phase151）已收回链锁并接管派发。
