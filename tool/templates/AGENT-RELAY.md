# 无人值守接力协议 · AGENT-RELAY.md

> **用法**：把本文件放进目标仓库 `docs/agent-relay.md`，再把 §7 那 6 行贴进仓库 `AGENTS.md`。
> 此后项目里的 Agent 自己完成「阶段收尾 → 落盘交接 → 开新会话 → 投递接力 Prompt」，
> 你只需要说一次「按 <计划文档> 起接力链」，之后不需要人在场。
>
> 本协议自包含：所有路径都是**仓库相对路径**，不含任何机器绝对路径，可直接搬进任意项目。

---

## 1. 文件契约（链的三条腿）

| 文件 | 角色 | 谁写 |
|---|---|---|
| `docs/relay.json` | **唯一进度真相**（状态机） | 每一环收尾时回写 |
| `docs/plan-*.md` | 目标 + 阶段拆分 + 人工验收点声明 | 起链前由人或首环写 |
| `docs/handoff-*.md` | 每阶段结论与证据，逐字编号续编 | 每一环写自己的那一节 |

铁律：**`relay.json` 不存在或 `status != "running"` ⇒ 不得开新会话。**
链上任何一环都不许把进度写进对话冒充落盘；不许依赖 `~/.minimax/.../task-state/LATEST.md`
（那是 agent 级共享交接卡，任何其它会话的 Stop Hook 都会覆写它，内容可能完全不属于本链）。
台账的回写只许走写闸门 `docs/relay/relay-ledger.ps1`：裸写整文件可能静默覆盖别环的追加，
下一环的 CAS 会把它判成冲突（`exit=3`）—— 那正是设计意图，不是故障。

### relay.json 骨架

```json
{
  "schema": "mcode-relay/1",
  "updated_at": "<ISO8601>",
  "status": "running",
  "goal": "<一句话目标>",
  "plan_doc": "docs/plan-xxx.md",
  "workspace_dir": "<仓库绝对路径，起链时填一次>",
  "auto_relay": true,
  "max_stages": 12,
  "current_stage": 1,
  "chain_started_at": "<ISO8601>",
  "stop_conditions": [
    "status 变为 blocked 或 done",
    "命中 plan_doc 声明的人工验收点（提交/发布/删数据/付费/不可逆）",
    "同一阶段连续两轮无实质进展",
    "current_stage > max_stages with every stage done -> status=done (chain complete)",
    "current_stage > max_stages with an open blocked_on item -> status=blocked",
    "存在未终态的后台任务",
    "死环（dead link）：当前阶段的会话已死且没有回写（看门狗判 DEAD / doctor 判 DANGLING stage_session_dead）-> 收尾并 status=blocked"
  ],
  "stages": [
    { "id": 1, "title": "", "deliverable": "", "acceptance": "", "status": "pending", "session_id": null }
  ],
  "sessions": []
}
```

---

## 2. 每一环的四步义务（顺序不得颠倒）

任一环（含首环）在本轮内必须走完：

1. **读** `docs/relay.json` + `plan_doc`。校验：`status=="running"`、`current_stage <= max_stages`、
   自己负责的阶段号 == `current_stage`。任一不符 → 跳到第 4 步停链分支，**不得**新建会话。
2. **只做** `current_stage` 这一个阶段，做到其 `acceptance` 判据成立**并亲自跑出证据**为止。
   工具调用超过 40 次仍未收敛 → 停下，如实写「未完成」，走第 4 步。
3. **收尾三件事**：
   - 3.1 结论落盘 `docs/handoff-*.md`：含相对仓库根的指针、**已验证 / 推断 / 未验证** 三档、证据路径；
   - 3.2 回写 `docs/relay.json`：**只许通过写闸门 `docs/relay/relay-ledger.ps1`，禁止裸 `Set-Content` / 手工编辑**。
     配方（四步，缺一不算提交）：
     ① `pwsh -NoProfile -File docs\relay\relay-ledger.ps1 -Action status` → 记下输出里的 `sha256=<64hex>`；
     ② 写一个**纯 ASCII** 的 patch 文件表达意图，本环常用
     `{"stage_done":<阶段id>,"sessions_append":["<本环会话ID>"],"bump_current_stage":true,"next_session_id":"<下一环ID或null>"}`
     （键只有 11 个：`stage_done` / `stage_fields` / `append_stage` / `sessions_append` / `notes_append` /
     `ledger_docs_append` / `blocked_on_append` / `set_status` / `bump_current_stage` / `next_session_id` /
     `stage_session_id`；
     未知键直接 `exit 2`，防拼错静默失效；`*_append` 去重后追加 ⇒ 同环重跑幂等）；
     **会话流水由闸门兜底**：`stage_done` 提交时闸门自己把本环会话 ID 登记进 `sessions[]`
     （先取 `stages[N].session_id`；没有就取台账里的 `next_session_id` —— 那正是当前在跑的这一环，
     **但只在链仍是 `running` 时回落**：`blocked` / `done` 的链上 `next_session_id` 是遗留值，
     再登记就等于让停掉的链条继续显得活着，闸门改为回显
     `LEDGER_SESSION_SKIPPED stage=… reason=chain_not_running status=…` 且不动 `sessions[]`），
     只追加、不改写、已登记过的不重复 ⇒ 忘了写 `sessions_append` 也不会留下空会话流水
     （回显 `LEDGER_SESSION_REGISTERED session=… stage=… source=…`；两个来源都没有时回显
     `LEDGER_SESSION_SKIPPED reason=no_session_id`，**不编造**会话 ID）；
     **`next_session_id` 按「键在不在」处理**：键缺省 = 不动；键存在但值为 `""` / `null` = **清空**
     （回显 `LEDGER_NEXT_SESSION_CLEARED before=… after=(empty)`），停链配方就靠这一条把旧 id 真正撤掉；
     非空 = 写值（回显 `LEDGER_NEXT_SESSION_SET after=…`）；
     ③ 加 `-DryRun` 先验一次（`LEDGER_DRYRUN_OK`，不写盘、不留锁文件）；
     ④ `-Action commit -Patch <p.json> -ExpectSha256 <第①步的sha>` 正式提交。
     闸门内部保证五件事：**独占写锁**（`docs\relay\.ledger.lock`，`FileMode.CreateNew`，被占 5s 超时、
     陈旧锁 30s 后接管）、**CAS**（sha 在锁外比一次、锁内再比一次，陈旧视图必被判死）、
     **只追加不变式**（`stages`/`sessions`/`notes`/`ledger_docs`/`blocked_on`/`human_checkpoints`/`stop_conditions`
     只许增长、别人的条目逐字保留，改写别人的 stage 条目判死）、**写后回读**（同卷 tmp + 原子 move，再回读逐字比对）、
     **会话流水兜底**（`stage_done` 自动登记本环会话 ID，只追加不重复，见上）。
     这就是「重读盘再合并」的机制化：2026-11-24 实测第 3 环读到比第 2 环最终落盘更早的台账，
     那种跨会话竞态现在由 CAS 判死，不再靠自觉。
     退出码：`0` 已提交（回显 `LEDGER_COMMITED before= after=`，`before` 必须等于你传的 sha）；
     `2` 参数/patch 键/意图非法（含 `missing_expect_sha256`、`stage_fields_not_an_object`、
     `append_stage_status_not_allowed`、`bump_current_stage_not_a_boolean`、`ledger_paths_not_supported_for_action`）；
     `3` `cas_conflict` 或不变式违反（另含 `ledger_unreadable` / `writeback_failed`）；
     `4` 写锁超时；`5` patch 不可解析。
     三条形状硬规矩：① `stage_fields` 必须是**对象**，字符串 / 数组一律 exit 2（否则它会被当成一个
     名为 `Length` 的字段写进阶段）；② `append_stage` 只能声明 `pending`，自带 `status:"done"` 一律 exit 2
     （否则绕过「每个阶段必须由自己的 stage_done 关掉」那条守卫）；③ `bump_current_stage` 必须是 JSON
     **布尔**，字符串 `"true"` 不算数（exit 2）。`append_stage` / `*_append` 的负载按原样落盘：对象仍是对象，
     不会被压成字符串；台账缺某个数组时追加**不会**往里写 `null`。
     拿到 `3 cas_conflict` 的**唯一正确动作**：重新 `-Action status` 取新 sha、按新台账重建 patch、再试一次；
     仍冲突就按第 4 步走停链分支，**绝不允许**改用裸写绕过闸门。判据：`exit=0` 且回显里自己的署名已入列。
   - 3.3 按运行时起下一环：**链内起环的运行时（MCode / OpenClaw）必须先过交接闸门**
     （`prespawn` → 起下一环 → `verify -Nonce`，配方见 §10.7）：不取 permit 就起环 = 开了第二个写者；
     Claude Code / Codex CLI 由 `relay-spawn.ps1` 驱动起环，驱动自己完成交接（见 §10）。
4. **停链分支**：需要人工验收 / 缺权限 / 连续两轮无进展 / 已达 `max_stages` / 全部完成
   → 同样走 3.2 的闸门写 `status`：**全部阶段完成且 `blocked_on` 无未结项 ⇒ `done`**
   （`current_stage > max_stages` 是完成信号，不是故障），其余停链原因 ⇒ `blocked` + `blocked_on_append` 写明缺什么
   —— `set_status` 只接受 `pending` / `done` / `blocked`（其余值 `exit 2 status_not_allowed`），`running` 是人类专属（会话身份提交会判死）；
   `done` 还要求**所有** `stages[].status` 都是 `done`，否则 `exit 3 status_done_but_stages_open open_stages=…`；
   `blocked` 还要求 `blocked_on` 非空（同一 patch 里 `blocked_on_append` + `"set_status":"blocked"` 合法），
   否则 `exit 3 status_blocked_without_blocked_on` —— 状态必须与阶段表、停链原因互相印证，
   在回答里说明，**不得**新建会话；`blocked` 的等人介入，`done` 的如实收尾。

**链条能自转的唯一支点 = 每一环都执行了 3.3。任何一环漏写，链当场断。**

---

## 3. `session_create` 调用配方（MCode 运行时专用）

> 本节只适用于 **MCode** 运行时（内置 `session_create` 工具）。Claude Code / Codex CLI / OpenClaw
> 没有这个工具，它们的起环方式见 §10；家规块 §A.5 会按安装时的 `-Runtime` 注入对应起环规则。

调用形状（MCode 桌面端 / 本机运行时实测，2026-11-28 三次真跑）：

```text
mcp_invoke(
  tool_name = "session_create",
  arguments = {
    "agent_name": "me",
    "title": "relay-<NN>of<MM>-<阶段短名> [<relay.json.chain_tag>]",
    "workspace_dir": "<relay.json.host_workspace_dir，必须与 project_list 某一项的 workspace_dir 逐字相等；老台账没有这个字段时取 relay.json.host_project，同值>",
    "content": "<§4 的接力 prompt 正文，把 <N> 换成 <N+1>>"
  }
)
```

- 返回 `ok:true` 且 `turn.mode:"activated"` ⇒ 新会话**已自动开跑**，不需要人在场点发送。
- **只传 `workspace_dir`，禁传 `project`**（2026-11-28 实测）：`project` 的值会被宿主**小写化**后再去查项目行，
  查不到就**新插一行**——链于是落进侧栏里另一个（几乎是空的）项目，还多一次要人确认的建项目。
  `workspace_dir` 传注册行原文时，宿主直接命中**既有那一行**（同一个 project_id），不新建、免确认。
- `workspace_dir` 的值**必须先在 `project_list` 里逐字找到**（等于某个项目的 `workspace_dir`，大小写逐字相同）。
  找不到 ⇒ **写 `blocked`，绝不回退传 `project`**：回退等于给这个仓库新建一个项目行。
- `workspace_dir` 必须是**反斜杠绝对路径**（正斜杠会被静默丢弃）。
- 若新会话的 `location.workspace_dir` 落到了 `...sessions\<sid>\workspace` 之类的私有临时目录，
  说明 `workspace_dir` 没被解析到 ⇒ 这一环等于没接上，写 `blocked` 重投，**不要补传 `project`**。
- 注意 `mavis` 的 `session create` 子命令不存在（报 `SESSION_CREATE_MOVED`），必须走 tool_search + mcp_invoke。

---

## 4. 接力 prompt 正文（第 N 环，N ≥ 1 通用）

```text
你在无人值守接力链的第 <N> 环，只做这一个阶段，不要向人提问。

0. 仓库根见 relay.json.workspace_dir；会话 cwd 不一定是它（host_project_mode=parent 时跑在父目录），
   所以一切路径写绝对路径、git 一律 `git -C <repo>`。先读 docs/relay.json 与 docs/agent-relay.md（本协议），再读 relay.json.plan_doc。
1. 校验 relay.json：status 必须为 running、current_stage 必须等于 <N>、<N> 不得大于 max_stages。
   任一不符 → 按 §2 第 4 步停链，不得新建会话。
2. 只做 current_stage 阶段，做到 acceptance 判据成立并跑出证据；工具调用 >40 次未收敛就停下写「未完成」。
3. 收尾三件事（顺序不得颠倒）：
   3.1 结论落盘 docs/handoff-*.md（续编现有编号，不新建跨项目指针）；
   3.2 回写 docs/relay.json：一律走闸门 `docs/relay/relay-ledger.ps1`
      （status 取 sha -> 写 patch -> commit -ExpectSha256），禁止裸写整文件；
   3.3 先过交接闸门，再开下一环：
       3.3a 跑 `pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action prespawn -Stage <N>`，
             只认它打印的 `SPAWN_PERMIT ok nonce=<16 位>`；被拒（exit 3/5/6）就**不起环**，
             走第 4 步写 blocked 并汇报。
       3.3b 调 session_create 开下一环：workspace_dir 沿用 relay.json.host_workspace_dir（老台账没有这个字段时取
             relay.json.host_project，两者同值；先在 project_list 里逐字确认，大小写逐字相等），**禁传 project**；
             title="relay-<NN>of<MM>-<阶段短名> [<chain_tag>]"，content 用本段正文、
             <N> 换成 <N+1>，并要求下一环完成后把 relay.json 的 sessions[] 追加其自身会话 ID。
             匹配不到 workspace_dir ⇒ 写 blocked，不得回退传 project。
       3.3c 把 nonce 写进下一环 prompt 的第一句，并要求下一环**第一件事**就是
             `pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action verify -SessionId <它自己的会话 id> -Nonce <nonce>`。
4. 命中停链条件（提交/发布/删数据/付费/不可逆、缺权限、无进展）：
   写 blocked（blocked_on 写明缺什么）并汇报，不得新建会话。
   全部阶段完成（current_stage > max_stages 且 stages 全 done）⇒ 写 done，同样不建会话。
5. 回执条款：你的结果会被运行时自动回传给创建你的会话并唤醒它。若你本轮开头收到的
   是**下游会话的回执消息**（形如 STAGE-<N+1> RECEIVED），而不是新指令：
   只输出一行 `STAGE-<N> RECEIVED|<下游 session id>` 后立即结束本轮，
   不得调用任何工具、不得重做阶段工作、不得再建会话。
6. 纪律：中间产物写文件、对话只留指针与结论；不得伪造验收证据；
   具体值（口令/令牌/ID/哈希）必须当场回读文件并给出长度 + sha16 前 16 位 + 尾部 4 字符。
```

---

## 5. 成本口径（必须按双份算）

实测：子会话完成后会**自动**把结果 `session send` 回创建者会话，这条回传会让上一环再跑一轮 agent 循环
（这是运行时契约，prompt 禁不掉）。所以

> **每推进一环 ≈ 新会话 1 轮 + 父会话被唤醒 1 轮。**

`max_stages` 和额度预算按 `2 × 阶段数` 估。§4 第 5 步的回执条款就是为了让「被唤醒的那一轮」退化成一行的空转，
避免旧会话把回执当新任务重跑。

---

## 6. 安全边界（不可协商）

- 需要人工验收的动作（提交、推送、发布、部署、删数据、付费、改用户线上配置）**一律停下写 `blocked`**，
  绝不自接力。
- 禁止跨项目目录读别人的交接卡；禁止把密钥/令牌写进任何落盘文件。
- 本轮结束前不得留未终态后台任务，否则会出现无人认领的唤醒。
- 链上任何一环若发现 `relay.json` 与仓库实际状态矛盾，以**仓库实际内容**为准，写 `blocked` 等人。

---

## 7. 贴进 `AGENTS.md` 的那 6 行

```markdown
## 无人值守接力链

- 本项目遵循 `docs/agent-relay.md`。任何会话开始工作前，先看 `docs/relay.json`。
- 若 `docs/relay.json` 存在且 `status == "running"`：本轮必须按 `docs/agent-relay.md` §2 推进
  `current_stage`，并在收尾时按 §3 自行 `session_create` 接力下一环（**必须显式传 workspace_dir=<relay.json.host_workspace_dir>，禁传 project**）。
- 若不存在或 `status != "running"`：正常干活，不要擅自起链。
- 起链只能由人的明确指令触发（如「按 docs/plan-xxx.md 起接力链」），不得自我起链。
```

> **为什么要同时写进 AGENTS.md**：`AGENTS.md` 是否被自动注入到新建会话，取决于运行时与项目识别方式，
> 不保证。所以 §4 的接力 prompt 里**显式要求读 `docs/agent-relay.md`**——这样无论注入与否，
> 只要工作区指向仓库，协议就一定拿得到。AGENTS.md 那段的作用是让**人在新会话里随口说一句**
> 也能接上链，以及防止有人误起链。

---

## 8. 计划文档解析链（`device/start-relay.ps1`）

启动器要知道「本轮推进哪份计划」。它按**固定优先级**解析，**绝不**为了起链而创建计划文档 —— 计划内容属人工验收点（§6），装置只负责找到它。

| 优先级 | 来源 | 采用条件 | 回显 `source=` |
|---|---|---|---|
| 1 | `-PlanDoc <路径>`（相对或绝对均可） | 非空即采用（存在性同样在下一步统一校验） | `argument` |
| 2 | 台账 `plan_doc` | 非空即采用（存在性在下一步统一校验） | `ledger` |
| 3 | 探测 `docs\plan-*.md`、`docs\plans\*.md`、`docs\superpowers\plans\*.md` | 恰好一个命中 | `probe` |

四种情形的固定行为：

1. `-PlanDoc` 指向不存在的文件 ⇒ `FAIL reason=plan_doc_not_found path=...`，**`exit 2`**（拒绝起链，不建空文档）。
2. 台账 `plan_doc` **为空**（或压根没有台账）⇒ 静默继续走探测，**没有额外警告**。
   台账 `plan_doc` **非空但文件不存在** ⇒ 走第 1 条同一个出口：`FAIL reason=plan_doc_not_found ... source=ledger`，
   **`exit 2`**。也就是说存在性只有一处校验，来源只影响回显的 `source=`。
3. 探测命中**多个** ⇒ **不拒绝起链**：取 `LastWriteTime` 最新的那个，同时打
   `WARN plan_doc_ambiguous candidates=N picked=... by=newest_mtime pass_-PlanDoc_to_disambiguate`，
   回显 `source=probe_newest_of_N`。理由：陈旧计划副本与历史留证常同时存在，卡死整条链的代价远高于选错一次；
   警告把选择权交回人工，下一跳用 `-PlanDoc` 显式消歧即可。
4. 探测**零命中** ⇒ `FAIL reason=plan_doc_missing`（附三条探测路径与 `pass -PlanDoc` 提示），**`exit 2`**。

退出码口径：计划解析失败 = `2`；台账闸门拒绝 = `3`；取锁失败 = `4`（§2 的闸门表说的是**回写**闸门，别混）。
计划解析排在并发闸门**之后**、取锁**之前**，所以闸门拒绝时台账原样保留、锁也没取。闸门各拒绝情形的机器可见判据：

| 情形 | 判据行 | 退出码 |
|---|---|---|
| 台账存在但 `ConvertFrom-Json` 失败 | `FAIL reason=ledger_unparsable path=...` | `3` |
| 台账存在但结构无效（`status` 缺失，或不在 running·pending·done·blocked 内） | `FAIL reason=ledger_shape_invalid path=... status=... allowed=running,pending,done,blocked` | `3` |
| 台账的 `max_stages` / `current_stage` 不是整数（阶段上限无法比较） | `FAIL reason=ledger_stage_cap_unknown path=... current_stage=... max_stages=...` | `3` |
| 有阶段 `in_progress`（一人一棒被占） | `CONFLICT stage=... session=... status=in_progress` + `FAIL reason=stage_in_progress rule=one_writer_per_project` | `3` |
| `status=running` 且 `next_session_id` 非空 | `FAIL reason=chain_already_running next_session_id=...` | `3` |
| `status=running` 且 `current_stage >= max_stages`（触顶：末阶段已跑完却没人翻终态；**也可能还有阶段没跑**） | `FAIL reason=chain_at_stage_cap ... stages=<id:status,...\|none> all_done=<true\|false\|unknown>` + HINT 按形态三选一：`all_stages_done_but_status_running`（全 done，可提交 `{"set_status":"done"}` 收尾）/ `stage_cap_reached_with_open_stage`（还有阶段没跑，**禁止**收尾，先把该阶段跑完或解卡）/ `stage_cap_reached_with_no_stage_records`（台账里一条阶段记录都没有，完成性无法证明，先补记录）。显式传 `-AutoFinalize` 时启动器只在「全 done」形态替你收尾：内部调 `relay-ledger.ps1 -Action commit`（先 status 取 sha256、写后回读），成功打 `AUTO_FINALIZED status=done before=<sha> after=<sha>` 并把 HINT 换成 `chain_closed_by_auto_finalize`；失败只打 `WARN auto_finalize=failed reason=...`、台账不动。默认关闭，`-DryRun` 只打 `DRYRUN skip=auto_finalize`，退码始终 `3` | `3` |
| `status=done` 且 `current_stage >= max_stages` | `FAIL reason=chain_exhausted ...` + `HINT=start a fresh chain...` | `3` |
| `status=blocked` | `FAIL reason=chain_blocked blocked_on=...` + `HINT=blocked chains need a human decision first; do not silently resume.` | `3` |
| 无台账 | `OK ledger_absent path=... (will bootstrap)` | 继续 |

计划解析成功行固定为 `OK plan_doc=<相对路径> source=<来源> bytes=<N>`；`-DryRun` 时打 `DRYRUN skip=lock_acquire skip=ledger_bootstrap skip=prompt_write`。

前置校验排在计划解析**之前**，闸门脚本缺失与取锁排在**之后**，四者的失败字面量固定：

| 情形 | 判据行 | 退出码 |
|---|---|---|
| 工作区路径不存在 | `FAIL reason=workspace_missing path=...` | `2` |
| 工作区存在但不是 git 仓库 | `FAIL reason=not_a_git_repo path=...` | `2` |
| 非 `-DryRun` 且回写闸门脚本 `relay-ledger.ps1` 缺失 | `FAIL reason=ledger_gate_missing path=...`（附 `re-run install-relay.ps1`） | `2` |
| 锁脚本 `relay-lock.ps1` 缺失 | `FAIL reason=lock_script_missing path=...`（附 `re-run install-relay.ps1`） | `2` |
| `-MaxStages` 不是整数或不在 1…1000 | `FAIL reason=max_stages_invalid value=...` | `2` |
| `-TtlSeconds` 不是整数或不在 0…86400 | `FAIL reason=ttl_invalid value=...` | `2` |
| `-Target` 为空 | `FAIL reason=bad_parameter target=empty` | `2` |
| 写接力 prompt 失败（目标目录不可写等） | `FAIL reason=prompt_write_failed path=...`（已释放锁，并回滚本次自举出来的台账） | `2` |
| 取锁失败（透传 `relay-lock.ps1` 的退出码） | `FAIL reason=lock_unavailable exit=N` | `4` |

取锁时启动器固定传 `-Action acquire -Stage 1 -Title 'relay-start' -TtlSeconds <TTL>`，**不传** `-SessionId`、
**不传** `-LockPath`，于是 holder 取缺省值 `start-relay:$PID`。后果：**同一仓库第二次真跑即使台账闸门放行也会 `exit 4`**
——这是「二次起链被拒」的第三种来源（闸门看状态、锁看进程）。只有锁的 TTL 到期才会走 `LOCK_TAKEOVER stale_holder=... kept=...`，
过期锁文件被改名保留而不是删除。

两条易踩的性质：

- 解析结果转成**仓库相对路径**写入 prompt；首环 bootstrap 时同一相对路径写进台账。**台账已存在则 bootstrap 不执行**，
  所以后续跳的 prompt 用「当场解析值」，台账仍留首环登记值 —— 二者可能不同。要把计划文档换位置，
  用 `-PlanDoc` 显式传，或人工改台账；别指望重跑启动器改写台账。
- 计划解析发生在**取锁之前**：因计划问题退出时不会残留 `docs\relay.lock`，无需手工清锁。

---

## 9. 收编项目 `AGENTS.md` 的双判据（`scripts/install-relay.ps1`）

安装器要写目标项目的 `AGENTS.md`，先看托管标记对 `<!-- BEGIN RELAY-PORT -->` / `<!-- END RELAY-PORT -->`：

| 现状 | 动作 | 回显 `AGENTS action=` |
|---|---|---|
| 标记对齐全 | 默认**不动**（保留项目手改）；带 `-Force` 才整块替换 | `present_kept` / `replaced` |
| 标记对存在但块结构定位不出来 | **不动**，也不追加（避免双重托管块），交人工检查标记 | `present_unparsed` |
| 只有单侧标记 | 先 `WARN agents_markers_corrupt stray_marker_removed` 清掉游离标记，再走下面的收编判定 | `adopted` / `appended` |
| 无标记，但项目已有自己的接力节 | 把该节**原地包进**标记对，正文一字不动 | `adopted` |
| 无标记、无接力节 | 末尾追加托管块 | `appended` |

「项目已有自己的接力节」由两个判据**按序**认定（命中即止）：

1. **标题判据** `reason=title`：`(?m)^##\s+.*(?:Relay|接力)` 命中某个二级标题；
   节范围 = 该标题行到下一个 `## ` 标题（或文件末）。
2. **内容签名判据** `reason=content_signature`（标题不命中时才跑）：按 `## ` 切节，逐节统计 11 个特征信号
   （`relay.json` · `relay-lock.ps1` · `start-relay.ps1` · `relay-ledger.ps1` · `AGENT-RELAY` ·
   `ACTIVATION-PROMPT` · `session_create` · `in_progress` · `max_stages` · `next_session_id` · `awaiting_user`），
   命中数 **≥ 4** 的分节算候选：
   - 恰好 1 个候选 ⇒ 收编它，判据串形如 `content_signature count=6 signals=relay.json+relay-lock+...`；
   - **多于 1 个候选 ⇒ 不猜**：打 `WARN agents_relay_section_ambiguous matches=N appended_managed_block review=keep_a_single_relay_section`，
     退回**追加**托管块。宁肯多一节（人一眼可见、可手工合并），也不冒「改错别人项目规则节」的风险。
3. 两判据都不命中 ⇒ 追加。

收编的边界：被收编的节原文**不重写、不改写、不删行**，只在其首尾加上标记对；此后重跑安装默认 `present_kept`，
只有显式 `-Force` 会用最新模板替换标记对内的内容（标记对外的项目原文仍然保留）。
安装器每次都会打一行机读复核判据 `AGENTS_MARKERS begin=<N> end=<N>`：收编成功应当是 `begin=1 end=1`，
出现 `begin=2` 之类即托管块重叠，属于要人工处理的状态，别继续起链。

### 9.1 安装器的参数校验与拒绝原因（B31）

安装器的 `-MaxStages` / `-TtlSeconds` 都是**字符串参数**，解析通过后才使用：写成 `[int]` 时绑定器会先拒掉，
进程以 `exit 1` + 栈信息结束，而安装器的退出码契约是 `{0,2,5}`，里面没有 `1`。非法值一律 `exit 2`：

| 情形 | 判据行 | 退出码 |
|---|---|---|
| `-MaxStages` 不是整数 | `FAIL reason=max_stages_invalid value=... hint=expected_an_integer` | `2` |
| `-MaxStages` 不在 1…100 | `FAIL reason=max_stages_invalid value=... min=1 max=100` | `2` |
| `-TtlSeconds` 不是整数 | `FAIL reason=ttl_invalid value=... hint=expected_an_integer` | `2` |
| `-TtlSeconds` 不在 1…86400 | `FAIL reason=ttl_invalid value=... min=1 max=86400` | `2` |
| `-RepoRoot` 不存在 | `FAIL reason=repo_missing path=...` | `2` |
| 目标目录不是 git 仓库 | `FAIL reason=not_a_git_repo path=...` | `2` |
| `-WorkspaceDir` 不存在 | `FAIL reason=workspace_dir_invalid path=...` | `2` |
| `-Runtime` 不在已知集合 | `FAIL reason=runtime_unsupported runtime=... known=...` | `2` |
| `-AnswersFile` 不存在 | `FAIL reason=answers_file_missing path=...` | `2` |
| `-AnswersFile` 解析失败 | `FAIL reason=answers_file_unparsable path=...` | `2` |
| `-AnswersFile` 一个可用键都没有 | `FAIL reason=answers_file_empty path=...` | `2` |
| `-AnswersFile` 含未知键且一个可用键都没有 | `FAIL reason=answers_file_unknown_keys path=... ignored=...` | `2` |

`answers_file_unknown_keys` 只在**一个可用键都没有**时才拒绝：有可用键但夹带了陌生键时，打
`WARN adaptation_answers_unknown_keys ignored=...` 继续装，陌生键被忽略，不写进 `docs\RELAY-ADAPTATION.md`。

适配问答的确认口径：**8 个键全部答了**才是 `confirmed`，答了一部分就是 `partial`。
`ADAPT answers=... applied=N/8 status=... missing=...` 报实际落地的键数，缺键打
`WARN adaptation_answers_partial applied=N/8 missing=...`；一个都没答时是 `WARN adaptation_defaults_unconfirmed`。
控制台三行分别是 `ADAPTATION_STATUS=pending|confirmed|partial`（确认程度）、
`ADAPTATION_SOURCE=defaults|answers`（来源文件）、`ADAPTATION_QUESTIONS=docs\relay\adaptation-questions.md`（待答清单，仅 pending 时出现）；
生成出来的 `docs\RELAY-ADAPTATION.md` 里的来源标签在部分作答时写成 `answers (partial)`，不冒充已确认。

---

## 10. 运行时适配（MCode / Claude Code / Codex CLI / OpenClaw）

本协议默认按 **MCode** 写：起环靠内置 `session_create` 工具（§3）。其它运行时没有这个工具，
安装器 `install-relay.ps1 -Runtime <runtime>` 会把家规块、激活包、适配文档一起切成对应形状。

### 10.1 运行时对照表

| 运行时 | 家规落点 | 下一环怎么起 | 会话 id 从哪来 |
|---|---|---|---|
| `mcode`（默认） | `AGENTS.md` | `session_create` 工具（§3） | 工具返回值 |
| `claude-code` | `AGENTS.md` **+** `CLAUDE.md` | `docs\relay\relay-spawn.ps1 -Runtime claude-code -Execute -AdoptLock`（无头 `claude -p` 子进程） | 输出里的 `"session_id"`，或预置的 `--session-id` |
| `codex` | `AGENTS.md` | `docs\relay\relay-spawn.ps1 -Runtime codex -Execute -AdoptLock`（无头 `codex exec` 子进程） | 输出里的 `"thread_id"` |
| `openclaw` | `AGENTS.md` | 运行时自带的 `sessions_spawn` 工具 | 工具返回值 |
| `cc-haha` | `AGENTS.md` **+** `CLAUDE.md` | `docs\relay\relay-spawn.ps1 -Runtime cc-haha -Execute -AdoptLock`（无头 `claude -p` 子进程，经 cc-haha CLI 启动） | 输出里的 `"session_id"`，或预置的 `--session-id` |

### 10.2 为什么 Claude Code 要写两个文件

Claude Code 读 `CLAUDE.md`；**只有仓库没有 `CLAUDE.md` 时才回退读 `AGENTS.md`**。
所以仓库里只要已经存在 `CLAUDE.md`，`AGENTS.md` 里的托管块就被整份遮蔽 —— 装完看着像成功，
链却永远起不来。安装器因此对 `claude-code` 同时写两个文件，并对两份文件各打一行
`AGENTS_MARKERS` / `CLAUDE_MARKERS` 复核判据。其余三个运行时只写 `AGENTS.md`。

### 10.3 CLI 运行时的链形态与 MCode 不同

MCode 的下一环是一个**常驻会话**，`session_create` 之后它自己接着干活；CLI 运行时的下一环是
**跑完即退的无头子进程**，所以「起下一环」这一步由当前环自己再跑一次 spawn 命令完成。
家规 §A.5 与 §B.9 的表述已改成运行时中立，起环方式由安装器按 `-Runtime` 注入。
**CLI 运行时的**锁转交走 permit 闸门：`relay-spawn.ps1 -AdoptLock` 内部先 `-Action prespawn` 领一次性 nonce，再调 `docs\relay\relay-lock.ps1 -Action adopt -SessionId <id> -Nonce <nonce>`；手动兜底同样先 prespawn 再带 nonce adopt，裸 adopt 必被拒（`permit_required`）；
**链内起环的运行时**（MCode / OpenClaw）起环后走 `-Action verify -SessionId <新 id> -Nonce <nonce>`，同属 §10.7 的 permit 闸门。

### 10.4 起环驱动 `relay-spawn.ps1`

- 默认**只干跑**：打印将要执行的命令行（prompt 用 `<prompt from file>` 占位），不跑任何东西；
  加 `-Execute` 才真跑。
- prompt 从文件读（启动器写的 `docs\relay\next-relay-prompt.txt`），不过 shell 引号往返。
- 退出码：`0` 建好命令（或起环成功且取到会话 id）/ `2` 参数非法、运行时不对、prompt 文件缺失或超 60000 字符 /
  `3` 运行时 CLI 不存在、运行失败、锁转交失败、**在飞台账拒绝重复起环** / `4` 跑完了但取不到会话 id。
- **在飞闸门（B43）**：驱动在**构造命令、启动任何进程之前**先领一次起环尝试
  （`relay-lock.ps1 -Action inflight-claim`；干跑时只查不领）。同阶段或同会话 id 已有活着的尝试 ⇒
  打印 `FAIL reason=stage_already_spawned`（陈旧时 `…_stale`）并**退出 3，一个进程都不起**。
  详见 §15。
- 幂等键：`-Stage`（缺省时从 prompt 头 `RELAY_STAGE=<n>` 解析，再缺省从台账 `current_stage`）+ 会话 id。
- **子进程 pid 立刻落账（B49）**：驱动用 `Start-Process -PassThru` 起运行时进程，
  **一起来就把子进程 pid（`pid`）与驱动自己的 pid（`driver_pid`）写进 attempt 行**
  （`relay-lock.ps1 -Action inflight-record -ProcId <子 pid> -DriverPid <驱动 pid>`），
  不等运行结束才写 —— 驱动中途被杀时，这两行就是「双 pid 皆亡 ⇒ 死证据」的依据（§15.4）。
- **收工判据（B49 · 已裁决）**：**先读运行时自带的回合完成标记**
  （Claude 的 `{"type":"result"}` / Codex 的 turn 结束标记）判收工；**读不到才退回等子进程退出**
  （退出后给 3 秒静默宽限，把管道里已到的字节收干净）。**不以管道 EOF 为结束条件**
  （EOF 会挂在「运行时回合结束但不退进程」的运行时上，永不收工）。
  证据文件 `docs\relay\relay-spawn-output\<sid>.txt` 的搬运是**原始字节复制**，
  不得用 `Get-Content` 再写（控制台代码页 936 会把 CJK 全变乱码）。

### 10.5 OpenClaw 的硬约束

OpenClaw 只注入**它自己 workspace 根目录**的 `AGENTS.md`（子 agent 额外注入 `TOOLS.md`）。
所以目标仓库必须就是该 OpenClaw agent 的 workspace；不是的话，先把托管块复制到 workspace 根的
`AGENTS.md`，否则家规块根本不会进 system prompt。

### 10.6 换运行时的规矩

换运行时**必须重装**（`install-relay.ps1 -Runtime <新> -Force`），否则 `docs\RELAY-ADAPTATION.md`
与家规块里还写着旧运行时，两边会各说各话。`install-relay.ps1` 遇到不认识的 `-Runtime`
会响亮失败（`reason=runtime_unsupported`，退出码 2），不静默退回默认运行时。

### 10.7 起环 permit 闸门（prespawn → 起环 → verify/adopt 带 nonce）

所有锁转交都过这道闸门；**裸 adopt（无 permit/nonce）在任何路径下都被拒**。

1. 起环前领 permit：`relay-lock.ps1 -Action prespawn -Stage <本环号>`
   （MCode 链内可省 `-SessionId`；CLI 驱动带当前属主 id）。成功回显
   `SPAWN_PERMIT nonce=<nonce>`，permit 落盘且带 TTL（`-TtlSeconds` 可调）。
2. 起下一环：把 nonce 写进下一环 prompt（启动器生成的 prompt 已含该行）。
   不取 permit 就起环 = 开了第二个写者。
3. 起环后转交，按运行时两条路：
   - 链内起环（MCode / OpenClaw）：`relay-lock.ps1 -Action verify -SessionId <新 id> -Nonce <nonce>`；
   - CLI 驱动（claude-code / codex / cc-haha）：`relay-spawn.ps1 -AdoptLock` 内部完成
     prespawn → `relay-lock.ps1 -Action adopt -SessionId <id> -Nonce <nonce>`；手动兜底同样先 prespawn 再带 nonce adopt。
4. 拒绝码：无 permit 的 adopt ⇒ exit 3 `permit_required`；有 permit 无 nonce 的 adopt ⇒ exit 3
   `nonce_required`；verify 无 nonce ⇒ exit 6 `PERMIT_INVALID reason=nonce_required`。
   permit 一次性：verify/adopt 成功即消费。
---

### 10.8 Claude Code Haha（cc-haha）的硬约束

**cc-haha（Claude Code Haha 桌面端）不是 Claude Code 的同义词，它是另一个宿主。**

- cc-haha 的主会话里有一个 `CreateSession` 工具，但它**只在主会话里有**，子会话里根本没有；
- 它每次返回的 `state` 恒为 `"review"`，也就是**每一次开新会话都要人在主会话里点确认**；
- 因此「在主会话里不断开子会话」不是链式推进，而是**以主会话为圆心的人工星形拓扑**，
  一断链就停在人的手指上。

所以 cc-haha 上的链**只能走无头 CLI 驱动**（`relay-spawn.ps1 -Runtime cc-haha`），
并且规则里必须写死「**绝不调用 `CreateSession`**」。

启动器会从进程树认出宿主：宿主是 cc-haha 而运行时契约是 `mcode`（或 `openclaw`）时，
启动器**拒绝起链**并给出补救命令（`reason=host_runtime_mismatch`），
因为那条契约在 cc-haha 上**必然**在第一次交接时卡住。

### 10.9 末环的收尾配方（F6）

最后一环**没有下一环**，但收尾配方**照样要留在 prompt 里**，只是「起下一环」那半句要标注为
**不执行**。这是**改配方**，不是改门禁：门禁继续按关键字判定接线，配方负责把末环说清楚。

| 运行时 | 必须留在文件里的 marker 字样 |
| --- | --- |
| MCode | `then start the next stage with session_create` |
| CLI（claude-code / codex / cc-haha） | `then start the next link with:` |
| OpenClaw | `then start the next link with the sessions_spawn tool` |

末环配方三件事：

1. **不许删掉收尾配方那一行**（`On completion: …`）：链的接线检查按这一行的关键字判定，删了就判红；
2. **不许把「起下一环」那半句改写成别的措辞**：marker 字样必须原样留在文件里；
3. **做法**：保留整行配方，在行尾追加 LAST STAGE 条款，写明「本环是末环（阶段号 == `max_stages`）
   ⇒ 不要复制 prompt、不要起下一环、不要把锁转交给新会话」。

末环**照样**要回写台账（`stage_done` + `bump_current_stage`），让链落到 `status=done`；
判「是不是末环」用 `docs/relay.json` 里的 `max_stages`，不要靠会话自己数阶段。

## 11. 交接闸门：prespawn → 起下一环 → verify -Nonce

`session_create`（MCode）与 `sessions_spawn`（OpenClaw）都是**从链内开下一个写者**。前台会话在前端里
已经显示为「已停止」，若它还能随手再开一个写者，两个写者就会同时改同一个仓库 —— 这正是本 kit 要防的
事。所以这两种运行时在开下一环前必须先取一张**一次性 permit**：

1. **取 permit**：`pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action prespawn -Stage <下一环阶段号>`
   - `-SessionId` 可省：省略时装置用**当前锁持有者**当身份（链内环通常读不到自己的会话 id）。
   - 成功时打印 `SPAWN_PERMIT ok nonce=<16 位十六进制> owner=… stage=… expires_in_s=… path=…`，并退出 0。
   - 拒绝情形（**一律不起下一环**，走 §2 第 4 步写 `blocked` 并汇报）：
     | 拒绝 | 判据行 | 退出码 |
     |---|---|---|
     | 缺会话身份（既没给 `-SessionId`，盘上也没有锁） | `SPAWN_REFUSED reason=missing_session` | `6` |
     | 链已停（有人打了停链哨兵） | `SPAWN_REFUSED reason=chain_stopped note=…` | `3` |
     | 链锁不在（没有锁记录） | `SPAWN_REFUSED reason=lock_missing` | `3` |
     | 链锁在别人手上 | `SPAWN_REFUSED reason=lock_not_mine holder=… requester=…` | `5` |
     | 本会话登记的后台任务还活着 | `SPAWN_REFUSED reason=background_jobs_live owner=… pids=…` | `5` |
     | 上一张 permit 还没用掉也没过期 | `SPAWN_REFUSED reason=permit_outstanding nonce=… expires_at=…` | `3` |
2. **起下一环**：把 nonce 写进下一环 prompt 的第一句，然后按运行时开新会话（MCode `session_create` /
   OpenClaw `sessions_spawn`）。
3. **消费 permit**：`pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action verify -SessionId <新会话 id> -Nonce <nonce>`
   - 成功打印 `SPAWN_VERIFIED ok nonce=… from=… to=… driver_adopted=… stage=…`，退出 0；
     permit 被标记为已消费，链锁转到新会话。
   - 拒绝情形：`PERMIT_INVALID reason=chain_stopped|lock_missing|no_permit|permit_consumed|nonce_mismatch|permit_expired|holder_changed`
     （退出码 `3`；缺 `-SessionId` 是 `PERMIT_INVALID reason=missing_session`，退出码 `6`）。
   - **verify 被拒就不要再起一次**：MCode / OpenClaw 链内起环时，同一张 prompt 被起两次，第二次 verify 会撞上
     `permit_consumed`，第二个会话必须停手、不许写任何东西。
   - **但 permit 挡不住「重试式重复起环」（B43）**：CLI 驱动每起一次环都**现领一张新 permit**，
     所以第二次起环**不会**撞上 `permit_consumed` —— 它拿着一张全新的 permit 顺利通过闸门，
     于是两个进程写同一个 session jsonl。挡住它的是**在飞台账**（§15），不是 permit。

后台任务登记：起了会活过你这一轮的后台进程，先
`pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action job-register -ProcId <pid>`
（`-SessionId` 同上可省），任务结束后 `-Action job-clear -ProcId <pid>`。否则下一个环会在你还有活儿的时候
开新写者。

### 锁的全部动作（16 个）

`acquire` · `renew` · `release` · `status` · `adopt` · `prespawn` · `verify` ·
`stop-mark` · `stop-clear` · `job-register` · `job-clear` · `gate-status` ·
`inflight-check` · `inflight-claim` · `inflight-record` · `inflight-clear`

退出码：`0` 成功 / `2` 锁被占或竞争失败 / `3` 状态不允许（缺锁、已停、permit 失效…）/
`5` 锁不归我（`LOCK_NOT_MINE`）、后台任务还活着 / `6` 参数非法（`LOCK_BAD_ARG` / `missing_session`）。
`gate-status` 一次打印闸门全景：`GATE holder=… stop=… permit=… jobs_live=… lock=…`。
## 12. 锁的凭据、TTL 与新增拒绝原因（B31）

本节描述 `relay-lock.ps1` 的凭据规则与 B31 新增的拒绝原因。装置本体与 `tool\templates\relay-lock.ps1` 逐字一致。

### 12.1 一次交接 = 一个一次性凭据

- `prespawn` 发行一次性凭据（permit），nonce 为 16 位十六进制，TTL 300 秒；输出 `SPAWN_PERMIT ok nonce=<nonce> owner= stage= expires_in_s= path=`。
- `verify -SessionId <本环会话 id> -Nonce <nonce>`：**nonce 必填**。缺 nonce 的 verify 一律拒绝（`PERMIT_INVALID reason=nonce_required`，退出码 6）——不携带凭据的调用什么都证明不了。
- `adopt -SessionId <新环会话 id> -Nonce <nonce>`：**必须**先有未消费的 permit，且 nonce 匹配。CLI 运行时由 `relay-spawn.ps1` 先 `prespawn` 再 `adopt -Nonce`。
- permit 一经消费（verify 或 adopt）即失效；**但这只在「同一张 permit 被用两次」时成立**。
  重复起环的形态是「再领一张新 permit 再起一次」，所以 permit 本身**挡不住**重复起环 —— 详见 §15。

### 12.2 锁动作的凭据要求

| 动作 | 凭据要求 | 拒绝时退出码 |
| --- | --- | --- |
| `prespawn` | 持有者身份（缺 `-SessionId` 时回退为锁内 holder） | 3 / 5 / 6 |
| `verify` | `-Nonce`（permit 存在时必填） | 3 / 6 |
| `adopt` | 未消费的 permit + 匹配的 `-Nonce` | 3 |

### 12.3 TTL 的来源与优先级

TTL 是项目级决定：安装器把它写进 `docs\relay\relay-runtime.json` 的 `lock_ttl_seconds`；调用方显式传 `-TtlSeconds` 时以参数为准；锁被 `renew` 时保留它自己记录的值。优先级：**显式参数 > 锁内记录值 > 描述符 > 5400**。
`LOCK_ACQUIRED` / `LOCK_RENEWED` 打印 `ttl_s=<n> ttl_source=parameter|recorded|descriptor|default`。

**默认 5400 秒（90 分钟），不是 1800**：实测最长的一次原子动作（一个阶段从 prespawn 到 verify
的全部耗时）约 2100 秒，1800 秒的 TTL 会在动作走完之前就过期，于是链在明明还活着的时候
被判成「锁可被接管」—— 这正是慢链被误判、进而重复起链的根因之一（F2）。

**TTL 必须长于最长的原子动作。** 长原子动作**之前**先把 TTL 抬到动作上沿 × 2
（`-TtlSeconds` 参数，或描述符 `lock_ttl_seconds`），不要等它撞墙再补。

锁记录带 `renew_after` 字段（= 拿锁时刻 + TTL/2）：它是「该续期了」的自报时间点，
`renew` 动作会重算它。`renew` 只刷新心跳，**不延长** TTL。

`-TtlSeconds` 在启动器与安装器上都是**字符串参数**：写成 `[int]` 时绑定器会先拒掉，进程以 `exit 1` + 栈信息结束，
而退出码契约里没有 `1`（启动器 `{0,2,3,4}`、安装器 `{0,2,5}`）。所以两处都手工解析：非整数或越界一律
`FAIL reason=ttl_invalid value=...` + `exit 2`（启动器范围 0…86400，安装器 1…86400）。`-MaxStages` 同理，
两处都改成字符串参数后手工解析，越界仍是 `FAIL reason=max_stages_invalid` + `exit 2`（启动器 1…1000、安装器 1…100）。

### 12.4 B31 新增的拒绝原因与状态

| 字面量 | 含义 | 退出码 |
| --- | --- | --- |
| `PERMIT_INVALID reason=nonce_required` | verify 没有带 nonce | 6 |
| `LOCK_REFUSED reason=permit_required` | adopt 时没有未消费的 permit | 3 |
| `LOCK_REFUSED reason=nonce_required` | adopt 没有带 nonce | 3 |
| `LOCK_REFUSED reason=nonce_mismatch` | adopt 的 nonce 与 permit 不符 | 3 |
| `LOCK_REFUSED reason=permit_consumed` | permit 已被消费 | 3 |
| `LOCK_REFUSED reason=permit_expired` | permit 已过期 | 3 |
| `LOCK_REFUSED reason=chain_stopped` | 停止哨兵存在 | 3 |
| `LOCK_DIR_MISSING` | 锁目录不存在 | 2 |
| `LOCK_TAKEOVER reason=unreadable_lock` | 锁文件无法解析为 JSON，按「不可证明存活」处理并接管 | 0 |
| `LOCK_TAKEOVER reason=unreadable_heartbeat` | 心跳读不出，按「不可证明存活」处理并接管 | 0 |
| `LOCK_TAKEOVER reason=future_heartbeat` | 心跳落在未来，按「不可证明存活」处理并接管 | 0 |
| `LOCK_STATE state=UNREADABLE` | 锁文件存在但读不出内容 | 0 |
| `LOCK_PERMIT_CLEARED` | 新链取锁时清掉了上一个持有者遗留的 permit | 0 |

被接管的锁文件保留为 `.relay.lock.stale.<epoch_ms>` 供取证；新链取锁时会清掉遗留的 permit，使首环的 bootstrap verify 仍然成立。


## 13. 旧台账兼容（B32）：阶段键为 `stage` 的老台账

老版本装置写出的 `docs\relay.json` 可能把阶段编号放在 `stage` 键下，而不是 `id`。
B32 的口径是**兼容读取**，不是自动改写：工具认得老台账，老台账**一个字节都不动**。

| 规则 | 口径 |
| --- | --- |
| 匹配顺序 | 先按 `id` 匹配；一个都没匹配上，再按旧键 `stage` 匹配 |
| 旧键命中条件 | 必须**有且只有一个**候选阶段带这个旧键编号；两个候选同号 ⇒ 一律不认（`stage_not_found`，exit 3） |
| 同号优先级 | 新旧同号时，以带 `id` 的阶段为准（`id` 永远优先） |
| 改名 | 不改。旧键 `stage` 原样保留，工具只写 `status` 与 `finished_at` |
| 追加保护 | `append_stage` 的重复编号检查把旧键编号也算作已占用，不能造出两个同号阶段 |
| 会话留痕 | `LEDGER_SESSION_REGISTERED stage=<n>` 记的是**解析出的编号**，老阶段不再留空 |

判据：`stage_done=<n>` 关掉一个老阶段 ⇒ `LEDGER_COMMITED`，该阶段 `status=done`，
键仍是 `stage,title,status,finished_at`（没有 `id`），其余阶段与顶层字段一字未动。

### 12.5 退出码契约（未变）

`relay-lock.ps1`：`0` 成功 / `2` 锁被占或参数无效 / `3` 状态不允许 / `5` 锁不属于本会话 / `6` 参数缺失。

---

## 14. 目标确认轮（B33 · goal confirmation round）

**位置**：激活会话（用户在场的那个会话），跑启动器**之前**。链上各环不做确认轮 ——
§4 的「不要向人提问」不变，无人值守语义不动。

**触发判据（目标不明确）**，命中任一即触发：

1. 验收判据不可验证（没有可判绿/判红的客观标准）；
2. 范围存在多个互斥解读，或目标句与计划文档 / 项目家规矛盾；
3. 关键输入缺失（目标文件 / 模块 / 数据来源未指明且无法从仓库推断）。

**一轮为限（exactly one round）**：全部目标问题合并成一次 `ask_user`；不重复问适配三项裁决
（写集 / 门禁 / 模型 —— 那属安装器 `-AnswersFile` 流程，见 §9.1）。目标明确 ⇒ 跳过本轮直接跑启动器。

**确认后的唯一授权写（append-only）**：把用户裁决**只追加**进已解析的计划文档，新增「目标确认（B33）」节：
时间戳 + 用户裁决原文 + 确认后的目标句。**不改写、不删除既有计划内容**；随后以确认后的目标句
作 `-Target` 跑启动器。这是 §6「计划内容属人工验收点」的唯一例外通道，且必须以用户明确作答为前提。

**不起链的情形**：一轮之后仍不明确 / 用户拒答或未答 ⇒ 不跑启动器，如实汇报剩余歧义；
计划文档解析不出来 ⇒ 不创建（只有安装器可创建，§8），停下向用户要 `-PlanDoc`。

**确认后持续推进**：启动器放行后，链按 §2–§4 无人值守逐环推进，直到全部阶段 done
（`stop_conditions` 含「全部验收判据闭合且门禁绿」），受 `max_stages` 硬上限约束。
链中途出现**新**歧义仍走 §6 安全网：写 `blocked` 等人，不在链内提问、不在链内改计划内容。

---

## 15. 在飞台账（B43）：同一阶段只允许一个活着的起环尝试

### 15.1 它挡的是什么

permit 闸门（§10.7 / §12.1）保证的是**一次交接 = 一个一次性凭据**：同一张 permit 不能被消费两次。
但「重复起环」不是「同一张 permit 用两次」，而是**再领一张新 permit、再起一次**。CLI 驱动
（`relay-spawn.ps1`）每起一次环都现领一张 permit，所以旧驱动重试时**不会**撞上 `permit_consumed`，
而是顺利通过闸门 —— 于是两个进程写同一个 session jsonl，同一阶段被起了两次。

在飞台账是补这一刀的那道机械闸门：**每个阶段的每一次起环尝试，在子进程启动之前**就登记进
`docs\relay\.spawn-inflight.json`；只要同阶段（或同会话 id）的上一次尝试**还活着**，
第二次起环就被拒绝，**一个进程都不起**。

### 15.2 幂等键：阶段号 + 会话 id

两个键都查，任一命中即拒绝：

| 键 | 取值来源 | 为什么是它 |
| --- | --- | --- |
| 阶段号 | `-Stage` 参数；缺省时从 prompt 头 `RELAY_STAGE=<n>` 解析；再缺省从台账 `current_stage` | 同一阶段只该有一个活着的写者 |
| 会话 id | CLI 运行时是 `-SessionId` / 台账 `next_session_id`；codex 无 `--session-id` 时取台账 `next_session_id` | 旧驱动重试时复用同一个 `--session-id`，两个进程写同一份 transcript |

### 15.3 四个动作

| 动作 | 作用 | 输出（判据行） | 退出码 |
| --- | --- | --- | --- |
| `inflight-check` | 只查不写 | `SPAWN_INFLIGHT none stage=… sid=…` | 0 |
| `inflight-claim` | 查 + 写（原子 claim 锁串行化） | `SPAWN_INFLIGHT_CLAIMED attempt=… stage=… sid=… runtime=… output=… path=…` | 0 |
| `inflight-claim`（命中死证据时） | 旧 attempt 置 `cleared`，放行新 attempt | `SPAWN_INFLIGHT_AUTO_CLEARED attempt=… stage=… pid=… driver_pid=… reason=runtime_and_driver_processes_gone` | 0 |
| `inflight-record` | 把一次尝试标成 `finished` / `failed` / `cleared` | `SPAWN_INFLIGHT_RECORDED attempt=… stage=… state=… pid=… driver_pid=…` | 0 |
| `inflight-clear` | 人工放行一个陈旧尝试（**不删记录**，只改状态） | `SPAWN_INFLIGHT_CLEARED changed=… stage=… sid=…` | 0 |

拒绝路径：

| 判据行 | 含义 | 退出码 |
| --- | --- | --- |
| `SPAWN_REFUSED reason=stage_already_spawned stage=… sid=… pid=… attempt=… state=… started_at=…` | 同阶段已有活着的尝试 | 5 |
| `SPAWN_REFUSED reason=session_already_spawned …` | 同会话 id 已有活着的尝试 | 5 |
| `SPAWN_INFLIGHT stale stage=… sid=… attempt=… state=… pid=… driver_pid=… reason=… hint=…` | 上一次尝试**没被关闭**且已不活（硬证据）；`reason=runtime_and_driver_processes_gone` 表示双 pid 皆亡 | 3 |
| `SPAWN_INFLIGHT suspect stage=… sid=… attempt=… state=… started_at=… hint=…` | 上一次尝试**只是安静**、未证明已死（弱证据）：**仍然阻断**，由人判断 | 5 |

`inflight-check` **只报告、不动数据**（命中死证据也仍 exit 3，须人工 `inflight-clear`）；
只有 `inflight-claim` 才会在**双 pid 皆亡**这一硬证据下自动接管（exit 0，§15.4）。

### 15.4 活判据与「宁可阻塞、不可双写」

一次尝试的 attempt 行有**两个 pid**（B49）：`pid` = 驱动拉起的运行时进程 pid，
`driver_pid` = 驱动自己的 pid。两个都写进去，是因为**运行时退了不等于活结束了**
（worker 可能还在跑），而**驱动被杀**才是「没人会再来关这个 attempt」的硬信号。

判活**按固定顺序**判，顺序不能换（换了就会出假死/假活）：

| # | 判据 | 结论 |
| --- | --- | --- |
| 1 | attempt 是终态（`finished` / `failed` / `cleared`） | 死 |
| 2 | `pid>0` 且该进程还在 | 活 |
| 3 | `driver_pid>0` 且该进程还在 | 活 |
| 4 | **双 pid 皆亡**（死证据 `runtime_and_driver_processes_gone`） | 死 |
| 5 | 证据文件里有 `SPAWN_EXIT` | 死 |
| 6 | 证据文件年龄 ≤ 1800 秒 | 活 |
| 7 | attempt 自身年龄 ≤ 7200 秒 | 可疑 |
| 8 | 其余 | 死 |

第 4 步**必须排在第 6/7 步（文件年龄）之前**：驱动被杀一分钟的 attempt，证据文件还很新，
按年龄规则会被判「活」；反过来，跑了很久的活 attempt 证据文件停更，按年龄规则会被误判「死」。
**单缺一个 pid 不算死**（缺 pid ⇒ 拿不到死证据 ⇒ 走弱证据）。

证据文件 `docs\relay\relay-spawn-output\<sid>.txt` 在子进程**启动前**就建好，子进程运行时**流式追加**，
结束时补一行 `SPAWN_EXIT code=… ended_at=…`。

**attempt 状态集没有 `running`**：实际只写 `starting` / `finished` / `failed` / `cleared`。
`starting` 覆盖整个在飞期（从 claim 到关闭），终态由关闭动作一次性写入；不存在 `starting→running` 这一步。

**死证据 ⇒ 自动接管（B49 · 已裁决）**：`inflight-claim` 拿到第 4 步的死证据时，把旧 attempt 置
`state="cleared"` + `ended_by="gate:auto-clear:runtime_and_driver_processes_gone"`，
**放行新 attempt**并 **exit 0**（stdout 打 `SPAWN_INFLIGHT_AUTO_CLEARED`）。旧 attempt 留在台账里当历史。
「可疑」（弱证据）与「没有死证据的死」**仍然必须人工 `inflight-clear`**；
`inflight-check` 的口径也**不变**（仍 exit 3 + `reason=…`）⇒ **查只报告，接管才动数据**。

`SPAWN_INFLIGHT_CLAIMED` 与 `SPAWN_INFLIGHT_AUTO_CLEARED` **只打 stdout、不落盘**。
要留**持久证据**看 `docs\relay\.spawn-inflight.json`：该阶段出现了**新 attempt 行**
（新 `attempt_id` + 新 `session_id` + `pid>0`）＝ claim 成功；旧 attempt 行
`state="cleared"` + `ended_by="gate:auto-clear:<reason>"` ＝ 自动接管发生过。

判不出来时（进程没了、文件过期、状态没关），台账**按陈旧处理**：闸门**拒绝**（exit 3），
方向永远是「阻塞」而不是「双写者」。

### 15.5 驱动的行为

`relay-spawn.ps1` 在**构造命令、启动任何进程之前**先调 `relay-lock.ps1 -Action inflight-claim`
（干跑时调 `inflight-check`）。被拒时驱动打印
`FAIL reason=stage_already_spawned`（陈旧时是 `stage_already_spawned_stale`）+ `HINT`，**退出 3，
不起任何进程**。正常路径在跑完（或失败）后调 `inflight-record` 关闭本次尝试，**关闭掉的尝试是历史，不挡下一次**。

**判活口径（B46 · 三态；B49 修正读法）**：判活不是布尔值，而是**三态**。装置**从不打印字面量 `live`**
（唯一例外是 `gate-status` 的 `GATE_INFLIGHT live=<n>`，那是**活 attempt 的条数**，不是某一次 attempt 的判活结论）
⇒ **判读只能靠「输出串 + 退出码」**，grep `live` 永远搜不到判活结论：

| 三态 | 含义 | 装置输出串 | 退出码 |
| --- | --- | --- | --- |
| 活 | 硬证据（进程在 / 证据文件刚动过且无结束标记） | `SPAWN_REFUSED reason=stage_already_spawned …` | 5 |
| 可疑 | 弱证据（证据文件缺失或停更，但 attempt 自身未超硬上限 `$inflightHardSeconds`，2 h，以 `started_at` 为准） | `SPAWN_INFLIGHT suspect …` | 5 |
| 死 | 硬证据（终态 / **双 pid 皆亡** / 证据文件里有 `SPAWN_EXIT` / 超硬上限） | `SPAWN_INFLIGHT stale …` | 3 |

只看 output 文件年龄会把**活着的**长跑批误判成死（长跑批期间 output
文件不再被写，曾让 doctor 报假阳性 `stage_session_dead`），也会把刚 claim、output 文件还没建的
attempt 判死（第二个驱动就能 claim 同一阶段 ⇒ 双写）。**两套口径**：
① **闸门口径**（`inflight-check` / `inflight-claim`）——活与可疑**都阻断**
（活 → `SPAWN_REFUSED reason=…` exit 5；可疑 → `SPAWN_INFLIGHT suspect …` exit 5），
只有死才回 `SPAWN_INFLIGHT stale` exit 3（须人工 `inflight-clear`）：宁可多挡一次，不开双写口子。
**唯一例外**：死证据「双 pid 皆亡」在 `inflight-claim` 上会**自动接管**（exit 0，§15.4）；
`inflight-check` 不自动接管，仍 exit 3。
② **看门狗口径**（`relay-watch.ps1`）——可疑只报 `WATCH state=SUSPECT`，**不升级为 DEAD**
（升级会误杀活着的长跑批）；死才进死链收尾。
判 stale 不等于可以清：清活着的在飞记录就是双写口子，仍要人工拿证据判断。

### 15.6 与台账的关系

台账 `docs\relay.json` **不动**：它的 `stages[n].spawn_attempts[]` 不加字段（台账有 CAS + 只追加不变式）。
审计轨迹全部落在 `docs\relay\.spawn-inflight.json`（只增不删，`cleared` 的尝试也留在里面）。
`gate-status` 会多打一行 `GATE_INFLIGHT live=<n> pid=<pid> path=…`（那是**活 attempt 的条数**，不是判活结论）。

### 15.7 链是嵌套的 ⇒ 收工类判据的取样基准点（B49 铁律）

**结构事实**：接力链不是并行流水线，而是**嵌套**的 —— 环 N 的驱动起环 N+1，环 N+1 的驱动再起环 N+2。
cc-haha 这类运行时的 sidecar **在自己这一环的回合结束时不会退出**（它在等自己 spawn 出去的下一环收工）。
⇒ **收工从最后一环往前逐层回卷**：attempt 的闭合、supervisor 的退出**必然发生在整链收尾之后**。

> **铁律（B49）**：**收工类判据（attempt 闭合 / supervisor 退出 / 下一链可 claim）
> 必须在整链收尾之后取样；链内取样必然得到假 FAIL。**
> 验收链的判据表必须显式标注**取样基准点**（"以链收尾为基准" vs "以环交接为基准"）。

实测对照（同一台机器、同一链、只差取样时点）：

| 判据 | 环内取样 | 整链收尾后取样 |
| --- | --- | --- |
| supervisor 是否已退出 | FAIL（交棒后 10m10s 仍活） | HOLD（收尾后数分钟内退出） |
| 收官时 attempt ≠ `starting` | FAIL（早环仍 `starting`） | HOLD（三环 attempt 终态全 `finished`） |
| 新链首环 `inflight-claim` | FAIL（`SPAWN_REFUSED` exit 5） | HOLD（`SPAWN_INFLIGHT_CLAIMED` exit 0） |

写验收脚本时：先确认「链已收尾」（台账 `status ∈ {done, blocked}` 且无活 attempt），再取样。

---

## 16. 看门狗 `relay-watch.ps1`（F1）与 doctor 终态豁免（F3）

### 16.1 看门狗是什么

`docs\relay\relay-watch.ps1` 是**观察者，不是第六道闸门**。五道闸门（工作区校验 / 并发闸门 /
取锁 / 台账 / 回写 CAS）一个都不少；看门狗只在这五道之外多一双眼睛：它轮询在飞台账，发现
「当前阶段的会话已经死了、而链还标着 running」时做**收尾**，把假死的链拉回可判断的状态。

- `-Once`：只判一次、只打印，**不写任何文件**（诊断用，随时可跑）。
- 循环模式（默认）：每轮写一行 `WATCH state=… stage=… …` 到 stdout 与 `docs\relay\relay-watch.log`。
- `-AutoRespawn`：**默认关**。打开后 DEAD 时会重新起环 —— 只在明确要「宁可双写也不阻塞」时才开。
  方向永远是「宁可阻塞、不可双写」（§15.4），所以默认不开。
- 单看门狗锁 `docs\relay\.relay-watch.lock`：第二个看门狗退出 4，避免两个看门狗互相打架。
- 状态文件 `docs\relay\.watch-state.json`：只记**观察到的**状态，**不是进度真相**（真相仍只有 `docs\relay.json`）。
- `-ChainMaxSeconds`（默认 `21600` 秒 = 6 小时，传 `0` 关闭）：**链级墙钟上限**，只针对「一个环节卡住不动」这种硬卡死。实测单环 14–39 分钟，远小于这个上限，所以它平时不会响。
  看门狗**不造新的活判据**，只比对 attempt 的年龄：年龄超过上限就把状态判成 `DEAD`，`reason=chain_wall_clock_exceeded`，再走 16.3 的收尾四步；收尾前先杀掉该 attempt 的进程树（运行时与驱动各一棵，打印 `WATCH_KILL reason=chain_wall_clock_exceeded`），然后把 attempt 记 `failed`、把链追加成 `status=blocked` 并释放锁，等人接手。驱动侧**不因这个上限改判据**：它仍以「子进程退出」为准（见 §15.5）。收尾的第 3 步走**绝对路径**补丁，块写失败会在下一轮重试（见 §16.3）。

### 16.2 状态机

| 状态 | 判据 | 动作 |
| --- | --- | --- |
| `TERMINAL` | 台账 status ∈ {done, blocked} | 退出（链已结束） |
| `RUNNING` | 在飞台账有活着的尝试 | 继续观察 |
| `STARTING` | 有尝试但还没拿到证据 | 继续观察 |
| `DEAD` | 尝试不活，且当前阶段不是 done | 收尾（见 16.3） |
| `SUSPECT` | 判据不足以定论 | 继续观察，**不**动手 |
| `IDLE` | 台账 running 但没有任何在飞尝试 | 继续观察 |

### 16.3 DEAD 的收尾四步（全部走既有闸门）

1. 给证据文件补一行尾注 `SPAWN_EXIT code=watchdog`（证明这次尝试结束了，不是还在跑）；
2. `relay-lock.ps1 -Action inflight-record -State failed` 关闭这次尝试；
3. 经 `relay-ledger.ps1 -Action commit`（CAS，且先 `-DryRun`）把 `status=blocked` +
   `blocked_on_append` + 清空 `next_session_id` 追加进台账；
4. `relay-lock.ps1 -Action release` 释放这条死链占着的锁。

**不假装还在跑**：不自动复活、不跳过第 3 步直写台账、不裸写 `docs\relay.json`。

**第 3 步的补丁路径必须是绝对路径（B50 修复）**：`relay-ledger.ps1 -Action commit -Patch`
按**进程 CWD** 解析传入的路径 —— 传相对路径（`docs\relay\…`）会被闸门判成
`LEDGER_FAIL reason=patch_missing`（退出 2），两个补丁**全被跳过**，台账永远停在 `running`，
看门狗此后只能空转（`state=IDLE reason=no_inflight_attempt`），死链再也收不掉。
看门狗因此**只传绝对路径**；补丁被拒时把闸门理由折成单 token 写进 `detail=`
（`WATCH_PATCH_SKIPPED` / `WATCH_PATCH_FAILED`）；块写失败则在**下一轮重试**
`blocked` 补丁（`WATCH_BLOCK_RETRY_FAILED` → `WATCH_BLOCKED`），直到链真的写成 `blocked`。

### 16.4 doctor 的终态豁免（F3）

台账 doctor 原本会把「`current_stage > max_stages`」和「阶段键缺失」当成缺陷。
**终态链不是缺陷**：

> `current_stage > max_stages` **且** 所有阶段 status=done **且** status ∈ {done, blocked}
> ⇒ 这两条 finding **不计**，doctor 退出 0（`DOCTOR_VERDICT ok findings=0`）。

三个条件**缺一不可**：只有 `current_stage > max_stages` 而阶段没全 done，**照旧报错**。
终态链是「做完了」的正常形态，不是「坏了」。

### 16.5 死环判据（doctor 与看门狗同源）

「当前阶段的会话死了、链却还标着 running」＝ **死环**。判据由
`relay-lock.ps1 -Action inflight-check` 统一给出（**单一真源**）：它对同一个阶段的在飞尝试
按 §15.4 的活判据判定，返回 `SPAWN_INFLIGHT stale stage=… attempt=…`（退出码 3）时即死环。

- **doctor**：命中就打印 `DANGLING stage=<n> reason=stage_session_dead attempt=<id>` 并**退出 3**；
- **看门狗**：命中就走 16.3 的收尾四步。

doctor 与看门狗**都不自造活判据** —— 活判据只有一份，在 `relay-lock.ps1` 里。

---

## 17. 复跑预算（F5）与模型 id 单一真源（F7）

### 17.1 复跑预算（RERUN BUDGET）：同一目标最多两轮

- **上限 2 轮**：同一目标上的修复/复核轮次**不超过 2 轮**。第 2 轮仍不绿 ⇒ 不要第 3 轮全量重跑，
  改走「隔离优先」并如实写明「未闭合」。
- **先隔离，再落一次基线**：大面积失败时，**先隔离**（把可疑面缩到一个最小可复现样本），
  **只跑一次**最小基线确认判据本身有效。**禁止**为了「清红」反复全量重跑 ——
  全量重跑既慢又看不出判据有没有效，只会掩盖真正的失败面。
- **判据要有鉴别力**：好样本、坏样本各跑一次；**0 命中不等于生效**（先证明探针真的执行到了被测对象）。
- 复跑预算**不适用于**人工验收点（提交 / 发布 / 删数据 / 付费 / 不可逆）：那些只能等裁决。

### 17.2 模型 id 单一真源（MODEL ID SINGLE SOURCE，F7）

- 一个仓库的**模型 id 只有一个真源**：描述符 `docs\relay\relay-runtime.json`。
  prompt、台账、交接文档里出现的模型 id 都是**从描述符派生的拷贝**，不是真源。
- 任何环节要读模型 id，**从描述符读**，不抄 prompt 里的字面量。
- **改 provider 或改模型 id ⇒ 必须重跑门禁**（selftest / 安装自检），
  并在交接文档里写明新 id。不重跑门禁就换 provider，等于用旧判据给新环境背书。

### 17.3 复跑与模型的交叉纪律

- 换 provider / 换模型 id 之后跑的那一轮**不计入**同一目标的复跑预算（新判据体系，重新计 2 轮），
  但**必须在交接文档里写清「因换模型重跑」**，否则读者会把两轮红绿当成同一判据的反复。
- 改 provider 之后**不继承**上一 provider 的「已绿」结论。

---

## 18. 环被中断后的会话身份重绑（B45 / F4）

### 18.1 现象：同一阶段挂着两个会话身份

一环被 429 / 崩溃打断后换新 session id 重启时，台账里 `stages[N].session_id` 仍是**死掉那次**的
会话 id，而 `next_session_id` 已经是**活的那次**。同一个阶段于是挂着两个身份：任何按 stage 归组的
视图都会显示两遍；更糟的是关阶段时闸门按 `stages[N].session_id` 登记会话流水 ⇒ **把死 session 记成
「跑完这一阶段的那个」**，而真正在跑的活 session 永远进不了轨迹，台账从此自相矛盾。

### 18.2 唯一合法修法：patch 键 `stage_session_id`

`stage_fields` 禁改阶段身份（`id` / `stage`），`stage_done` 会关阶段 ⇒ 重绑需要自己的键。

- **目标阶段**：`current_stage` 指向的那一个。patch **不带**阶段号 ⇒ 无法用重绑去篡改历史阶段。
- **前置**：链必须 `status=running`；目标阶段不得是 `done`；新 id 必须是 UUID。
- **拒绝路径**（均 `exit 2`）：
  `stage_session_id_invalid`（不是 UUID）/ `stage_session_rebind_not_running`（链不是 running）/
  `stage_session_rebind_closed_stage`（目标阶段已 done）/ `stage_session_id_unchanged`（与原 id 相同）/
  `stage_session_id_in_use`（该 id 已属别的阶段）/ `stage_session_id_with_stage_done`（与关阶段同包）。
- **落库回显**：`LEDGER_STAGE_SESSION_REBOUND stage=<n> before=<旧id> after=<新id>`。
- **会话流水**：重绑的活 session 同时登记进 `sessions[]`（`LEDGER_SESSION_REGISTERED session=… source=stage_session_rebind`）
  ⇒ 之后关阶段时闸门看到它已登记，回显 `LEDGER_SESSION_ALREADY_REGISTERED session=…`；
  死的那次仍留在轨迹里（**不许抹掉**）。
- **只追加不变式**：验证循环对**被重绑的那一条** stage 放行 `session_id` 这一个键，其余键照旧全查。

### 18.3 机检：doctor 报 `stage_session_mismatch`

`DANGLING stage=<n> session_id=<死id> next_session_id=<活id> reason=stage_session_mismatch` ⇒ `exit 3`。
判据很窄：**running 链** + **当前阶段** + 该阶段**确实带** `session_id` + 链**确实有** `next_session_id`，
且两者**不是同一个 id**。阶段还没绑会话、或指针被停链配方清空，都**不算**分叉。

### 18.4 环被 429 打断后重启的 SOP（六步）

1. **换全新 uuid**（旧 id 被侧车占死；残留 transcript / session-env **不许删**）。
2. **台账一个 patch 内**写 `next_session_id` **和** `stage_session_id`（CAS：先 `-Action status` 取 sha →
   `-DryRun` → commit）。两个键缺一不可：只写 `stage_session_id` 会让 `next_session_id` 仍指着死 id，
   doctor 照样报分叉。
3. **prompt 两处** id 同步（`RELAY_SESSION_ID=` 行 + 交接命令里的字面 id），UTF-8 无 BOM 等长替换。
4. **起环命令**的 `-Model` 用**当前激活 provider 的真实 model id**（不是 `auto`）。
5. **doctor 复核**：`stage_session_mismatch` 必须为 0 才算重启完成。
6. **notes_append** 记一句「attempt 1 因 429 中止、attempt 2 换 id」—— 死 attempt 留在 `sessions[]` 轨迹里，
   不许抹掉。

### 19. 2026-12-18 增补：完成侧回报、attempt 心跳、额度退避、provider 一致性、装置校验和升级

本节对应移交单 `handoff-2026-12-18.md` 的 R1 / R3 / R6 / R7 / R8。凡是改了装置语义，必须同时落进
`protocol\AGENT-RELAY.md`（本文件）与 `tool\templates\AGENT-RELAY.md`（安装器真正装出去的那份），两份逐字一致。

#### 19.1 完成侧回报通道（R1）

链跑完时如果没人知道，这件事就是白跑。本节把「链在跑 / 跑完了 / 卡住了」变成**读一次就知道**的事实。

- 装置新增一件：`docs\relay\relay-notify.ps1`（真源在 `device\`，镜像在 `tool\templates\`，两者逐字一致）。
- 起环成功后 `start-relay.ps1` **自动拉起**它（分离后台进程，`-Action watch -IntervalSec 20 -MaxMinutes 240`）；
  干跑（`-DryRun`）不拉起。播报器缺失只 WARN，不阻断起链。
- 每次轮询都重写 `docs\relay\chain-status.json`：链状态 / 当前环 / 末次 attempt（状态、起止、心跳）/ 各环产物（最近 12 份）/ 人工项清单。
  ⇒ 链在飞时也随时可读，不必等链结束。
- 状态迁移到 `done` / `blocked` 的那一刻（**不需要任何人在场**）自动做四件事：
  1. 向 handoff **追加**一段 `RELAY-STATUS-BEGIN` … `RELAY-STATUS-END`（append-only，绝不改人工写的内容）；
  2. 向 prompt 追加状态段（不存在则新建指针文件）；
  3. 写 `docs\relay\CHAIN-RESULT.md`（机器生成的收官摘要）；
  4. 发一条桌面通知（best-effort，失败不阻塞）。
- 幂等：同一个状态只回报一次（靠 handoff 里的标记段判定），重复执行不会把 handoff 撑成两倍。
- 人工随时可单查一次：`pwsh -NoProfile -File docs\relay\relay-notify.ps1 -Action status` ⇒ 打印一行
  `CHAIN_STATUS status=… stage=…/… attempt=… state=…`。

#### 19.2 attempt 状态机与心跳（R3）

「在跑」和「卡住」必须分得开，否则看门狗只能靠猜。

- attempt 新增三个字段：`state=running`、`last_beat_at`、`beats`。**claim 出来的初值仍是 `starting`**（既有语义不动），
  第一次心跳把它翻成 `running`。
- `relay-lock.ps1 -Action inflight-beat` 续心跳（`last_beat_at` + `beats`）；
  看门狗每轮对**活着的** attempt 回写一次（**必须用绝对路径**调锁脚本 —— 看门狗的 CWD 不保证是仓库根）。
- `inflight-check` 的输出行追加 `last_beat_at=` 与 `beat_age_s=`，既有字段一个不改。

#### 19.3 429 与额度（R6）

429 不是「链接失败」，是「额度用完了」。两者必须分开，否则一次额度事故就打死整条链。

- 驱动把 429 分三类：
  - `block_5h`：**5 小时额度块**，可等块末重置 ⇒ 退避重试，等待 `min(base × 2^n, cap)`，base 默认 60 s、cap 默认 1800 s、默认重试 2 次；
  - `period`：**日 / 周 / 月额度**，等不出来 ⇒ 停链并留证，等人工决定；
  - `unknown`：分类不出来 ⇒ 按 `period` 处理（宁可停链，也不盲重试）。
- base / cap 可用环境变量 `RELAY_QUOTA_BASE_SEC` / `RELAY_QUOTA_CAP_SEC` 覆盖（自测把等待压到 1 s）。
- 纯诊断入口：`relay-spawn.ps1 -QuotaProbe <file>` 只做分类并打印 `QUOTA_CLASS class=…`，**不起进程、不碰锁、不写台账**。

#### 19.4 provider 一致性（R7）

同名同 URL 只有 key 不同的 provider 会**串额度池**（一个 5 小时块、一个周额度）。链必须跑在主会话那个 provider 上。

- 起环前读 cc-haha 的 `providers.json`（`$env:CLAUDE_CONFIG_DIR\cc-haha\providers.json`，其次 profile 下的 `.claude\cc-haha\providers.json`），
  按 `activeId` 取当前 provider。
- `-ExpectedProviderId` / `-ExpectedProviderName` 与当前 provider 不一致 ⇒ `FAIL reason=provider_mismatch` **exit 2**，
  且必须发生在**任何子进程启动之前**。
- `-Model providerId/modelId` 形式：providerId ≠ activeId ⇒ `FAIL reason=provider_not_active` exit 2（sidecar 只能用 activeId）。
- 没有期望值时只 WARN（`WARN reason=provider_unverified`），**不阻断**起链 —— 装置不知道主会话用哪个 provider，不该猜。
- 任何输出**绝不打印 apiKey**。

#### 19.5 装置校验和与升级（R8）

下游项目里的 `docs\relay\*.ps1` 会比上游旧（实测有一份看门狗落后了一整版）。升级不能靠覆盖，要靠校验和。

- 安装器把每件装置文件的 **sha256 + 字节数 + 状态**写进 `docs\relay\relay-runtime.json` 的 `devices` 映射。
  状态只有两个取值：`installed`（盘上这份就是安装器写的那份）/ `local_modified`（本地这份与模板不同，安装器保留了它）。
- 再次安装时：
  - 上次状态是 `local_modified` ⇒ **继续保留本地文件**（`KEEP_LOCAL file=… reason=previously_local_modified`），除非显式 `-Force`；
  - 上次状态是 `installed` 且本地 sha **等于**记录的 sha ⇒ 本地没被改过 ⇒ 用新模板覆盖升级（`UPGRADE file=… old_sha16=… new_sha16=…`）；
  - 本地 sha **不等于**记录的 sha ⇒ 有人在装完之后改过 ⇒ **保留本地文件**（`KEEP_LOCAL file=… reason=differs_from_the_installed_one`），**绝不静默覆盖**；
  - 没有记录（老描述符 / 首次安装）⇒ 保留本地文件。
- 起环前启动器逐件比对：漂移 ⇒ `WARN reason=device_drift file=… expected_sha16=… actual_sha16=…`；
  状态是 `local_modified` ⇒ `WARN reason=device_local_modified file=… actual_sha16=…`；
  加 `-StrictDevice` 时两者都改为 `FAIL reason=…` **exit 2**。

#### 19.6 本地改动的跨安装保护（B52 修复，2026-12-18）

**判据的漏洞**：早期实现把「盘上文件的 sha」写进 `devices` 映射。人手改过的文件被保留之后，它那**被改过的 sha** 就成了记录里的 sha；
下一次安装再比对时「本地 sha == 记录 sha」成立 ⇒ 安装器以为这份文件没人动过 ⇒ 用新模板覆盖 ⇒ **人手改的内容被静默清掉**。
实测序列：装一次 → 改一份装置文件 → 再装（保留，`KEEP_LOCAL`）→ **第三次安装就把它覆盖了**（`UPGRADE`）。

**修法**：记录里另存**状态**（`installed` / `local_modified`），安装与起环都按状态判断，不再让 sha 独自承担「有没有被改过」这件事：

- 安装器写描述符时，用**盘上文件与本次模板**的 sha 比对来定状态（相等 ⇒ `installed`，不等 ⇒ `local_modified`）。
- 下一次安装先读上次的状态：`local_modified` ⇒ 无条件保留本地（除非 `-Force`）；`installed` ⇒ 才用 sha 判断有没有被改过。
- 启动器除了比 sha，还读状态：状态是 `local_modified` ⇒ 盘上这份不是出厂件 ⇒ 报 `device_local_modified`（`-StrictDevice` ⇒ FAIL + exit 2）。
- 老描述符没有状态字段 ⇒ 按 `installed` 读（那份描述符就是按这个规则写的），行为与升级前一致。

**不变式**：人手改过的装置文件，在**任何**次数的重复安装下都不会被静默覆盖；`KEEP_LOCAL` 一次之后，它就一直是本地件，直到人显式 `-Force`。
