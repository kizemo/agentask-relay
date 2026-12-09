# agentask-relay 缺陷报告 · 2026-12-09 · C43 链「环 3 跑了 5 小时」取证

> 触发：用户发现 C43 链环 3 墙钟跨度超 5 小时，怀疑 agentask-relay 技能本身有 bug。
> 取证范围：`F:\soft\00selfmade\agentask-relay`（上游仓，本报告所在）、
> `F:\soft\00selfmade\ecclaw\docs\relay`（装置副本）、`E:\Users\Duanyi\.claude\skills\agentask-relay`（已装技能）。
> 结论先行：**链没有挂死**，但「5 小时」里有 3 段属于技能/协议层的机制缺口，共 8 条缺陷（F1–F8）。
> 本报告**未提交上游**（沿用 `stage-session-identity-bug-report-2026-12-09.md` 的做法）。

---

## 0. 时间线事实（C43 链 `relay-chain-20261209-090622`）

| 时刻 | 事件 | 证据 |
|---|---|---|
| 09:06:22 | 链起 | 台账 `started_at` |
| 09:43:20 | 环 1 done | 台账 `stages[1].finished_at` |
| 10:47:49 | 环 2 done | 台账 `stages[2].finished_at` |
| 10:52:27 | 环 3 首次 sidecar 起（session `3cc0a947`） | transcript 首条 timestamp |
| 11:53:25 | 环 3 首轮全量 L1 被额度腰斩（`c43-run2-console.log` mtime） | `C:\Temp\ecclaw-verify\c43-run2-console.log` |
| **11:53 → 13:19** | **87 分钟真空：台账仍 `running`、环 3 `in_progress`，无任何机制发现环已死** | transcript 内 86.7 min 空洞 |
| 13:19:43 | 环 3 以**同一 session id** 重启 sidecar（resume） | sidecar PID 520224 |
| 13:20–13:55 | 全量 L1 run3 = 3391/23 FAIL/5 SKIP | `c43-run3-console.log` |
| 13:57–14:31 | 全量 L1 run4 = 3414/4 FAIL/5 SKIP | `c43-run4-console.log` |
| 14:40:40 | agent-two-stage 隔离复跑 = 8/0（证明 run4 的 4 红是套件间干扰假红） | run `2026-12-09T06-40-40-112Z-414432` |
| 14:43:24–15:16 | 全量 L1 run5 = 3418/0/5（绿基线） | `c43-run5-console.log` |
| 15:18:19 / 15:19:25 | `l1-baseline-c43.md` / `stage-3-inventory.md` 落盘 | 文件 mtime |
| 15:20:42 | 环 3 done | 台账 `stages[3].finished_at` |
| 15:33:39 | 环 4 done（门禁 8 绿 / 3 红）→ `status=blocked` 交人工 | 台账 `updated_at` |
| 18:36:35 | 末环 supervisor PID 119024 **仍存活、无子进程** | `Win32_Process` 快照 |

环 3 墙钟 = 10:52 → 15:20 = **4 小时 28 分**（其中真实跑批 105 分钟，其余为额度腰斩 + 87 分钟死区）。

---

## F1 · 缺「死环」看门狗（最直接的缺口）

- **现状**：台账 `status` 只有人能改（`CLAUDE.md` §A.12），链一旦 `running` 就永远 `running`。
  环内 sidecar 消亡、额度卡死、机器休眠，装置**没有任何一条规则**会发现。
- **实证**：11:53:25 环 3 断 → 13:19 才恢复，87 分钟内台账 `status=running`、stage 3 `in_progress`、
  链锁靠 TTL 自然过期回收，**没有一次告警、没有一次自动收尾**。人工成了唯一看门狗。
- **上游自己知道**：本仓 `reports/duplicate-respawn-bug-report-2026-12-08.md:181` 已提
  「**观察者**（新增 `relay-watch.ps1`，或并入既有 watcher）：轮询 in-flight 记录；pid 已退出 ⇒ 收尾
  （解析 `session_id`、写 spawn-output 尾注、按需 release/adopt 锁、把 attempt 记进台账）」——
  **但 `tool/scripts/` 下至今只有** `install-relay.ps1` / `relay-headless-drill.ps1` /
  `publish-relay.ps1` / `refresh-manifest.ps1` / `selftest.ps1`，**没有 relay-watch.ps1**；
  `protocol/AGENT-RELAY.md` 全文也无对应条款。
- **建议**：
  1. 落地 `relay-watch.ps1`：轮询 `relay-lock.ps1 -Action inflight-check`；pid 已退出 ⇒
     收尾（写 spawn-output 尾注、release/adopt 锁、把 attempt 记进台账 notes）；
  2. `relay-ledger.ps1 -Action doctor` 增规则
     `DANGLING stage=<n> reason=stage_session_dead`（running 链 + 会话进程不在 + transcript
     N 分钟无推进）⇒ doctor 返回 3，由驱动落 `status=blocked` 交人工，
     **不要让链假装还在跑**；
  3. 协议补一条 stop_condition：「当前 stage 的会话进程已退出且无新产物 ⇒ 落 blocked 并交人工」。

## F2 · 锁 TTL 1800s < 单次长原子动作（跑批 35 分钟 > TTL 30 分钟）

- 装置 `docs/relay/relay-runtime.json` 的 `lock_ttl_seconds=1800`（上游默认同为 1800，
  `device/relay-lock.ps1:118` `$defaultTtlSeconds = 1800`），而 ecclaw 单轮全量 L1 跑批 ≈ **2100s**。
- **实证**：`docs/relay/.relay.lock.stale.1796800777031` 内容
  `acquired_at=13:20:17 / heartbeat_at=14:43:25 / ttl_seconds=1800` ⇒
  13:20 起跑批期间锁在 13:50 自然过期，直到 14:43 才被 renew 发现并接管。
- **危害**：过期窗口内**任何会话都能接管锁并并发跑批**（跑批器内部另有锁，但装置层不保证）；
  且并发跑批正是 F5 那类「跨套件干扰假红」的制造机。
- **根因**：`renew` 只能在两次工具调用之间做，单次长调用（跑批 35 分钟）期间**无法续期**。
- **建议**：① TTL 按最长原子动作配（≥5400，建议 5400）；② 锁记录里落 `renew_after`，
  由驱动/看门狗代为续期，环内长调用期间不受影响；③ 协议写明「长原子动作前必须把 TTL 抬到动作上沿 × 2」。

## F3 · 医生把「已完成的链」判成 DANGLING（终态盲区）

- `device/relay-ledger.ps1:358`
  `if ($maxOk -and $curNum -gt $maxNum) { $findings++; Say("DANGLING ... reason=beyond_stage_cap") }`
  与 `:370` 的 `stage_missing` **都没有 status 守卫**。
- **实证**：C43 收官后 `relay-ledger.ps1 -Action doctor` 输出
  `DOCTOR_STATE ... status=blocked current_stage=5 max_stages=4` +
  `DANGLING current_stage=5 max_stages=4 reason=beyond_stage_cap` +
  `DANGLING current_stage=5 stage_missing=5` + `DOCTOR_VERDICT dangling findings=2`，**exit 3**。
- **危害**：任何「doctor 绿」的门禁在**链刚收官时必然红**（收官 = `current_stage = max+1`）。
  C42/C43 链的末环门禁若含 doctor 项，会在最后一刻假红。
- **建议**：`curNum > maxNum` 且 `stages` 全 `done` 且 `status ∈ {done, blocked}` ⇒ 判为**终态**，
  不计 finding、不 exit 3。

## F4 · 换 id 重启在台账层没有语义（B43 引入的「stage 双身份」，已另文提交）

- 详见本仓 `reports/stage-session-identity-bug-report-2026-12-09.md`（76 行纯增量补丁，
  尚未上游化）。本次新增实证：环 3 首启与 resume **复用了同一 session id `3cc0a947`**，
  两段 sidecar 生命周期写同一份 transcript（transcript 内 86.7 min 空洞）——
  正是上游 B43 §「旧驱动重试时复用同一个 `--session-id`，两个进程写同一份 transcript」那条 hazard。
  台账只登记 1 个 id ⇒ 无法分辨两段生命周期 ⇒ 环收尾会把「哪一段跑完了本 stage」记错。
- **建议**：B43 与 `stage_session_id` 重绑补丁同批发布；resume 必须分配新 id + 一笔 patch 同时改
  `next_session_id` 与 `stages[i].session_id`。

## F5 · 协议缺「复跑预算」与「先隔离复跑」的硬约束

- **文本证据**：`protocol/AGENT-RELAY.md` 与 `tool/SKILL.md` 全文**无**「复跑/全量/轮次/预算/budget」条款；
  `stop_conditions` 里只有「连续两轮同一阶段无实质进展」（环内级），没有**环级**的跑批轮次上限。
- **后果（实证）**：C43 环 3 为达成验收口径「FAIL=0」，在 110 套、有已知跨套件干扰的跑批上
  连跑 **3 轮全量**（35+34+36 ≈ 105 min）。第 2 轮只有 4 红，环 3 自己已在 14:40 用隔离复跑
  证明是假红，却仍跑了第 3 轮全量「为了把 FAIL 清零」⇒ **约 35 分钟纯属可避免**。
- **建议（协议级两条硬规则）**：
  1. **全量复跑预算**：默认 ≤2 轮；超限必须先做隔离复跑取证并如实登记差异；
  2. **顺序规则**：跨套件干扰假红 ⇒ 先隔离复跑（单套件）取证，再跑**一次**全量落基线；
     禁止为「把红清零」反复全量。

## F6 · 末环 prompt 改写丢掉 completionRule ⇒ 接线检查必然假红（C38→C39→C43 三连复发）

- 末环把 `docs/relay/next-relay-prompt.txt` 改成「THIS LINK」形态时**删掉了启动器写入的
  `completionRule` 行**；而 `tools/relay-wiring-check.cjs` 以 marker
  `then start the next link with: `（`PROMPT_MARKER`，第 50 行）判定 prompt，
  缺 marker ⇒ `prompt_command_missing` exit 1。
- **三连复发证据**：C38 现场（`docs/relay/stage-4-c39-inventory.md:60`、
  `stage-5-inventory.md:45`、`docs/relay/relay-spawn-output/60350ba7-….txt`
  「首跑 `.cjs` 222/9、`.ps1` 212/3 是末环 prompt 缺 `completionRule` 行导致接线检查假红；
  补回该行后全绿」）→ C39 记录 → C43 末环再次红（`blocked_on` 第 2 条）。
  C38 的人工解法是**补回一行标注「不执行」的 completionRule**，但生成配方没改 ⇒ 复发。
- **根因**：协议里的 prompt 改写配方（`protocol/AGENT-RELAY.md`「copy this prompt file over …
  and change nothing else」）**不要求保留 marker**；同时门禁**不区分末环形态**（末环本就不起下一环）。
- **建议**（二选一，推荐第 2 条）：
  1. `relay-wiring-check.cjs` 识别末环形态（`RELAY_STAGE` == 末环且明确「不起下一环」）时豁免该检查；
  2. 改写配方明确写死：**末环必须保留一行标注「不执行」的 completionRule**（与 C38 现场做法一致），
     并在 `relay-chain-guard` 里加一条自测钉住。

## F7 · 模型 id 多副本无单一真源 ⇒ 门禁字面量必然漂

- 值出现在 4 处：装置 `docs/relay/relay-runtime.json` 的 `spawn_command`、上游 `device/relay.json`、
  `tools/relay-capture-encoding-selftest.ps1:1157,1162` 与 `.cjs:779,803,811` 的 **`-Model auto` 字面量**、
  以及各链的 `model_policy`（本次仍是 provider 限定的 `minimax/MiniMax-M3`，与实际运行的
  `deepseek-v4.1-flash-1017` 不一致）。
- 2026-12-08 用户裁决已把权威值切到真实 provider id（`auto` 被 headless sidecar 400 拒），
  但**门禁字面量未同步** ⇒ C43 末环 2 组红（`blocked_on` 第 1 条）。
- **同族修法已有先例**：ecclaw 的 `tools/relay-wiring-check.cjs` 已改成
  「**取模板自身的 model token**，不写死 auto」（`modelIdx` / `templateModel`）。
- **建议**：capture 两份 selftest 同样从 descriptor 取 model token 断言；
  并把「模型 id 单一真源 + 改 provider 时必须重跑门禁」写进协议。

## F8 · 末环结束后 supervisor 不退出（孤儿进程）

- **实证**：`node tools/relay-supervisor.cjs`（PID 119024，start 15:21:56）在末环 15:33 收官后
  **仍存活到 18:36**，无子进程（sidecar 已退）、链锁 `FREE`、但 `.spawn-permit.json` 残留。
- 与既往「spawn 管道挂死 ⇒ 环看起来还在跑」同族：驱动等的是 stdout 管道 EOF，sidecar 死后管道不关。
- **建议**：驱动在 sidecar 退出后带超时自退（EOF 检测 + 强制结束子树 + 释放 permit + 记 inflight 收尾）。

---

## 补丁优先级（建议上游排期）

| 优先 | 项 | 工作量 | 落点 |
|---|---|---|---|
| P0 | F3 doctor 终态豁免 | 5 行 | `device/relay-ledger.ps1` |
| P0 | F6 末环 completionRule 复发 | 配方 1 句 + 自测 1 条 | `protocol/AGENT-RELAY.md` + `relay-chain-guard` |
| P1 | F5 复跑预算 + 隔离优先 | 协议 2 条 | `protocol/AGENT-RELAY.md` |
| P1 | F2 TTL 抬到 5400 + `renew_after` | 描述符 1 键 + 锁记录 1 键 | `device/relay-lock.ps1` / 安装器 |
| P1 | F1 看门狗（`relay-watch.ps1` + doctor 死环规则） | 新脚本 + doctor 1 规则 | `tool/scripts/` + `device/relay-ledger.ps1` |
| P2 | F7 模型 id 单一真源 | capture 2 文件改读 descriptor | `device/` + ecclaw `tools/` |
| P2 | F8 supervisor 自退 | 驱动 1 处超时 | 驱动层 |
| P2 | F4 stage 双身份 | 76 行增量（已写好） | `device/relay-ledger.ps1` |

## 附：本次未做（留给人工/上游）

- 本报告**未 commit、未 push** 到 `agentask-relay`。
- 未改 `device/*.ps1`、未改 `protocol/AGENT-RELAY.md`、未改 `tool/SKILL.md`（改上游装置属人工项）。
- ecclaw 侧已有同族修法在本地 commit `848971d`（未 push）：`stage_session_id` 重绑 +
  doctor `stage_session_mismatch` + `relay-runtime.json` 模型对齐 + `relay-wiring-check.cjs` 改读模板 model token。
