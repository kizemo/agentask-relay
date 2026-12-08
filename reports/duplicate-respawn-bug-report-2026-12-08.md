# 重复起环（duplicate respawn）缺陷 · 诊断与优化方案

> 报告人：ecclaw 项目会话（接力链重度用户方）
> 日期：2026-12-08
> 移交对象：agentask-relay 维护者
> 关联源仓：`F:\soft\00selfmade\agentask-relay`（真源 `device\` 与 `tool\templates\` 同源，改一处须同步另一处）
> 关联现场：`F:\soft\00selfmade\ecclaw`（C42 链已收官）、`F:\soft\00selfmade\flowmind`（孤儿链观察对象）

---

## 0. 一句话结论

**agentask-relay 存在设计缺陷：起环驱动 `relay-spawn.ps1` 只防「并发抢锁」，不防「上一实例还活着」——同一 stage 可以被合法地起第二次；且驱动同步阻塞、无超时、无进程树回收、失败路径会释放自己预领的锁，于是「超时/包装壳被杀」被上层读成「失败 ⇒ 重试」，最终出现同一环跑两次、两个写者并存、孤儿进程 12 小时不退。**

三类可分别落地的修复：

| 级别 | 方案 | 一句话 |
|---|---|---|
| **P0** | 起环改「登记—脱离—观察」三段式 | 起环命令**立即返回**，把子进程 pid 落进 in-flight 台账；同 stage 有活实例时机械拒起 |
| **P0** | 失败路径不再盲释放锁 + 进程树回收 | 区分「子进程真死了」与「包装壳被宿主杀了」；前者才释放锁，后者杀进程树后转 `blocked` |
| **P0** | 幂等键 | 台账 stage 记 `spawn_attempts[]`；同 stage 已有活尝试 ⇒ `SPAWN_REFUSED reason=stage_already_spawned` |
| P1 | permit TTL 与环时长同阶 | 现在 permit TTL 300 s，而单环实测 14–35 min ⇒ 过了 5 min 就不再挡第二次起环 |
| P1 | cc-haha 分支补回合/预算上限 | 现在 `--max-turns` 只有 claude-code 分支有，cc-haha 分支**一个上限都没有** |
| P1 | spawn-output 开始即落盘 | 现在是**跑完才写**，挂死期间盘上零痕迹（29 字节空壳就是证据） |
| P1 | 「超时 ≠ 失败」硬规则写进家规文本 | 现在 CLI 运行时（cc-haha/claude-code/codex）的 prompt 里**根本没有**交接闸门规则 |
| P2 | 上游化 ecclaw 私补三件套 | `tools/relay-supervisor.cjs` / `relay-wiring-check.cjs` / `relay-lock-recover.cjs` 是下游补丁，应回到源仓 |
| P2 | 修文档口径矛盾 | `protocol/AGENT-RELAY.md:496`「重复起环必然撞上 permit_consumed」与实现不符 |

---

## 1. 现象与证据链

### 1.1 案例 A：ecclaw C42「环 3 跑两次」——**不是**重复起环（先排除误判）

- 链 `relay-chain-20261208-171434`，四环 done，台账 `status=done`（终 sha `28BA7F65…8650`），锁 `LOCK_FREE`，活台账已 move。
- 会话 jsonl 五份：环1 `db5c18c4` · 环2 `d92d0da9` · 环3-① `1be58e28`（18:19–18:57）· 环3-② `4668ba81`（19:08–19:53）· 环4 `8f2e784b`。
- 环 3-① 的死因是**宿主桌面端切模型导致 sidecar 重启**，连带杀掉同 app-root 的无头环（外部事件），随后按 C39 先例 release 锁 + 重定向 `next_session_id` **重起了一次**。
- 结论：**ecclaw 侧的「跑两次」= 事故恢复重起 1 次，不是循环、不是重复起环**。判据：第二次是全新 session id（`4668ba81`），且台账 `next_session_id` 被显式改写。

### 1.2 案例 B：flowmind stage-3 controller `8b2347a1`——**真重复起环**

- controller 会话 `8b2347a1`：08:25 起下一环的 spawn **管道挂死**；09:15:57 自动重试一次，**第二次同样挂死**；进程 12 小时不退（260 MB / 1022 s CPU）。
- 台账：stage 3 `finished_at` 为空；stage 4/5 由别的路径跑完；整链 `status=blocked cur=5/7`，锁 FREE ⇒ 孤儿成立。
- 进程树特征：`bash.exe` 里 eval 着整条 `pwsh … relay-spawn.ps1 -Execute -AdoptLock -Model X 2>&1 | tail -N`，而下游 sidecar `cli` **已不在进程表里**（CLI 干完活退了，管道尾部收不到 EOF ⇒ bash/pwsh/cmd 永驻）。
- `docs/relay/relay-spawn-output/8b2347a1.txt` 仅 **29 字节**、mtime 停在数小时前 ⇒ 那次 spawn 根本没走完（正常完成的几 KB）。
- 结论：**同一 stage 的两次起环尝试并存 50 分钟**，第二次与第一次都在管道层挂死；这就是「重复起环」的用户可见形态。

### 1.3 案例 C：ecclaw 侧取证缺口（同一根因的旁证）

- `docs/relay/relay-spawn-output/` 只有环 4 的 `8f2e784b.txt`（5863 B），**缺 C42 环 1/2/3 的 spawn 日志**。
- 该目录被 `.gitignore` 排除 ⇒ `git status` 看不到 ⇒ 「没起过」与「起过但没落盘」在盘上无法区分。

### 1.4 三案对照

| 案例 | 是否同一 stage 重复起环 | 是否外部杀 | 是否管道挂死 | 是否有 in-flight 痕迹 |
|---|---|---|---|---|
| A（ecclaw 环 3-①） | 否（重起，换了 session id） | 是（宿主切模型） | 否 | 无（该目录被 ignore，且当时无落盘机制） |
| B（flowmind `8b2347a1`） | **是**（8:25 + 9:15 两次） | 否 | **是** | 只有 29 字节空壳 |
| C（ecclaw 环 1/2/3 日志缺失） | — | — | — | **零痕迹**（机制缺失） |

---

## 2. 现行机制盘点：能挡住什么 / 挡不住什么

### 2.1 四道并发闸门（`tool/SKILL.md:172-177`）

1. `FileMode.CreateNew` 原子锁 —— 防「两个会话同时写台账」。
2. 台账闸门 —— 防「起第二条链 / 链已 blocked / 触顶」。
3. 写集指纹 —— 防「两环写同一批文件」。
4. 台账回写 CAS（`relay-ledger.ps1 -ExpectSha256`）—— 防「基于过期视图回写」。

### 2.2 交接闸门 `prespawn` 的全部拒绝路径（`tool/templates/relay-lock.ps1:375-422`）

| 拒绝原因 | 退出码 | 拦的是什么 |
|---|---|---|
| `missing_session` | 6 | 调用方漏传 `-SessionId` |
| `chain_stopped` | 3 | 停止哨兵 `docs\relay\.stop` 存在 |
| `lock_missing` | 3 | 没有链锁 |
| `lock_not_mine` | 5 | 锁的持有者不是调用方 |
| `background_jobs_live` | 5 | **调用方自己登记**的后台作业还活着 |
| `permit_outstanding` | 3 | 存在**未消费且未过期**的 permit |

### 2.3 关键缺口

- **六条拒绝路径里没有一条问「这个 stage 的上一个实例还活着吗」**。`background_jobs_live` 只看**本会话自报**的 `docs\relay\.jobs.json`（`relay-lock.ps1:531-558`，SKILL.md:158 明说「自报登记，不登记的任务不会触发」）。
- **CLI 运行时链路（cc-haha / claude-code / codex）从不调用 `job-register`**：起环驱动 `relay-spawn.ps1` 全文没有 `job-register` / `job-clear` / `prespawn`（除预领锁那一次）字样 ⇒ 环的子进程**从未被登记为在飞作业**。
- **`$spawnGateRule`（交接闸门家规文本）只在 mcode 分支非空**：`tool/templates/start-relay.ps1:897` 先置空，`:899` 注释「mcode 用 session_create，没有驱动」，`:905` 才赋值 ⇒ **cc-haha 链的 prompt 里没有任何「先 prespawn、verify 消费 nonce、失败不许再起」的话**。CLI 运行时全靠脚本硬编码，agent 侧零约束。
- **`permit_outstanding` 只在「未消费 **且** 未过期」时拒**（`relay-lock.ps1:401-407`）⇒ permit 在 300 s 后过期即失去拦截力；且 permit 在**起环开始时**就被 adopt 消费掉（`relay-spawn.ps1:476-484`），**消费 ≠ 禁止再起**，只禁止第二次消费同一个 permit。

> **结论**：闸门体系防的是「两个会话抢同一把锁」，**不防「同一条链的同一 stage 起了两次」**。后者在现行机制下是**合法路径**。

---

## 3. 根因分析

> 行号均指 `F:\soft\00selfmade\agentask-relay\tool\templates\relay-spawn.ps1` 与 `relay-lock.ps1`（`device\` 下同名文件逐字一致，须同步改）。

### P0-1 · 缺「本 stage 已起过」的幂等键

- `:232-269` session id 解析优先级 = `-SessionId` → 台账 `next_session_id` → 新 UUID。
- **stage 没收尾 ⇒ `next_session_id` 不变 ⇒ 任何一次重试都会拿到同一个 session id**，于是第二次起环用**同一个 `--session-id`** 拉起第二个 CLI（`:358`）。两个进程写同一份会话 jsonl ⇒ 事实上的「同一环跑两次」。
- 驱动**没有**任何地方记录「stage N 已经在 T 时刻起过、pid 是 P」。

### P0-2 · 无 in-flight 判活：闸门不问「上一个还活着吗」

- 见 §2.2 / §2.3：六条拒绝路径无一涉及 stage 级在飞状态。
- `.jobs.json` 机制存在但**自报**，且 CLI 路径从不登记 ⇒ 实际等于没有。

### P0-3 · 失败路径会释放「自己预领的锁」，哪怕子进程还活着

- `:488-496 Release-PreAdoptedLock`：失败时 `relay-lock.ps1 -Action release -SessionId <新 sid>`。
- 调用点：`:548-551`（CLI 不存在）、`:564`（运行抛异常）、`:589-591`（子进程非零退出 `FAIL reason=runtime_run_failed` exit 3）。
- **致命场景**：宿主 Bash 工具超时把**包装壳**（bash/pwsh/cmd）杀了，子 CLI **活着**继续跑；但驱动在管道 EOF 异常路径上判定失败 ⇒ 释放锁 ⇒ **锁 FREE 而环在跑** ⇒ 下一轮/看门狗认为「可以起了」⇒ **第二个写者进场**。
- 这正是 flowmind 的形态：两次尝试各自都拿到了 permit（说明锁当时可拿），且第一次失败后锁被释放。

### P0-4 · 同步阻塞执行、无超时、无进程树回收

- `:557-568`：`$outLines = & $exeCmd.Source @cmdArgs 2>&1 | ForEach-Object { [string]$_ }` —— **驱动等子进程退出才返回**。
- 全文无 `Wait-Process` / `Start-Process` / `WaitForExit` / timeout ⇒ 单环 14–35 min（ecclaw 实测 18–45 min）的起环被当作一条普通命令跑。
- 宿主工具层超时 ⇒ 只杀包装壳 ⇒ 子进程成孤儿；驱动**没有**任何 `taskkill /T` 之类的树回收代码 ⇒ `| tail -N` 收不到 EOF ⇒ bash/pwsh/cmd 永驻（案例 B 的进程树特征）。

### P0-5 · cc-haha 分支没有任何回合/预算上限

- `:356-363` cc-haha 参数：`cli prefix / --output-format json / --session-id / --add-dir / [--model] / [--permission-mode] / [--allowedTools] / --settings / [--max-budget-usd]`。
- `:364-389` 的 `--max-turns` 探测**只在 claude-code 分支**（且探测不到就丢弃，只 WARN）。
- ⇒ **ecclaw 用的 cc-haha 运行时既无 `--max-turns` 也无预算上限（除非显式传 `-MaxBudgetUsd`）** ⇒ 卡住的子进程可以无限跑。

### P0-6 · spawn-output 落盘太晚（跑完才写）

- `:569-587`：先取 `$LASTEXITCODE`，再把输出写 `docs\relay\relay-spawn-output\<requestedSessionId>.txt`（UTF-8 无 BOM），失败只 WARN `output_not_written`。
- ⇒ **挂死期间盘上零证据**（案例 B 的 29 字节空壳、案例 C 的整目录缺失）。

### P0-7 · 没有「超时 ≠ 失败」的契约（agent 侧无从判断）

- `protocol/AGENT-RELAY.md` / `tool/SKILL.md` / 各项目 `RELAY-ADAPTATION.md` 里**没有一条**写「起环包装层超时后，先判活再决定是否重试」。
- 反过来，`protocol/AGENT-RELAY.md:496` 写的是「permit 一经消费即失效；**重复起环必然撞上 permit_consumed**」——**这句与实现不符**（permit 在起环开始就被消费；第二次起环拿到的是**新** permit，只有「消费同一个 permit」才撞 `permit_consumed`）。文档给了 agent 一个**虚假的安全感**，正是它促成「撞到 permit_consumed 就再起一次」的错误心智模型。

### P0-8 · 失败语义把「包装层事件」冒充「环失败」

- 驱动退出码：`0` 成功 / `2` 参数非法 / `3` CLI 缺失·运行失败·锁转交失败 / `4` 跑完但取不到 session id（SKILL.md:156）。
- `3` 混合了「确实没起」与「起了但我不知道它活得怎么样」⇒ 上层无法区分 ⇒ **一律按失败处理 ⇒ 重试**。

---

## 4. 优化方案

### 4.1 方案总览

| 编号 | 级别 | 方案 | 触及文件 | 是否改行为 |
|---|---|---|---|---|
| A | P0 | 起环三段式：登记—脱离—观察 | `relay-spawn.ps1`（新增 `-Mode background`）、新增 `docs\relay\.spawn-inflight.json` | 是（新增模式，先 opt-in） |
| B | P0 | 失败路径不盲释放锁 + 进程树回收 | `relay-spawn.ps1` | 是 |
| C | P0 | 幂等键：`stage_already_spawned` 拒绝 | `relay-spawn.ps1` + `relay-lock.ps1`（新动作 `inflight-check`） | 是 |
| D | P1 | permit TTL 与环时长同阶 | `relay-lock.ps1:99` | 是 |
| E | P1 | cc-haha 分支补回合/预算上限 | `relay-spawn.ps1:356-363` | 是 |
| F | P1 | spawn-output 开始即落盘 + 流式追加 | `relay-spawn.ps1:569-587` | 是 |
| G | P1 | 「超时 ≠ 失败 / 重复起环」硬规则进家规文本 | `protocol/AGENT-RELAY.md` · `tool/SKILL.md` · `start-relay.ps1`（`$spawnGateRule` 扩到 CLI 运行时） | 是 |
| H | P2 | 上游化 ecclaw 私补三件套 | 新增 `tool/templates/relay-supervisor.cjs` 等 | 否（新增） |
| I | P2 | 模型策略从台账取 | `relay-spawn.ps1` / `start-relay.ps1` | 是 |
| J | P2 | 修文档口径矛盾 | `protocol/AGENT-RELAY.md:496` | 否（改字） |

### 4.2 方案 A（P0）· 起环改「登记—脱离—观察」三段式

**问题**：`:557-568` 同步阻塞；父壳一死，子进程成孤儿，且盘上无痕。

**改法**：给 CLI 运行时加 `-Mode background`（默认仍 `foreground`，下个大版本再翻默认）：

1. `Start-Process` 起子进程（`-PassThru` 得 pid，`-RedirectStandardOutput` 指向 `relay-spawn-output\<sid>.txt`），**不等待**。
2. **立刻**写 `docs\relay\.spawn-inflight.json`（原子写）：
   ```json
   { "stage": 3, "session_id": "<sid>", "pid": 12345, "started_at": "<iso>",
     "prompt_file": "<abs>", "output_file": "<abs>", "runtime": "cc-haha", "model": "auto" }
   ```
3. **立刻**在 spawn-output 写文件头（`SPAWN_INFLIGHT pid=… sid=… stage=… started_at=…`），子进程 stdout **流式追加**到同一文件（解决 P0-6）。
4. 打印契约行并 **exit 0**（不再等整环）：
   ```
   SPAWN_INFLIGHT pid=12345 sid=<sid> stage=3 started_at=<iso> inflight=docs\relay\.spawn-inflight.json
   SPAWN_SPAWN_OK session_id=<sid> mode=background pid=12345
   ```
   退出码语义：`0` = **已登记并已脱离**（不是「环已完成」）——上游必须改口径。
5. **观察者**（新增 `relay-watch.ps1`，或并入既有 watcher）：轮询 in-flight 记录；pid 已退出 ⇒ 收尾（解析 `session_id`、写 spawn-output 尾注、按需 release/adopt 锁、把 attempt 记进台账）；pid 仍活 ⇒ 打印 `SPAWN_INFLIGHT still_running pid=…`，**任何链路不得再起同一 stage**。

**风险**：调用方「起环成功」的判据从「exit 0 且拿到 sid」变成「exit 0 且拿到 sid + pid」；既有项目（ecclaw 等）的家规文本需同步 ⇒ 见 §4.10 兼容。

### 4.3 方案 B（P0）· 失败路径不盲释放锁 + 进程树回收

**问题**：P0-3 / P0-4。

**改法**：

1. 驱动起子进程时记下 **child pid**（`Start-Process -PassThru` 或从 `$LASTEXITCODE` 之前的 `Start-Job`/`Process` 对象取）。
2. 失败分支分流：
   - **子进程确已退出**（`Get-Process -Id $childPid` 不存在 / 已 exit code）⇒ 才 `Release-PreAdoptedLock`，并把 `FAIL reason=runtime_run_failed` 记为**真失败**。
   - **包装壳被宿主杀了、子进程状态未知** ⇒ **不释放锁**；改为：写 `docs\relay\.spawn-inflight.json` 的 `state=orphan`、杀进程树、`exit 3` 且 `FAIL reason=wrapper_killed_child_unknown` ⇒ 上层看到的是「**状态未知，请人工判活**」，不是「失败，可重试」。
3. **进程树回收**：新增内部函数 `Stop-ProcessTree([int]$pid)`：Windows 用 `taskkill /PID <pid> /T /F`，其余平台按子进程表递归 ⇒ 挂在 `:589-591` 与 `Release-PreAdoptedLock` 之前调用，避免 `| tail -N` 永挂。

### 4.4 方案 C（P0）· 幂等键与机械拒起

**问题**：P0-1 / P0-2。

**改法（两处，双保险）**：

1. `relay-lock.ps1` 新增动作 `-Action inflight-check -Stage <n>`：
   - 读 `docs\relay\.spawn-inflight.json`；若该 stage 有记录且其 pid **仍活** ⇒
     `SPAWN_REFUSED reason=stage_already_spawned stage=<n> pid=<pid> sid=<sid>` **exit 5**（与 `background_jobs_live` 同级）。
   - 若记录存在但 pid 已死 ⇒ 打印 `SPAWN_INFLIGHT stale stage=<n> pid=<pid> hint=the previous attempt died; clear it with -Action inflight-clear` **exit 3**（让人/看门狗先决定，而不是自动重试）。
2. `relay-spawn.ps1` 在**构造命令之前**调用一次 `inflight-check`，命中即 `FAIL reason=stage_already_spawned` **exit 3**，**不起任何进程**。
3. 台账侧：每个 stage 记 `spawn_attempts[]`（`attempt_id` / `session_id` / `pid` / `started_at` / `ended_at` / `outcome` / `ended_by`），由 `relay-ledger.ps1` 的 patch 机制化 ⇒ 「这个 stage 起过几次、每次结局如何」可审计，重复起环一眼可查。

### 4.5 方案 D（P1）· permit TTL 与环时长同阶

- 现状：`relay-lock.ps1:99` `$permitTtlSeconds = 300`；实测单环 14–35 min（ecclaw 18–45 min）。
- 改法：TTL 由常量改为**可配**（`relay-lock.ps1 -TtlSeconds`，默认提到 3600 或按台账 `link_timeout_s`），并在 `prespawn` 输出里 `expires_in_s=` 反映实际值。
- 补充：`prespawn` 对**同 stage 已消费过的 permit** 也应留下痕迹（`permit.history[]`），使「本 stage 上一张 permit 何时消费、消费给谁」可查。

### 4.6 方案 E（P1）· cc-haha 分支补回合/预算上限

- `:356-363` 的 cc-haha 参数里加入 `--max-turns`（探测 `--help` 得知晓才加，与 claude-code 分支同法：`:364-389` 那段逻辑抽成公用函数 `Resolve-TurnCapFlag`）+ 预算 `--max-budget-usd`。
- 目标：**卡住的环最多跑 N 回合就退出**，不留无限期孤儿。

### 4.7 方案 F（P1）· spawn-output 开始即落盘 + 流式追加

- 现状：跑完才写（`:569-587`），挂死期间零痕迹。
- 改法：`Start-Process -RedirectStandardOutput <file>` + `-RedirectStandardError <file2>`（或 `2>&1` 合并）⇒ 子进程输出**边跑边落盘**；驱动在**起手**就创建文件并写头（`SPAWN_INFLIGHT …` / `SPAWN_COMMAND …`），结束时再补尾注（`SPAWN_EXIT code=…`）。
- 效果：任何时刻判活都能看这个文件：**文件存在且只有头 ⇒ 起过且可能还活着**；**文件有尾注 ⇒ 已结束**。

### 4.8 方案 G（P1）· 「超时 ≠ 失败 / 重复起环」写进家规文本

- `start-relay.ps1:897-905`：把 `$spawnGateRule` **从「仅 mcode」扩到所有运行时**（CLI 运行时同样用 `prespawn` + `verify -Nonce`，driver 已经这么做了，只是 prompt 没告诉 agent）。
- 在 `protocol/AGENT-RELAY.md` 与 `tool/SKILL.md` 增一节「重复起环的处置口径」，至少包含：

  > 1. 起环命令超时/被杀 **不等于** 环失败。先跑 `relay-lock.ps1 -Action gate-status` 与 `inflight-check -Stage <n>` 判活。
  > 2. 有活实例 ⇒ **不得再起同一 stage**；写 `status=blocked` + note，说明「上一实例 pid=… 仍在跑」，停链等人。
  > 3. 上一实例已死 ⇒ 先按 §「进程树回收」确认无残留，再重起；重起必须换 `session_id`。
  > 4. **任何情况下不得对同一 stage 并行起两个实例**；permit 被消费 ≠ 禁止再起。

- 同时删/改 `protocol/AGENT-RELAY.md:496` 那句错误断言（见 §4.9 J）。

### 4.9 方案 J（P2）· 修文档口径矛盾

| 位置 | 现文 | 事实 | 建议 |
|---|---|---|---|
| `protocol/AGENT-RELAY.md:496` | 「permit 一经消费即失效；重复起环必然撞上 `permit_consumed`」 | permit 在**起环开始**就被 adopt 消费（`relay-spawn.ps1:476-484`）；第二次起环拿到的是**新** permit，不撞 `permit_consumed`；且 300 s 后过期 | 改为：「permit 只保证**一次消费**与**一次锁归属轮转**，**不阻止同 stage 另起一次**。同 stage 的重复起环由 `inflight-check` 拒绝。」 |
| `protocol/AGENT-RELAY.md:469`（verify 拒绝清单） | 列了 `permit_consumed` 等 7 项 | 与实现一致 | 保留，但加注「这些只管 permit，不管 stage」 |

### 4.10 方案 H / I（P2）· 上游化下游私补

ecclaw 侧以下三件**不在源仓**，是下游自建补丁，建议上游化（否则每个项目都要自己重造）：

| 下游文件 | 作用 | 上游化要点 |
|---|---|---|
| `tools/relay-supervisor.cjs` | 起环透明包装器；**默认无超时**（子进程 options 里根本没有 `timeout` 键）、`--driver-timeout-ms` 仅供自测；exit 3 时回收锁并**只重跑一次** | 与方案 A 合并：supervisor 的「默认无超时」正是在掩盖 P0-4；上游化时应**改成显式的 `--detach` 语义**而不是「无超时」 |
| `tools/relay-wiring-check.cjs` | 校验 `relay-runtime.json` 的 `spawn_command` 与 prompt 内嵌命令逐字一致、supervisor 默认无超时 | 变成源仓 `tool/scripts/relay-wiring-check.cjs`，随安装器一起发 |
| `tools/relay-lock-recover.cjs` | 消费 `SPAWN_HINT_V1`，从死链手里回收锁 | 同上；且应与方案 C 的 in-flight 台账合并 |

模型策略（方案 I）：现在 `-Model auto` 是 ecclaw 在 `docs/relay/relay-runtime.json` 的 `spawn_command` 里**私补**的，源仓默认没有。建议源仓让 `relay-spawn.ps1` 支持 `-ModelFrom ledger`（读 `docs/relay.json` 的 `model_policy.preferred`），避免每个项目各写一份 descriptor。

### 4.11 实施顺序建议

1. **P0-C + P0-A 的最小版**（幂等键 + in-flight 台账 + 起手落盘）—— 改动小、收益最大，先把「同 stage 重复起环」机械挡住。
2. **P0-B**（锁释放口径 + 进程树回收）—— 让「超时」不再被误读成「失败」。
3. **P1-F / P1-D / P1-E / P1-G** —— 证据链与家规文本。
4. **P1-A / P2-H / P2-I** —— 背景化与上游化。
5. **P2-J** —— 文档口径。

---

## 5. 验收标准（可执行断言）

| 编号 | 场景 | 期望 |
|---|---|---|
| V1 | 同 stage 在前一实例存活时再次起环 | 驱动**不拉起任何进程**，输出 `SPAWN_REFUSED reason=stage_already_spawned`，exit 3/5 |
| V2 | 前一实例已死但记录未清 | 输出 `SPAWN_INFLIGHT stale`，exit 3，**不自动重试** |
| V3 | 起环包装层被宿主杀掉、子进程存活 | 锁**保持被占用**；in-flight 记 `state=orphan`；输出 `FAIL reason=wrapper_killed_child_unknown`；子进程树被回收 |
| V4 | 起环包装层被宿主杀掉、子进程已死 | 释放锁；`FAIL reason=runtime_run_failed`；in-flight 记 `state=dead` |
| V5 | 起环进行中 | `relay-spawn-output\<sid>.txt` **已存在**且头部含 `SPAWN_INFLIGHT`；`relay-lock.ps1 -Action gate-status` 显示 `inflight=1 pid=…` |
| V6 | 单环跑超 permit TTL | 第二次 prespawn 被 `permit_outstanding` 或 `stage_already_spawned` 拒（不得放行） |
| V7 | cc-haha 运行时卡死 | 子进程在 `--max-turns` 上限处自行退出；不留无限期孤儿 |
| V8 | 同一 stage 连续起两次（人为） | 台账 `stages[n].spawn_attempts` 长度 = 2 且两条 `outcome` 可见 |

---

## 6. 回归测试建议（`scripts/selftest.ps1` 新增 case）

现仓 selftest 214 KB、已覆盖锁并发、permit、编码、逐字一致等。新增 **case b43**（沿用既有 `B25Run` 风格）：

- b43-1：`inflight-check` 对「同 stage 活实例」返回 exit 5 + `stage_already_spawned`。
- b43-2：`inflight-check` 对「同 stage 死实例」返回 exit 3 + `stale`。
- b43-3：驱动在命中 `stage_already_spawned` 时**不调用任何运行时**（断言子进程计数为 0）。
- b43-4：`-Mode background` 起环 → 驱动 exit 0 且在 1 s 内返回；in-flight 台账有 pid；`.txt` 头部含 `SPAWN_INFLIGHT`。
- b43-5：后台模式下子进程退出后，观察者把 `state` 置 `dead` 并追加尾注 `SPAWN_EXIT`。
- b43-6：模拟「包装壳被杀、子进程存活」⇒ 锁仍被占用 + `state=orphan` + 子进程树被回收（断言 pid 不存在）。
- b43-7：`device\` ↔ `tool\templates\` **逐字一致**（既有检查对新文件也要覆盖）。
- b43-8：文档断言 —— `protocol/AGENT-RELAY.md` 不再出现「重复起环必然撞上 permit_consumed」字样（防回归）。

---

## 7. 兼容与迁移注意

1. **双份同步**：`device\` 与 `tool\templates\` 的同名文件逐字一致（既有 selftest 覆盖）。新增文件也要双份落。
2. **安装器渲染**：`tool/scripts/install-relay.ps1` 会把家规块注入目标项目的 `AGENTS.md` / `CLAUDE.md`（`<!-- BEGIN RELAY-PORT -->`）。改 `SKILL.md` / `AGENT-RELAY.md` 模板 ⇒ **已安装项目的家规文本与新模板不一致** ⇒ 需要一次「重新安装或接受差异」的策略（安装器本身幂等：重复执行不重复注入）。
3. **退出码语义变更**（方案 A）：CLI 运行时 `relay-spawn.ps1 -Execute` 的 `0` 从「环已完成」变成「已登记并脱离」。所有依赖旧语义的调用方（含 ecclaw 的 `tools/relay-supervisor.cjs`）需同步 ⇒ **建议先加 `-Mode background`（opt-in），观察一个版本再翻默认**。
4. **既有链不受影响**：老链的台账没有 `spawn_attempts`，读取端必须容忍缺字段（缺省视为空数组）。
5. **不得改铁律**：`docs\relay\*.ps1` 是安装器安装到目标项目里的，**目标项目不得手改**（改了会被下次安装覆盖）；本报告的所有改动都应落在 `device\` / `tool\templates\` / `tool/scripts\` / `protocol\` 这几个源侧位置。

---

## 8. 移交清单（文件级）

| 动作 | 文件 | 备注 |
|---|---|---|
| 改 | `tool/templates/relay-spawn.ps1` + `device/relay-spawn.ps1` | 方案 A/B/C/E/F（两份须逐字一致） |
| 改 | `tool/templates/relay-lock.ps1` + `device/relay-lock.ps1` | 方案 C/D（新增 `inflight-check` / `inflight-clear` 动作 + TTL 可配） |
| 改 | `tool/templates/start-relay.ps1` + `device/start-relay.ps1` | 方案 G（`$spawnGateRule` 扩到 CLI 运行时） |
| 改 | `protocol/AGENT-RELAY.md`（+ `tool/templates/AGENT-RELAY.md`） | 方案 G/J 文案 |
| 改 | `tool/SKILL.md` | 方案 G/J 文案 + 新动作说明 |
| 新增 | `tool/templates/relay-watch.ps1` + `device/relay-watch.ps1` | 方案 A 的观察者（可选，见 §4.2） |
| 新增 | `tool/templates/relay-supervisor.cjs` 等 | 方案 H（上游化 ecclaw 私补） |
| 改 | `scripts/selftest.ps1` | 方案 A–C 的 b43 用例 |
| 改 | `MANIFEST.txt` / `scripts/refresh-manifest.ps1` | 新增文件需进清单 |
| 改 | `HANDOFF.md` | 记录本次诊断与改动（该文件是本仓的滚动交接账） |

---

## 9. 红线与「不做什么」

- **不删用户文件**：本方案**不涉及任何删除语义**；`.spawn-inflight.json` 只增不删，清理靠显式 `-Action inflight-clear`。
- **不动另一仓**：ecclaw / flowmind 的台账与锁**不在本方案作用域**；历史孤儿进程树已在各自会话内按「四证判活」处置完毕（只结束进程，未删文件、未动 git）。
- **不伪造状态**：`inflight` 记录宁可写 `state=unknown` 也不写 `dead`；观察者不能确认就不确认。
- **不把 agent 自觉当机制**：方案 G 是**补充**文本，真正的强制在方案 A/C（机械拒起）。**只有文案没有闸门 = 没修。**

---

## 附录 A · 判据表（给 agent 用：能不能再起同一环？）

| 观察 | 判定 | 动作 |
|---|---|---|
| `gate-status` 显示 `inflight` 有记录且 pid 活 | **不得再起** | 写 `blocked` + note（含 pid），停链等人 |
| in-flight 记录存在、pid 已死 | **先清再起**，且换 session id | `inflight-clear` → 重起 |
| spawn-output 文件有 `SPAWN_INFLIGHT` 头、无 `SPAWN_EXIT` 尾 | 可能还活着 | 先判活（pid / 锁 holder / jsonl mtime） |
| spawn-output 有 `SPAWN_EXIT` 尾 | 已结束 | 可按需重起 |
| 锁 `LOCK_FREE` 但 in-flight 记录仍在 | **异常态**（有人释放了活实例的锁） | 写 `blocked`，不要自行恢复 |
| 台账 `stage.finished_at` 非空 | 该 stage 已完成 | 不该再起 |

## 附录 B · 四证判活（沿用 ecclaw 侧已沉淀的口径）

1. **台账**：`status` + 该 stage 的 `finished_at` + `next_session_id`。
2. **锁**：`relay-lock.ps1 -Action status` → `LOCK_FREE` / `LOCK_HELD holder=…`。
3. **进程树**：`Get-CimInstance Win32_Process` 逐级看父子链；挂死特征 = bash 里 eval 着整条 `pwsh … relay-spawn.ps1 … | tail -N` 而下游 sidecar **已不在进程表**。
4. **spawn-output 字节数**：只有几十字节且 mtime 停在几小时前 ⇒ 那次 spawn 根本没走完。

> 口径提醒：**「同一环出现两个实例」有两种成因** ——
> ① *管道挂死 + 自动重试*（同一次起环的两次尝试都卡在管道上），
> ② *进程被外部杀死 + 重起该环*（换了 session id）。
> 判据 = spawn-output 字节数 + 进程树 + 事故记录，**不可只看次数**。
