# 台账 stage 身份与 session 身份解耦缺陷 · 诊断与修复（2026-12-09）

> 移交方：ecclaw 项目（C43 链 `relay-chain-20261209-090622` 环 2 现场取证）
> 承接：`reports/duplicate-respawn-bug-report-2026-12-08.md`（B43 重复起环修复 `850b78f`）
> 本报告只讲**一个**新缺陷：**台账把「一个 stage」记成了「两个 session」**。

## 0. 一句话结论

C43 环 2 报「又启动了两次」= **表象（同一 session 的 auto-compact 续跑）+ 真缺陷（台账双身份）**：

- **进程侧证明驱动只起了一次环**（supervisor → relay-spawn → sidecar，单一 `--session-id`）；三次「启动」是 cc-haha 面板把
  **auto-compact 续跑**渲染成的新会话。
- **真缺陷**：环被 429 打断后换 id 重启时，台账的 `stages[i].session_id` **在现有 patch 键下无法改写** ⇒ 同一 stage 同时挂着
  死 session 与活 session 两个身份，任何按 stage 归组的视图都会显示两遍。
- 已在 ecclaw 落地修复：新 patch 键 `stage_session_id` + doctor 机检 `stage_session_mismatch`；上游化是**纯增量 76 行**。

## 1. 现象与证据链（C43 环 2 现场，2026-12-09 10:02–10:35）

### 1.1 表象：三次「启动」= auto-compact 续跑，不是重复起环

| 证据 | 实测 |
|---|---|
| 进程树 | 全仓只有 **一条** ecclaw 链：`relay-supervisor.cjs -SessionId 8efc4816…`（PID 97576，10:02:08）→ `relay-spawn.ps1`（62612）→ `claude-sidecar… cli --session-id 8efc4816… --model MiniMax-M3.1-Flash`（898976，10:02:13）。**无第二个 stage-2 sidecar** |
| transcript | `~/.claude/projects/F--soft-00selfmade-ecclaw/8efc4816….jsonl` 内：1 条初始 PROMPT（10:02:38）+ **3 条** `This session is being continued from a previous conversation that ran out of context`（10:06:02 / 10:09:49 / 10:16:52）—— 三次压缩后的**同 session 续跑**，摘要由模型自己写 |
| 是否重复起环 | transcript 内 `relay-supervisor` / `relay-spawn` 命中 9 行，**全部是 type=user**（初始 prompt + 目录列表工具结果 + 3 条压缩续跑），**没有任何 assistant tool_use 调过 supervisor** |
| 驱动自身 | `relay-supervisor.cjs` 只在 `verdict.action === 'recovered'`（首跑因缺锁退出且 consumer 接管）才跑第二次驱动；本次带 `-AdoptLock`、首跑 exit 0 ⇒ **不可能二次起环** |

⇒ **判据**：session id 唯一 + 进程树唯一 + transcript 里的 CONTINUE 条数 = 压缩次数 ⇒ 「看起来启了 N 次」= 压缩次数，**不是**起环次数。

### 1.2 真缺陷：台账里 stage 2 有两个 session 身份

| 字段 | 修复前（10:05 实测） | 修复后（10:2x 实测） |
|---|---|---|
| `stages[2].session_id` | `41881b03-…`（**已死**：首次启动撞 429 额度块） | `8efc4816-…`（活） |
| `next_session_id` | `8efc4816-…`（活） | `8efc4816-…`（活） |
| `sessions[]` | `[aa1bbe60(环1), 41881b03(环2首启·死)]` —— **活 session 不在轨迹里** | `[aa1bbe60, 41881b03, 8efc4816]`（死 attempt 留档 + 活 session 登记） |
| doctor | 无该检查 ⇒ 静默 | `DANGLING … reason=stage_session_mismatch` ⇒ **exit 3 / findings=1** |

**为什么这不是小事**：stage 2 结束时提交 `stage_done`，rule 5 会按 `stages[2].session_id` 登记会话 ⇒ **会把死 session 登记成「跑完 stage 2 的那个」**，
而 `next_session_id`（活 session）永远进不了轨迹。台账从此自相矛盾。

### 1.3 复现路径（最小化）

1. 环 N 起跑（`stages[N].session_id` = S1，`next_session_id` = S1）。
2. S1 被 429 / 被杀 / 管道挂死 ⇒ 侧车残留 transcript 占死 S1（残留**不许删**，红线）⇒ 必须换 S2 重启。
3. 操作者只把 `next_session_id` 改成 S2（**现有规程只有这一步**）⇒ `stages[N].session_id` 仍是 S1。
4. ⇒ stage N 有两个身份 ⇒ 视图显示两遍 + rule 5 登记错 id。

## 2. 根因

### 2.1 stage 身份与 session 身份之间没有任何绑定关系，且**无处可写**

`stages[i].session_id` 的语义是「跑这个 stage 的 session」，但**没有任何 patch 键能改写一个仍在跑的 stage 的这个字段**：

| patch 键 | 能否表达「活 stage 换了 session」 | 原因（实测源码行） |
|---|---|---|
| `stage_fields` | **不能** | 只在与 `stage_done` 同包时生效，否则 `stage_fields_without_stage_done` 拒绝（`relay-ledger.ps1:607`）；而 `stage_done` 会把 stage 关闭（`:636`）—— 对「活着的 stage」是错的操作 |
| `stage_done` | 不能 | 语义是关 stage |
| `sessions_append` | 不能 | 只追加会话轨迹，**不改 stage 归属**（`:740` 的 append 对） |
| `next_session_id` | 不能 | 只改顶层指针，不碰 stage 条目 |
| `append_stage` | 不能 | 会**再加一个** stage ⇒ 变成两个 stage 2（更糟） |

⇒ **规程层面必然欠账**：操作者被迫用「只改顶层指针」这种不完整操作凑合，缺口被静默吞掉。

### 2.2 rule 5 把「陈旧但非空」的 id 当真相

提交时的会话轨迹登记（`relay-ledger.ps1:649-699`）：`session_id = stages[i].session_id`；**只有它为空时**才回退到 `next_session_id`。
⇒ 一旦 stage 条目里留着一个**死的** id，轨迹就会登记死 id，而活 id 被永远跳过（实测：`LEDGER_SESSION_ALREADY_REGISTERED session=8efc4816…` 只在**先重绑**之后才对）。

### 2.3 doctor 此前查不出这一类分叉

原有 doctor 有 `dead_pointer`（`next_session_id` 挂在非 running 链上）、`duplicate_stage_id`、`beyond_stage_cap`、`stage_id_missing`，
**没有**「running 链的 current stage 的 `session_id` 与 `next_session_id` 不一致」这一条 ⇒ 缺陷全程静默，链照跑、台账照错。

### 2.4 与 B43（`850b78f`）的关系：**B43 让这个缺陷从偶发变成必然**

B43 的在飞台账以 **stage + session 双幂等键**机械拒绝同 stage 二次起环（`FAIL reason=stage_already_spawned`）。
这让「同 stage 换新 id 重启」成为**设计内的常规路径**（而且是唯一合法路径，因为旧 id 被侧车占死）。

但台账层没有表达「重启」的能力 ⇒ **每发生一次合法重启，就永久制造一个 stage 双身份**。
⇒ 两处必须同批修；**B43 单独上线会把台账分叉变成常态**。

## 3. 修复（ecclaw 已落地并验证，commit `848971d`）

### 3.1 新 patch 键 `stage_session_id`（`docs/relay/relay-ledger.ps1`）

语义：**只把「正在跑的 stage」重绑到「真正在跑它的 session」**，不关闭 stage、不改写已 `done` 的 stage。

- 目标 stage = `current_stage` 指向的那个（不接受指定别的 stage ⇒ 无法用重绑去篡改历史）
- 前置：链必须 `status=running`；目标 stage 不得 `done`；新 id 必须是 UUID
- 拒绝路径（实测均 exit 2）：
  `stage_session_id_invalid` / `stage_session_rebind_not_running` / `stage_session_rebind_closed_stage` /
  `stage_session_id_unchanged` / `stage_session_id_in_use`（该 id 已属别的 stage）
- 落库：`LEDGER_STAGE_SESSION_REBOUND stage=2 before=… after=…`
- append-only 校验同步放行：验证循环对 `$rebindIndex` 这一条 stage 允许改 `session_id`（其它键照旧全查）

### 3.2 doctor 新增机检

`DANGLING stage=<n> session_id=<dead> next_session_id=<live> reason=stage_session_mismatch`（running 链才判，exit 3）
⇒ 重启窗口内台账**自报**分叉，不再靠人眼比对。

### 3.3 上游化路径：**纯增量**

实测：补丁**前** `ecclaw/docs/relay/relay-ledger.ps1` 与 `agentask-relay/device/relay-ledger.ps1` **逐字相同**（903 行 / 45,524 B），
本次补丁后差异 = **+76 / -2** ⇒ 移植到 `device/relay-ledger.ps1` 与 `tool/templates/relay-ledger.ps1`（上游惯例：device/ 逐字镜像）
是机械复制，无语义分歧。

### 3.4 顺带修正的第二处漂移：模型 id 的**三处副本**

| 位置 | 修复前 | 修复后 |
|---|---|---|
| `docs/relay/relay-runtime.json` → `spawn_command` | `-Model auto`（在 MiniMax provider 上必 400：sidecar 只认当前激活 provider 的 model id） | `-Model MiniMax-M3.1-Flash`，并在 `model_ruling_2026_12_08` 追加「2026-12-09 实施层取代说明」（**主条款不变**：链环跑交互会话的模型；换 provider 需重新同步） |
| `tools/relay-wiring-check.cjs` | 把 `'-Model','auto'` **写死**在期望参数里 | 改为取**模板自身**的 model token（prompt 与模板的漂移仍由 render check 兜住）⇒ 少一处需要人肉同步的副本 |
| 台账 `docs/relay.json` → `model_policy.preferred` | `"minimax/MiniMax-M3"`（**provider 限定写法，sidecar 不认，照抄会 400**） | 未改（人工裁决项），但**必须登记**：2026-12-08 报告 §4.10 方案 I 的「`-ModelFrom ledger` 读 `model_policy.preferred`」若实施，先规范化该字段 |

效果：接线检查由**红**（`render_mismatch` + `spawn_command_args_mismatch`）转**绿**（`WIRING_CHECK action=ok checks=12`）——
这正是 C43 环 4 门禁要过的 `wiring-check 12`。

## 4. 验收判据（可执行，均已实测）

| # | 判据 | 实测 |
|---|---|---|
| 1 | 重启窗口内 doctor 报 `stage_session_mismatch` | exit 3 / `findings=1` |
| 2 | 重绑后 doctor 干净 | exit 0 / `findings=0` |
| 3 | 负例三条拒绝（非法 uuid / 链非 running / id 已属别的 stage） | 均 exit 2，reason 各自正确 |
| 4 | 回归：link 完成 patch（`stage_done` + `bump_current_stage` + `next_session_id`）仍能提交，且会话轨迹登记的是**活** session | commit exit 0 / `LEDGER_SESSION_ALREADY_REGISTERED session=8efc4816…` |
| 5 | 环 4 门禁 `wiring-check 12` | `action=ok checks=12` |

## 5. 正确的「环被 429 打断后重启」SOP（本次血泪，请写进家规）

1. **换全新 uuid**（旧 id 被侧车占死；残留 transcript / session-env **不许删**）。
2. **台账一个 patch 内**写 `next_session_id` **和** `stage_session_id`（CAS：先 `-Action status` 取 sha → `-DryRun` → commit）。
3. **prompt 两处** id 同步（`RELAY_SESSION_ID=` 行 + 交接命令里的字面 id），UTF-8 无 BOM 等长替换。
4. **起环命令**的 `-Model` 用**当前激活 provider 的真实 model id**（不是 `auto`）。
5. **doctor 复核**：`stage_session_mismatch` 必须为 0 才算重启完成。
6. **notes_append** 记一句「attempt 1 因 429 中止、attempt 2 换 id」—— 死 attempt 留在 `sessions[]` 轨迹里，不许抹掉。

## 6. 建议的上游动作（需人工裁决，未代劳）

1. 把 §3.1 / §3.2 的补丁镜像进 `device/relay-ledger.ps1` 与 `tool/templates/relay-ledger.ps1`，并跑上游 `scripts/selftest.ps1`
   与 `MANIFEST.txt` 校验（本次**未**代为提交上游：上游有独立发布纪律与 B 编号）。
2. 决定 `model_policy.preferred` 的口径：是「偏好名」还是「可直传 sidecar 的 model id」；若要落地 2026-12-08 报告 §4.10 方案 I，
   必须先消掉 provider 限定写法。
3. **B43 与本补丁应作为一个整体发布**：B43 单独上线 ⇒ 每次合法重启都把 stage 永久裂成两个 session 身份。

## 7. 附：本次没做、也不该由链环做的事

- 未删任何残留 transcript / session-env（红线）。
- 未改 `docs/relay/relay-runtime.json` 的**裁决主条款**，只改实施层取值并追加取代说明（`relay-runtime.json` 在 C43 计划文里是**链环无权改**的人工项；
  本次由监督会话按用户「检查是否存在 bug，并进行纠正」的指令执行，单独提交 `848971d`，与链环写集物理隔离）。
- 未动环 2 的写集（10 套 suites + 合成夹具仍在由环 2 自己产出，transcript 持续增长中）。
