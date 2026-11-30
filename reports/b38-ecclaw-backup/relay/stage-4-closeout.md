# Stage 4 · 收尾交接（2026-11-27）

- 会话：`48536794-d96a-41f2-a800-36a133470a7f`（**stage 3 的会话**，见 §4「链路偏离」）
- 阶段号：**第 4 环（收尾轮）= 第一百四十六阶段**
- 性质：**纯收尾轮** —— 产品代码零改动、零新增依赖、零套件运行

## 1. 结论

- 接力链（`docs/plan-relay.md`，4 环）**全部走完**，台账终态：`status=done`、
  `current_stage=5 > max_stages=4`、`stages` 1–4 全 `done`、`all_done=true`。
- 本环交付：`handoff-ecclaw-phase146-final-2026-11-27.md`（终版交接）、
  `prompt-ecclaw-phase148-next.md`（下一轮指针，<30 行）、本文件、
  `README.md` §5.152、`task.md` 状态段 + 收尾阶段节、`docs/plan-relay-next.md`（**下一链立项**）。
- **采纳基线**：L1 = **run181 = 3065 PASS / 4 FAIL / 2 SKIP**（107 套，stage 3 产出）；本环**未重跑**全量。

## 2. 本链四阶段证据表

| 环 | 阶段号 | 主题 | 交付 | 门禁 / 证据 |
|---|---|---|---|---|
| 1 | 第一百四十三阶段 | 工作台「标签拖拽入组」 | `src/lib/tab-groups.ts`（落点纯函数 `rectHit` / `unionRects` / `resolveGroupDrop`）+ `src/views/Workbench.tsx` pointer 拖拽基建 + `phase95-e2e` +10 断言（**并入已有套件**） | typecheck 0 / build 0 / 纯函数自测 16 / phase95 334/0/1 / 受影响族 187/0；L1 未跑（契约未变） |
| 2 | 第一百四十四阶段 | 标签分组跨重启持久化 | 分组定义 + 标签归属落 settings 顶层键 `browserTabGroups`（键 = partition + NUL + url，**不用 tabId**） | typecheck 0 / build 0 / 自测 26 / phase95 350/0/1 / 受影响族 187/0/2；L1 未跑（契约未变） |
| 3 | 第一百四十五阶段 | L1 全量对拍 run181 + 达笔拖拽排序候选评估 | `docs/relay/stage-3-l1-diff.md`（对拍 + 探针铁证 + 落地方案）；**产品码零改动** | **run181 = 3065/4/2（107 套）** vs run180 3002/4/3 → **+63 PASS、零新红、零回归**；4 红为历史长期红（断言过期）；typecheck 0 / build 0 |
| 4 | **第一百四十六阶段（收尾轮）** | 收尾与交接 | 本文件 + 交接两件套 + README §5.152 + task.md 状态段/阶段节 + 下一链立项 `docs/plan-relay-next.md` | typecheck 0 / build 0（复跑，产物 `C:/Temp/ecclaw-verify/stage4-gates.log`）；零套件运行 |

**红套件定性（沿用 stage 3）**：`phase89-e2e` 19/1、`phase3r-e2e` 29/2、`phase4s-e2e` 37/1 —— 与 run180 逐条同名、
断言文本逐字一致，仅事件计数随会话时长漂移 → **断言过期，非回归**；按「只改断言不回退产品」，留给专门的断言刷新轮。

## 3. 台账收官（两段式 + CAS）

| 段 | patch | 内容 |
|---|---|---|
| A | `docs/relay/p-n145-s3a.json` | `append_stage {id:3, …}` + `ledger_docs_append` + `notes_append`（stage 3 登记） |
| B | `docs/relay/p-n145-s3b.json` | `stage_done=3` + `stage_fields{artifact, handoff, commits, result}` + `bump_current_stage`（3→4） |
| C | `docs/relay/p-s4a.json` | `append_stage {id:4, title:"closeout and hand-off", session_id:…}` + `notes_append` |
| D | `docs/relay/p-s4b.json` | `stage_done=4` + `stage_fields{result, docs_backfill}` + `set_status=done` + `bump_current_stage`（4→5）+ `notes_append` + `ledger_docs_append` |

- 段与段之间**必须重新 `-Action status` 取新 sha256**（CAS）；遇 `cas_conflict` ⇒ 重读台账、重建 patch、再试一次，
  **严禁裸写台账**（退出码：0 已提交 / 2 参数非法 / 3 CAS 冲突或不变式违反 / 4 写锁超时 / 5 patch 不可解析）。
- `set_status` 只接受 `idle` / `awaiting_user` / `blocked` / `done`；**`running` 是人类专属**（闸门判死）。
- `next_session_id` 保留本会话 id（闸门只在 patch 给非空值时写该键，**无法清空**）。

## 4. 链路偏离（已验证，须留痕）

- 本环原应由独立会话 `phase147` 承担。但本 harness 的 `CreateSession` 对该链接**只产出待人工审批的模型分配卡**
  （`state=review` / `requiresReview=true`，两次尝试均如此），无人值守链里**建不出该会话**；协议**禁止编造 session id**
  → **决定**：stage 4 的收尾由 stage 3 的会话 `48536794-…` **吸收执行**
  （与上一条链 stage 6 由 stage 5 吸收同款处置，见 `docs/relay/stage-6-closeout.md` §2）。
- 代价可控：stage 4 写集**只有文档 + 台账**（无产品码、无并发写集、无 L1 风险）。
- **不新建下一环会话**：下一轮是**新链**（`status=running` 只接受人起），若此时拉起会话，它一开局就会撞上
  「status ≠ running」而被迫回写 `blocked` → **会污染刚收官的台账**。故只留指针文件，交人起链（见 §7）。

## 5. 门禁

| 门禁 | 结果 |
|---|---|
| `pnpm typecheck` | **退出 0**（主检出实跑） |
| `pnpm build` | **退出 0**（主检出实跑，产物 `C:/Temp/ecclaw-verify/stage4-gates.log`） |
| 全量 L1 | 本环**未重跑**（产品码零改动）→ 采纳 **run181 = 3065/4/2**，对拍 run180 3002/4/3 零新红零回归 |
| 新增纯函数 / 依赖 / 套件 | 无 |

## 6. 下一链立项

- **下一链 stage 1 = 工作台「标签拖拽排序」**（达笔同族 `gs()` / `sT()` / `Us()`）：
  纯函数 `resolveOrderDrop` / `moveTabInOrder` / `moveGroupInOrder`（`src/lib/tab-groups.ts`）+
  主进程 `tabOrder` 顺序状态 + `host:tabs-reorder` IPC（types / preload / main）+ 渲染侧落点分三路
  （**落徽标 = 入组 / 落他组标签 = 入组 / 落同组标签 = 排序**）；`beforeId` 是 **after-anchor 语义**。
- **改 IPC 契约 ⇒ 实施后必须跑全量 L1（run182）并与 run181（3065/4/2）对拍**。
- 立项文档：**`docs/plan-relay-next.md`**（新链计划 + 门禁 + 交付清单）。

## 7. 下一轮怎么起（人工动作）

```powershell
# ① 归档本链台账（严禁手改台账）
Copy-Item docs\relay.json docs\relay\ledger-archive-2026-11-27-phase145chain.json
# ② 人起新链（status=running 只能由人起）
pwsh -NoProfile -File docs\relay\start-relay.ps1 `
  -Target "工作台标签拖拽排序" -MaxStages 4 -PlanDoc docs\plan-relay-next.md
```

新链第一环的选题铁证与落地方案在 `docs/relay/stage-3-l1-diff.md` §四；
新链第一环的交接件在 `handoff-ecclaw-phase146-final-2026-11-27.md`（本链终版交接）。
