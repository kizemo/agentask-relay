# Stage 3 · 收尾与交接（2026-11-28）· 第一百四十九阶段

> 链：`docs/relay.json`（max_stages=4 / current_stage=3）· 计划：`docs/plan-relay-next.md` Stage 3
> 性质：**纯收尾轮** —— 产品代码零改动、零新增依赖、零套件运行。

---

## 一、一句话结论

接力链（`docs/plan-relay-next.md`，3 环）**全部走完**：Stage 1 phase148 标签拖拽排序 → Stage 2 断言刷新轮
（run183 清掉 4 条长期红）→ **Stage 3 本环 收尾与交接**。台账终态 `status=done`，
`current_stage=4`、`stages` 1–3 全 `done`、`all_done=true`。

---

## 二、本链三阶段证据表

| 环 | 阶段号 | 主题 | 交付 | 门禁 / 证据 |
|---|---|---|---|---|
| 1 | 第一百四十八阶段 | 工作台「标签拖拽排序」 | `src/lib/tab-groups.ts`（`resolveOrderDrop` / `moveTabInOrder` / `moveGroupInOrder` / `reorderWithinBucket`）+ 主进程 `tabOrder` 权威 + 新 IPC `host:tabs-reorder` + 渲染侧落点三路 + `phase95-e2e` +8 断言（**并入已有套件**） | typecheck 0 / build 0 / 纯函数自测 16/16 / `phase95-e2e` 358/0/1 / **全量 L1 run182 = 3072 PASS / 4 FAIL / 3 SKIP（107 套）** vs run181 3065/4/2 → **+7 PASS、零新红** |
| 2 | 断言刷新轮（不占阶段号） | 清掉上一链遗留 4 条长期红 | `phase89-e2e`（沙箱下 WM_GETICON 改 SKIP）/ `phase3r-e2e`（回放上限 2000 口径）/ `phase4s-e2e`（phase53 每表 `[表格属性]` 行）；**产品码一行未动** | `node --check` ×3 = 0 / 定向 88 PASS / 0 FAIL / 1 SKIP / **全量 L1 run183 = 3076 PASS / 0 FAIL / 3 SKIP（107 套）** vs run182 3072/4/3 → **+4 PASS / −4 FAIL、SKIP 持平、零新红** |
| 3 | **第一百四十九阶段（本环）** | 收尾与交接 | 本文件 + 终版交接 `handoff-ecclaw-phase149-final-2026-11-28.md` + README §5.154 + task.md 阶段节 + 下一链立项 `docs/plan-relay-next2.md` | typecheck **退出 0** / build **退出 0**（主检出实跑，产物 `C:/Temp/ecclaw-verify/stage3-gates.log`）；零套件运行（产品码零改动 → 采纳 run183 基线） |

**4 条长期红的定性**（沿用 stage 2）：`phase89` 1 条 = **沙箱独立虚拟桌面下 OS 级窗口查询不可见**（环境限制，
沙箱记 SKIP，非沙箱仍判红）；`phase3r` 2 条 = **服务端回放上限 2000**（`electron/main/host-events.ts:403-409`）
未被旧断言计入；`phase4s` 1 条 = **phase53 起每表多输出一条 `[表格属性]` 行**。四条**全部是断言/口径过期**，
按「只改断言不回退产品」处置，产品码零回退。

---

## 三、门禁证据

| 门禁 | 结果 |
|---|---|
| `pnpm typecheck` | **退出 0**（主检出实跑，`C:/Temp/ecclaw-verify/stage3-gates.log` 有 `TYPECHECK_OK`） |
| `pnpm build` | **退出 0**（同上，`BUILD_OK` / `GATES_EXIT=0`） |
| 全量 L1 | 本环**未重跑**（产品码零改动）→ 采纳 **run183 = 3076 PASS / 0 FAIL / 3 SKIP（107 套）** |
| 新增依赖 / 新建套件文件 / 真站套件 | 无 / 无 / phase3s · phase3q 未跑 |
| 产品码改动 | **零**（`src/**`、`electron/**` 一行未动） |

---

## 四、台账收官（两段式 + CAS）

| 段 | patch | 内容 |
|---|---|---|
| A | `docs/relay/p-s3a.json` | `append_stage {id:3, title:"stage 3: closeout and hand-off (phase149)", …}` + `notes_append`（stage 3 登记）+ `ledger_docs_append` |
| B | `docs/relay/p-s3b.json` | `stage_done=3` + `stage_fields{artifact, handoff, result, gates}` + `bump_current_stage`（3→4）+ `set_status=done` + `notes_append` + `ledger_docs_append` |

- 段与段之间**必须重新 `-Action status` 取新 sha256**（CAS）；遇 `cas_conflict` ⇒ 重读台账、重建 patch、再试一次，
  **严禁裸写台账**（退出码：0 已提交 / 2 参数非法 / 3 CAS 冲突或不变式违反 / 4 写锁超时 / 5 patch 不可解析）。
- `set_status` 只接受 `idle` / `awaiting_user` / `blocked` / `done`；**`running` 是人类专属**（闸门判死）。
- 链启动时的 sha：`79ECC34E…CEC045AD`；接力锁全程 **LOCK_FREE**（本环不需要持锁，收尾时亦未取锁）。

### current_stage 口径（**显式记录，不含糊跳过**）

- 计划文档 `docs/plan-relay-next.md` 只有 **3 个 Stage**（1 实施 / 2 断言刷新 / 3 收尾），
  而 `max_stages=4` 是启动器 `-MaxStages 4` 的取值（上一链沿用同一数字）。
- 本链处置：**Stage 3 收尾后 `current_stage` 推到 4**（= `max_stages`，计划已无第 4 个 Stage 可跑），
  终态判据取 **`status=done` + `stages` 1–3 全 `done` + `all_done=true`**
  （`relay.json` 停链条件第 1 条「all acceptance criteria closed and gate green」）。
- 另一条口径「`current_stage > max_stages`」本链**未走**：`max_stages` 属启动器/人工口径，
  `AGENTS.md` §11 明写「**不得自行加长 `max_stages`**」，故不为了凑 `>` 而虚推阶段号。
- 启动器对本终态的反应（`start-relay.ps1`）：`status=done` 且 `current_stage >= max_stages`
  → `FAIL reason=chain_exhausted` + HINT「start a fresh chain / archive the old ledger」→ **正确地拒绝复用本台账**。

### `blocked_on` 两条未结项的处置（**只追加不改，故保留留痕**）

台账 `blocked_on` 有 2 条**历史条目**（台账只许追加不许删，故不能移除）：

| # | 内容 | 事实状态 |
|---|---|---|
| 1 | stage 2 派发被 `subagent-guard` 额度闸门拒 → 链停在 current_stage=2 | **已闭环**：stage 2 随后由 `relay-02of04` 会话执行完毕（`stages[2].status=done`） |
| 2 | 「stage 2 done 但链停在 current_stage=3；`set_status=running` 是人类专属；需人工把 status 改成 running 再派发 stage 3」 | **已闭环**：本环即由**定时任务派发**（工作目录与阶段计划逐项指定）= 人工放行；本环不伪造 `status=running`（闸门也会判死） |

`blocked_on` 无「取消」语义（append-only），故两条以历史形式保留；在 `notes` 留痕闭环结论。
**终态 `status=done` 的依据是停链条件第 1 条（验收全闭 + 门禁绿），不是第 3/4 条。**

---

## 五、链路偏离（已验证，须留痕）

1. **台账 `status` 长期停在 `blocked`（两环都是）**：本链 Stage 1 起链时 `status=blocked`（上一环的额度闸门残留），
   Stage 2 沿用「用户明确派发 = 人工放行、`set_status=running` 是人类专属、本环不伪造」的处置（见
   `docs/relay/stage-2-assert-refresh.md` §六）；本环 Stage 3 同款处置 —— **定时任务明确指定了工作目录、
   阶段号（current_stage=3）与交付物**，视为人工放行，**不伪造 `status=running`**，收尾时直接把终态写成 `done`。
2. **Stage 2 的会话是「恢复」而非新建**：`CreateSession` 被额度闸门拒 → 上一环在同会话内续跑，
   `LEDGER_SESSION_SKIPPED reason=no_session_id`（**不编造会话 id**，台账留空是诚实的）。
3. **收尾环不新建下一环会话**：下一轮是**新链**（`status=running` 只接受人起），此时拉会话会撞上
   「status ≠ running」被迫回写 `blocked` → **会污染刚收官的台账**。故只留立项文档 + 交接件，交人起链。
4. **接力 prompt 不落盘**：按 AGENTS.md「文档分工」（用户 2026-11-10 定）—— 接力 prompt **会话内直出**，
   仓内既有的 `prompt-*.md` 是历史遗留、不提交、不再新增。

---

## 六、下一链立项

**下一链 = `docs/plan-relay-next2.md`**（4 环，`max_stages=4`）：

| 环 | 主题 |
|---|---|
| 1 | **取证与候选裁定**（产品码零改动）：① 达笔整组拖拽的 UI 面（`Us()` 调用点 + 分组徽标 pointer handler，**须全量扫渲染层 chunk**）；② 达笔 panel session 是否持久化 tab **顺序**；③ 拖拽插入线的绘制实现 |
| 2 | 实施（范围由 stage 1 裁定；默认预案 = 整组拖拽 UI 接 `moveGroupInOrder`，落点作为**第四条独立通道**） |
| 3 | 验证与门禁（**改 IPC 契约 ⇒ 必须全量 L1 run184** 与 run183 = 3076/0/3 对拍；浏览器线剩余候选再评估） |
| 4 | 收尾与交接 |

**已被证伪 / 不做的候选**（沿用浏览器线台账，避免重复逆向）：
达笔书签**导出**（全量 362 个 js 零命中）、书签**复制链接**、达笔 `other` 根的 UI 入口（仅存储层）、
达笔**明文密码存储页**（`browser-passwords-*.js`，安全红线，不做）。

---

## 七、下一轮怎么起（**人工动作**）

```powershell
# ① 归档本链台账（必须「移走」而不是复制：start-relay.ps1 只在台账文件不存在时才 bootstrap）
Move-Item docs\relay.json docs\relay\ledger-archive-2026-11-28-phase148chain.json
# ② 人起新链（status=running 只能由人起）
pwsh -NoProfile -File docs\relay\start-relay.ps1 `
  -Target "工作台标签排序线收官" -MaxStages 4 -PlanDoc docs\plan-relay-next2.md
```

- 下一链 stage 1 的取证目标写在 `docs/plan-relay-next2.md` Stage 1；
- 下一链的交接件在本环产出：`handoff-ecclaw-phase149-final-2026-11-28.md`。
- **不新建下一环会话**（理由见 §五.3）。
