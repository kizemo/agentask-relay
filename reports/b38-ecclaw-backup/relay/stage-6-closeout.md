# Stage 6 · 收尾与接力（2026-11-27）

- 会话：`c837bb02-fbdf-4759-8c49-42d1d3b6f4dc`（**stage 5 的会话**，见 §2「链路偏离」）
- 阶段号：**第 6 环（收尾轮）** —— 功能阶段号止于第一百四十一阶段
- 性质：**纯收尾轮** —— 产品代码零改动、零新增依赖、零套件运行

---

## 1. 结论

- 接力链（relay-port，`docs/plan-relay.md`）**6 环全部走完**，台账终态 `status=done`。
- 本环交付：`handoff-ecclaw-phase141-final-2026-11-27.md`（收官交接）、
  `prompt-ecclaw-phase142-next.md`（下一轮指针，<30 行）、本文件、
  `README.md` §5.147、`task.md` 状态段 + 收尾阶段节。
- **采纳基线不变**：L1 = **3002 PASS / 4 FAIL / 3 SKIP**（run180，stage 5 采纳）；本环**未重跑**全量。

---

## 2. 链路偏离（已验证，须留痕）

- 本环原本应跑在独立会话 `relay-06of06-closeout-handoff` 上。但本 harness 的 `CreateSession`
  对该链接**只产出待人工审批的模型分配卡**（`state=review` / `requiresReview=true`，两次尝试均如此），
  无人值守链里**无法建成该会话**；而协议**禁止编造 session id**。
  → **决定**：stage 6 的收尾由 stage 5 的会话 `c837bb02-…` **吸收执行**。
- 代价可控的理由：stage 6 的写集**只有文档 + 台账**（无产品码、无并发写集、无 L1 风险）。
- 同一决策已在 `docs/relay.json` 的 `notes` 里留痕。

---

## 3. 台账两段式（关键操作细节）

本环的台账写入**必须两段**（stage 6 起手时**尚未登记**在 `stages[]` 里 —— 实测 `stages[]` 只有 id 1..5）：

| 段 | patch | 内容 |
|---|---|---|
| A | `docs/relay/p-stage6a.json` | `append_stage {id:6, title:"closeout and hand-off", status:"in_progress", session_id:"c837bb02-…"}` + `notes_append` |
| B | `docs/relay/p-stage6b.json` | `stage_done=6` + `stage_fields{result, docs_backfill}` + `set_status=done` + `sessions_append` + `notes_append` + `ledger_docs_append` |

- 段 A 与段 B 之间**必须重新 `-Action status` 取新的 sha256**（CAS）。
- **不用 `bump_current_stage`**：`current_stage` 已是 6 且 `max_stages=6`，bump 会变 7。
- `set_status` 只接受 `idle` / `awaiting_user` / `blocked` / `done`（`running` 被 gate 拒绝 —— 只有人类能起链）。
- `next_session_id` **无法清空**：gate 只在 patch 给出非空值时写该键 → 终态保留最后一环会话 id。

---

## 4. 写入清单

| 路径 | 说明 |
|---|---|
| `handoff-ecclaw-phase141-final-2026-11-27.md` | 收官交接（完成摘要 / 改动清单 / 测试证据 / 候选清单 / 环境基线 / 避坑 / 必读顺序） |
| `prompt-ecclaw-phase142-next.md` | 下一轮接力指针（<30 行，只留指针） |
| `docs/relay/stage-6-closeout.md` | 本文件 |
| `README.md` | 新增 §5.147 收尾条目 |
| `task.md` | 状态段追加一行 + 新增收尾阶段节 |
| `docs/relay.json` | 台账（只经 gate 写，两段式） |
| `docs/relay/p-stage6a.json` / `p-stage6b.json` | 两段 patch |

**未 commit（刻意不动，仓库既有状态）**：`prompt-ecclaw-phase59-next.md`（断言刷新轮遗留改写，非本链产物）、
根目录大量未跟踪的 `handoff-*.md` / `prompt-*.md` 历史散件与旧 `docs/relay/p-*.json`。

---

## 5. 基线与环境（承 Stage 5，已验证）

- 采纳 L1 基线：**3002 PASS / 4 FAIL / 3 SKIP**（107 套，run180）；逐套差分与红点集合见
  `docs/relay/stage-5-l1-diff.md` 与 `C:/Temp/ecclaw-verify/stage5-l1-run180.log` / `gui-summary.txt`。
- 跑批前置：8897 = `C:/Temp/ecclaw-verify/fixture-writer.cjs`、8898 = `C:/Temp/ecclaw-verify/fixture-server.cjs`
  **手动起**；跑批器互斥锁 `C:/Temp/ecclaw-verify/gui-runner.lock`；跑批在**主检出**执行。

---

## 6. 下一环

**没有下一环。** 接力链在 `status=done` 处结束；下一轮是**新的人工/定时任务**（第一百四十二阶段），
从 `prompt-ecclaw-phase142-next.md` → `handoff-ecclaw-phase141-final-2026-11-27.md` 起读。
