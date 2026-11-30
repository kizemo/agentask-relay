# Stage 4 · C3 收尾与交接（单成员组拖成员 = 拖整组）

> 链：`docs/relay.json`（goal = C3 单成员组拖成员=拖整组；max_stages=4）
> 计划：`docs/plan-relay-next3.md`；终版交接：`handoff-ecclaw-phase151-final-2026-11-28.md`
> 本环为**纯收尾环**：产品码零改动，只写文档 + 台账 + 本地提交。

---

## 一、本链四环回顾

| 环 | 产物 | 结论 |
|---|---|---|
| Stage 1 取证复核与范围裁定 | `docs/relay/stage-1-c3-inventory.md` | 达笔成员入口铁证当场重探（偏移不沿用上一链）；裁定纯函数命名与三通道语义 |
| Stage 2 实施 C3 成员入口 | `docs/relay/stage-2-c3-implementation.md` | 新增纯函数 + 渲染侧分支 + 20 条并入断言；门禁全绿 |
| Stage 3 验证与门禁 | `docs/relay/stage-3-c3-l1-diff.md` | 契约扫描通过 ⇒ 不跑全量 L1；受影响族全绿；下一链候选清单 |
| **Stage 4 收尾与交接（本文）** | 本文件 + `handoff-ecclaw-phase151-final-2026-11-28.md` | README §5.156 + task.md 阶段节 + 台账 `status=done` |

---

## 二、本轮成品（一句话）

**标签条上，单成员分组的成员标签被拖动时，等同于拖动整个分组**（横排布局生效；垂直标签栏不生效）。
这是继「拖分组徽标 = 整组挪位」之后的**第二个整组拖拽入口**，对齐达笔渲染层
`!T && groupId!=null && 组成员数<=1 → Mn(k,"group",groupId)`（chunk `mermaid-GHXKKRXX-BVo0TXde.js` @1173559）。

---

## 三、改动清单（本链唯一的产品改动在 Stage 2）

**产品码（2 文件 + 1 套件，零新增依赖，IPC 契约零改动）**
- `src/lib/tab-groups.ts` —— `GroupableTab` 补可选 `pinned?: boolean`；新增纯函数
  `singleMemberGroupId(tabs, assignment, tabId, groups?)`
- `src/views/Workbench.tsx` —— 抽出唯一整组拖拽 starter `startGroupDrag(e, groupId)`（徽标入口复用）；
  `onTabPointerDown` 新增分支：单成员组 ∧ 非垂直 ⇒ 只设 `groupDragRef`（**不设** `dragRef`）并 return
- `tools/suites/phase95-e2e.cjs` —— 并入 **20 条**断言（phase95 370 → 390）

**文档 / 台账**
- `docs/relay/stage-1-c3-inventory.md` / `stage-2-c3-implementation.md` / `stage-3-c3-l1-diff.md` / `stage-4-c3-closeout.md`
- `docs/plan-relay-next3.md` · `docs/relay/next-relay-prompt.txt` · `docs/relay.json`（经闸门）
- `README.md` §5.156 · `task.md` 第一百五十一阶段节 · `handoff-ecclaw-phase151-final-2026-11-28.md`
- `docs/relay/p-n3-s*.json` —— 台账 patch 中间态（ASCII，**不入库**）

---

## 四、门禁证据（Stage 2 / Stage 3 实测，日志在 `C:\Temp\ecclaw-verify\`）

| 门禁 | 结果 | 日志 |
|---|---|---|
| `pnpm typecheck` | 0（Stage 2 / Stage 3 各跑一次） | `stage2-c3-typecheck.log` / `stage3-c3-typecheck.log` |
| `pnpm build` | 0（同上） | `stage2-c3-build.log` / `stage3-c3-build.log` |
| 纯函数自测 | **13 PASS / 0 FAIL** | `stage2-c3-selftest.log` / `stage3-c3-selftest.log` |
| `phase95-e2e` | **390 / 0 / 1** | `stage3-c3-suites-rerun.log` |
| `phase96-e2e` | 59–60 / 0 / 1–2 | 同上 |
| `phase97-e2e` | 33 / 0 | 同上 |
| `phase98-e2e` | 25 / 0 | 同上 |
| `phase81-e2e` | 28 / 0 | 同上 |
| 受影响族合计 | **535 PASS / 0 FAIL / 2–3 SKIP** | `stage3-c3-suites.log` / `stage3-c3-suites-rerun.log` |
| 全量 L1 | **不要求**（契约未变）⇒ 沿用 **run183 = 3076 / 0 / 3（107 套）** | `docs/relay/stage-3-c3-l1-diff.md` §二 |
| 契约扫描 | `git status --short -- electron` 仅历史遗留 untracked ⇒ **零已跟踪改动** | 同上 |

> SKIP 均为沙箱内 OS 级真按键断言（铁律 15），≠ 回归。
> Stage 3 批次跑出现过一次 phase149/144 启动顺序还原断言红，单跑复核转绿 ⇒ 判为 `browserTabOrder`
> 全局 settings 键的跨实例写竞争抖动（**非本轮改动**，本轮未加固）。

---

## 五、口径与避坑（接手必读）

- **通道互斥**：单成员组成员标签 → 只走 `groupDragRef`（整组通道），**绝不**同时设 `dragRef`；
  否则 pointerup 会同时跑两套落点逻辑。
- **成员计数排除 pinned**：达笔的 `$i` 含 pinned，但达笔把固定页放在独立容器；ecclaw 的固定页留在组内，
  照抄会把「1 个成员」算成 2 ⇒ 分支静默失效。故 ecclaw 侧**排除 pinned**，且 pinned 标签自己早退。
- **垂直标签栏不启用**（对齐达笔 `!T`）：纵向落点轴是 y，误启用会把「拖成员」当「拖整组」在纵向轴上算落点。
- **落点/提交零改动**：复用既有 `collectGroupSlots → resolveGroupSlotDrop → moveGroupInOrder → api.host.reorderTabs(next)`；
  一次 IPC ⇒ 契约不变 ⇒ 不触发全量 L1。
- **组内连续**由既有 `buildSegments` 保证，无需新写。
- **e2e 可观察差异**：整组通道 → 分组徽标进入 `dragging` 态；单标签通道 → 被拖标签进入 `dragging` 态。
  后续若改标签条 dragging 样式，须同步更新 `tools/suites/phase95-e2e.cjs` 的 C3 段断言。

---

## 六、下一链候选（来自 `docs/relay/stage-3-c3-l1-diff.md`，已 grep 实证）

| 序 | 候选 | 证据状态 | 成本 |
|---|---|---|---|
| 1 | **C2** 拖拽「实时让位」预览 | 缺口已证（达笔写 `--group-preview-left/right`；ecclaw 0 命中） | 高，需整环排期 |
| 2 | **C8** 证书警告页 | 缺口已证（快照含 `ERR_CERT_*` 文案；ecclaw 0 命中） | 中高，需再补一层证据 |
| 3 | **C9** 分离窗口 / 工具栏 | 缺口已证（ecclaw 只有 1 个 BrowserWindow） | 高，**会动契约 ⇒ 必跑全量** |
| — | C1 达笔明文密码页 | 安全红线 | 不做 |
| — | C4–C7 | phase142/122/121/141 已对齐 | 不重做 |
| — | C10 清理数据「已保存密码」 | 无密码管理器后端 | 不做 |

---

## 七、链路偏离留痕

- **桌面端模型分配卡未获批**：Stage 1 与控制器两次 `CreateSession`（`relay-02of04-c3-implementation`）
  均返回 `state=review / requiresReview=true`（只有草稿行 id，无真实 session id）。
  按接力协议 B2 **未编造 session id**、**未重复发起**（避免同阶段双派发）⇒
  控制器（phase151，session `88544396`）以 worker 子会话接管派发 Stage 2 / Stage 3，
  台账 notes 已逐段留痕。
- **Stage 4 由控制器吸收执行**：本环写集只有文档 + 台账（无产品码）⇒ 按 B2 允许上一环/控制器吸收；
  台账 notes 已记偏离原因。
- **git**：全程仅本地 `git add <精确文件>` + `git commit`；**未 push / tag / stash / checkout / reset / clean**。
