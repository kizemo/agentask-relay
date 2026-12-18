---
name: agentask-relay
description: Install the unattended relay (auto-advance) kit into any git project so that a single prompt can start a continuous, self-advancing session chain with one-writer-per-project locking. Use when the user asks to 给别的项目装自动接力/自动推进装置, 把接力链搬到别的项目, port the relay kit to another repo, or make unattended auto-advance available in another project.
---

# agentask-relay —— 把「无人值守接力链」装置装进任意项目

一次性安装，之后**只要一句 Prompt** 就能在目标项目内启动连续接力任务。

## 它装了什么

| 目标路径 | 作用 |
|---|---|
| `<repo>\docs\relay\start-relay.ps1` | 启动器：工作区校验 + 并发闸门 + 取锁 + 台账初始化（只新建不覆写）+ 生成接力 prompt |
| `<repo>\docs\relay\relay-ledger.ps1` | 台账写闸门：写锁 + CAS(`-ExpectSha256`) + 只追加不变式 + 写后回读；动作只有 `-Action status` / `-Action commit` / `-Action doctor` / `-Action migrate-hint`，`-DryRun` 可先验。`doctor` 与 `migrate-hint` **都只读**：不取锁、不写一字节；`doctor` 报台账自相矛盾处（`DANGLING …`），`migrate-hint` 报旧 schema 的迁移建议（`MIGRATE_HINT …`，只建议、不迁移）。干净 / 无建议 exit 0，有 findings / 有建议 exit 3 |
| `<repo>\docs\relay\relay-lock.ps1` | 互斥锁：`FileMode.CreateNew` 原子创建，保证一个项目同时只有一个写会话 |
| `<repo>\docs\relay\relay-spawn.ps1` | 起环驱动（**仅 CLI 运行时用**）：把接力 prompt 交给 `claude -p` / `codex exec` 无头子进程，取回会话 id 并转交锁；默认只干跑，加 `-Execute` 才真跑。子进程在**链仓工作目录**内启动（`--add-dir` 只放宽权限、不改 cwd），权限模式默认 `bypassPermissions`（无人值守不提问），原始输出落盘 `docs\relay\relay-spawn-output\`。**铁律**：`claude` 的所有旗标必须写在 prompt **之前**，prompt 放最后，否则整批旗标被丢弃（拿不到 JSON、`session_id` 丢失、模式回落 `default`）；配方与实测见 `references/claude-code-permissions-2026-11-25.md`；**临时夹具跑真链必须加 `-EphemeralWorkspace`**（子进程建的项目条目会被驱动挪出登记册、转写留证），机制见 `references/claude-project-registry.md`；**B43 在飞闸门**：驱动在构造/启动任何进程**之前**先领在飞台账（`relay-lock.ps1 -Action inflight-claim`），同阶段或同 session 已有活尝试 ⇒ `FAIL reason=stage_already_spawned` + `exit 3`，**一个进程都不起**（协议 §15） |
| `<repo>\docs\relay\relay-watch.ps1` | 看门狗（**观察者，不是第六道闸门**，协议 §16）：轮询在飞台账，判「当前阶段的会话已死、而链还标着 running」（死环）。`-Once` 只判一次、只打印、**不写任何文件**；循环模式每轮写一行 `WATCH state=…` 到 stdout 与 `docs\relay\relay-watch.log`；`-AutoRespawn` **默认关**（方向是「宁可阻塞、不可双写」）。DEAD 时走收尾四步：证据文件补 `SPAWN_EXIT code=watchdog` → `relay-lock.ps1 -Action inflight-record -State failed` → 经 `relay-ledger.ps1 -Action commit`（CAS + 先 `-DryRun`）追加 `status=blocked` + 清 `next_session_id` → `relay-lock.ps1 -Action release` 释放死链的锁；**不假装还在跑**。单看门狗锁 `docs\relay\.relay-watch.lock`，第二个看门狗 exit 4。**链级墙钟上限 `-ChainMaxSeconds` 默认 21600（6 h，0 = 关）**：attempt 年龄超限且链还在 RUNNING/SUSPECT ⇒ 判 DEAD（`reason=chain_wall_clock_exceeded`）⇒ **先杀该 attempt 的进程树**（运行时 + 驱动）再走收尾四步；`-Once` 只报告不杀进程。收尾第 3 步的台账补丁**只传绝对路径**（闸门按进程 CWD 解析相对路径会判 `patch_missing`，两个补丁全被跳过 ⇒ 台账永远停在 `running`，看门狗此后永久空转）；补丁被拒时闸门理由写进 `detail=`，块写失败则在**下一轮重试** `blocked` 补丁（B50 修复） |
| `<repo>\docs\relay\relay-notify.ps1` | 播报器（**R1，2026-12-18 增补**）：把「链在跑 / 跑完了 / 卡住了」变成一读就知道的事实。起环成功后 `start-relay.ps1` **自动拉起**它（分离后台进程，`-Action watch -IntervalSec 20 -MaxMinutes 240`），每轮重写 `docs\relay\chain-status.json`（状态 / 当前环 / 末次 attempt / 各环产物 / 人工项）；状态迁移到 `done` / `blocked` 时**自动**追加 handoff 状态段（`RELAY-STATUS-BEGIN`…`RELAY-STATUS-END`，append-only）、更新 prompt 指针、写 `docs\relay\CHAIN-RESULT.md`、弹桌面通知（best-effort）—— **链收官不需要任何人在场**。人工随时可单查：`relay-notify.ps1 -Action status` ⇒ 打印一行 `CHAIN_STATUS status=… stage=…/… attempt=… state=…` |
| `<repo>\docs\AGENT-RELAY.md` | 通用协议（自包含、仓库相对路径，可直接搬） |
| `<repo>\docs\RELAY-SOP.md` | 操作规程 |
| `<repo>\docs\RELAY-ADAPTATION.md` | **本项目裁决骨架**（写集 / 门禁 / 模型策略）；首次运行自动探测默认值 + 生成提问包，答案经 `-AnswersFile` 回填（见「装完之后必须做的两件事」） |
| `<repo>\AGENTS.md` | 受管家规块 `<!-- BEGIN RELAY-PORT -->`（幂等注入，不重复、不覆盖项目自己写的规则） |
| `<repo>\docs\plan-relay.md` | 计划文档（未指定 `-PlanDoc` 且未探测到既有计划时自动生成） |
| `<repo>\docs\relay\ACTIVATION-PROMPT.txt` | **激活包**：目标确认轮（B33）+ 起链的四步命令 + 一句话激活语 |
| `<repo>\docs\relay\install-report.md` | 安装报告（文件清单、sha16、自检结果） |

**它绝不写 `docs\relay.json`** —— 台账由启动器在激活那一刻创建，安装器只读不碰。

## 怎么调用

在**任意会话**里执行一次安装：

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "<skill目录>\scripts\install-relay.ps1" `
  -RepoRoot "<目标仓库绝对路径>" `
  -Target "<本轮目标批次>" `
  [-PlanDoc "<仓库相对路径的计划文档>"] `
  [-StageTitles "1. xxx;2. yyy"] `
  [-MaxStages 6] [-WorkspaceDir "<仓库根>"] [-TtlSeconds 1800] [-Force] `
  [-AnswersFile "<仓库相对路径的答案 JSON>"] `
  [-Runtime mcode|claude-code|codex|openclaw]
```

- 退出码 `0` = 装好；`2` = 参数/工作区非法；`5` = 自检不过。装完会顺带跑一次启动器干跑，干跑结果只记录不拉低退出码（`3` 链已在跑 / 台账 blocked 或耗尽、`4` 锁被占 —— 都不影响安装本身）。
- `-MaxStages` / `-TtlSeconds` 是**字符串参数**，脚本自己解析：非整数或越界 ⇒ `FAIL reason=max_stages_invalid` / `FAIL reason=ttl_invalid`，退出码 `2`。写成 `[int]` 会让参数绑定器先拒掉，进程以 `exit 1` + 栈信息结束，而契约里没有 `1`。
- `-Runtime` 指定目标会话跑在哪个运行时上（默认 `mcode`）。它同时决定**家规落到哪些文件**与**下一环怎么起**，见下面「运行时适配」。不认识的运行时响亮失败（`FAIL reason=runtime_unsupported`，退出码 `2`），不静默退回默认。
- `-PlanDoc` 省略时会自动探测 `docs\plan-*.md` / `docs\plans\*.md` / `docs\superpowers\plans\*.md`；探测到多份会告警（`WARN plan_doc_ambiguous`）并退回新建 `docs\plan-relay.md`。**安装器是唯一允许创建计划文档的地方**，启动器只解析、绝不创建（见「装置契约」）。
- `-AnswersFile` 把用户对三项裁决（写集 / 门禁 / 模型）的答案回填进 `docs\RELAY-ADAPTATION.md`：解析答案 → 逐键覆盖探测值 → **只重写 §3/§4/§5**（§6 之后的手改内容不丢）→ 打印 `ADAPT_CHECK doc=… placeholders=N source=answers`。答案文件缺失 / 解析失败 / 为空分别 `FAIL reason=answers_file_missing|answers_file_unparsable|answers_file_empty`，退出码 `2`。
- 答案文件夹带不认识的键时打 `WARN adaptation_answers_unknown_keys ignored=…` 继续装，陌生键不写进文档；但**一个可用键都没有**时是 `FAIL reason=answers_file_unknown_keys`（退出码 `2`），不当成空文件放过。
- 确认口径：8 个键全部答了才是 `ADAPTATION_STATUS=confirmed`；答了一部分是 `partial`（并打 `WARN adaptation_answers_partial applied=N/8 missing=…`），一个都没答是 `pending`。`ADAPTATION_SOURCE=defaults|answers` 说的是来源文件，确认程度看 `ADAPTATION_STATUS`。
- **幂等**：重复执行不产生重复家规块、不覆盖项目自己改过的文件（`SKIP ... kept`）。要强制覆盖用 `-Force`。装完看见 `ADAPT_CHECK ... placeholders=0` 即表示 §3/§4/§5 既无残留 `TODO`、也无未替换占位符。
- 已有未受管的接力家规时**收编**（adopt）该段并加标记，不追加第二份。收编判据是双层的：
  1. 标记块已存在 → `present_kept`；
  2. 标题命中「接力 / relay / 自动推进」→ `reason=title` 包裹收编；
  3. 标题不含关键词时按 **内容指纹**打分 —— 真实信号共 **11 条**：`relay.json` / `relay-lock` / `start-relay` / `relay-ledger` / `AGENT-RELAY` / `ACTIVATION-PROMPT` / `session_create` / `in_progress` / `max_stages` / `next_session_id` / `awaiting_user`，**单节命中 ≥4 条**即包裹收编（`reason=content_signature`）；
  4. **≥2 节都合格则不猜** → `WARN agents_relay_section_ambiguous matches=N` + 追加托管块，提示人工把接力规则合并成单一章节。

  原始内容一律保留，包裹不删字。

## 运行时适配（MCode / Claude Code / Codex CLI / cc-haha / OpenClaw）

装置本体一套，**运行时**决定两件事：**家规落到哪些文件** + **下一环怎么起**。

| `-Runtime` | 家规落点 | 下一环怎么起 | 需要起环驱动 |
|---|---|---|---|
| `mcode`（默认） | `AGENTS.md` | 内置 `session_create` 工具 | 否 |
| `claude-code` | `AGENTS.md` **+** `CLAUDE.md` | 无头 `claude -p` 子进程 | 是 |
| `codex` | `AGENTS.md` | 无头 `codex exec` 子进程 | 是 |
| `cc-haha` | `AGENTS.md` | 无头 CLI 子进程（`relay-spawn.ps1 -Runtime cc-haha`，见协议 §10.8） | 是 |
| `openclaw` | `AGENTS.md` | 运行时自带的 `sessions_spawn` 工具 | 否（但要手动走 permit 闸门转交锁） |

- **Claude Code 必须双写**：它读 `CLAUDE.md`，只有仓库没有 `CLAUDE.md` 时才回退读 `AGENTS.md`；
  仓库里只要存在 `CLAUDE.md`，`AGENTS.md` 里的家规就被整份遮蔽 ⇒ 装完看着像成功、链起不来。
  装完复核看两行：`AGENTS_MARKERS begin=1 end=1` 与 `CLAUDE_MARKERS begin=1 end=1`。
- **CLI 运行时的链形态不同**：下一环是**跑完即退的无头子进程**，链靠「本环自己再跑一次 spawn 命令」推进；
  MCode 的下一环是常驻会话。
- **锁转交只有一条路：permit 闸门**（协议 §10.7）：先 `relay-lock.ps1 -Action prespawn -Stage <本环号>` 领一次性 nonce，起环后 MCode / OpenClaw 走 `-Action verify -SessionId <id> -Nonce <nonce>`；CLI 的 `relay-spawn.ps1 -AdoptLock` 内部自动走 prespawn → `-Action adopt -SessionId <id> -Nonce <nonce>`。裸 adopt（无 permit/nonce）必被拒（`permit_required`）。
- **CLI 链的 session id 由启动器分配**：MCode 的会话 id 是 `session_create` 返回的，CLI 运行时没有这种回传，所以启动器预先分配一个 UUID，同时写进台账 `next_session_id` 与 prompt 的 `RELAY_SESSION_ID=` 行；子环据此 renew / release 锁，驱动从台账读它（`source=ledger`）。`claude --session-id` 在部分版本上不被遵守，**别把运行时的内部会话 id 当成链的 session id**。
- **换运行时必须重装**（`-Force`），否则家规块、`docs\RELAY-ADAPTATION.md`、激活包三处会各说各话。
- 完整分析与各家踩坑见 `references\runtime-portability-2026-11-25.md`；
  逐家部署步骤见 `references\deployment-claude-code.md` / `deployment-codex.md` / `deployment-openclaw.md`。

## 链条的项目归属（B38：只传 workspace_dir，错配硬停）

**宿主按「会话的工作目录」分项目：一个目录一个项目，没有包含关系。** 2026-11-28 三次实测（MCode 宿主）：
`session_create(project=<名字或路径>)` → 宿主把值**小写化**后去查项目行，查不到就**新插一行**，会话落进第二个、几乎空的项目，而且**要人确认**才起会话；
`session_create(workspace_dir=<注册行原文>)` → 宿主命中**既有那一行**（同一个 project_id），不新建，实测无审批等待。

- **这就是「relay 的会话在侧栏里凭空多出一个项目」的唯一成因**：宿主按目录精确匹配项目行，值对不上就插新行。
- **B38 硬规则：起环只传 `workspace_dir=<project_list 某一行的 workspace_dir 原文>`，禁传 `project`。** 值来源 `-ExpectedHostProject` > `docs\relay\host-project.txt` > 缺省仓库根；启动器恒打 `INFO host_project_key exact_workspace_dir=` 与 `OK host_project_value value=... source=... mode=...`。
- **大小写逐字相等才算命中**：期望值与仓库根仅大小写不同 ⇒ `WARN host_project_case_differs`（值仍按原文用），因为项目行就是按含大小写的原字符串做键，`f:\...` 与 `F:\...` 是两个键。
- **错配默认硬停**：键 ≠ 仓库根 ⇒ `FAIL reason=host_project_mismatch` + `exit 2`（`-DryRun` 只 WARN，便于预览）。要让链跑在已注册的父项目目录下必须显式 `-AllowHostMismatch`，且**该目录必须是仓库根的祖先**，否则 `FAIL reason=host_project_not_ancestor` + `exit 2`（`mode=parent` 时 prompt 把全部路径改绝对、git 改 `git -C <repo>`）。
- **prompt 内置自检**：新建会话前必须先在 `project_list` 里逐字找到该 `workspace_dir`；找不到 ⇒ 写 `blocked`，**绝不回退传 `project`**（回退会被小写化，等于给这个仓库新建一个项目）。
- **链的身份可见**：传 `-InitiatorSession <sid>`；台账 seed 记 `host_project` / `host_project_mode` / `chain_id` / `chain_tag` / `initiator_session`；每条会话标题末尾追加 `[<chain_tag>]`（如 `relay-02of06-批次73 [1127-1432]`），侧栏即可区分两条链并认出最新一环；prompt 首行是 `CHAIN <chain_id> | link <linkTag> | started ... | initiator ... | host project ... (...)`。
- 机制、探针与现场数据见 `references\mcode-project-registry.md`。

## 2026-12-18 增补：链在飞可见、额度不打死链、provider 不串池、装置按校验和升级

移交单 `handoff-2026-12-18.md` 的 R2–R8 已吸收，语义见协议 §19。要点：

- **R2 链在飞时看得到进度**：驱动在子进程运行期间往证据文件周期性追加心跳行
  `SPAWN_HEARTBEAT attempt=… stage=… elapsed_s=… bytes=…`（`-HeartbeatSec` 默认 15 s），文件持续增长 ⇒ 不再是「恒定 701 B 的沉默文件」。
- **R4 证据头行报真环号**：头行打的是解析后的 `$resolvedStage`（不是原始 `-Stage`），头行与 attempt 记录不再自相矛盾。
- **R3 attempt 会在跑也会心跳**：attempt 增 `state=running` / `last_beat_at` / `beats`；`relay-lock.ps1 -Action inflight-beat` 续心跳，看门狗每轮对活 attempt 自动回写（**用绝对路径**调锁脚本）；`inflight-check` 输出追加 `last_beat_at=` / `beat_age_s=`，既有字段一个不改。
- **R6 429 不再直接打死整环**：驱动把 429 分三类 ——
  `block_5h`（5 小时额度块 ⇒ 退避重试 `min(base×2^n, cap)`，base 60 s / cap 1800 s / 默认重试 2 次，`RELAY_QUOTA_BASE_SEC` / `RELAY_QUOTA_CAP_SEC` 可覆盖）、
  `period`（日/周/月额度 ⇒ 停链留证，等人工）、
  `unknown`（分类不出 ⇒ 按人工处理，宁停不盲重试）；
  纯诊断入口 `relay-spawn.ps1 -QuotaProbe <file>` 只分类、**不起进程、不碰锁**。
- **R7 provider 不串额度池**：起环前读 cc-haha 的 `providers.json`，按 `activeId` 取当前 provider；
  `-ExpectedProviderId` / `-ExpectedProviderName` 对不上 ⇒ `FAIL reason=provider_mismatch` + `exit 2`（**发生在任何子进程启动之前**）；
  `-Model providerId/modelId` 形式的 providerId ≠ activeId ⇒ `FAIL reason=provider_not_active` + `exit 2`；
  没有期望值时只 `WARN reason=provider_unverified`，不阻断。**任何输出都不打印 apiKey。**
- **R8 装置按校验和升级**：安装器把每件装置文件的 sha256 + 字节数 + **状态**写进 `docs\relay\relay-runtime.json` 的 `devices` 映射；
  状态 = `installed`（盘上这份就是出厂件）/ `local_modified`（本地这份被改过、安装器保留了它）。
  再装时：**上次状态是 `local_modified` ⇒ 继续保留本地**（`KEEP_LOCAL file=… reason=previously_local_modified`）；
  上次是 `installed` 且本地 sha **等于**记录 ⇒ 用新模板覆盖升级（`UPGRADE file=…`）；**不等于** ⇒ **保留本地**（`KEEP_LOCAL file=… reason=differs_from_the_installed_one`，进安装报告 warn 列表），绝不静默覆盖。
  起环前启动器逐件比对，漂移 ⇒ `WARN reason=device_drift file=… expected_sha16=… actual_sha16=…`；状态是 `local_modified` ⇒ `WARN reason=device_local_modified file=…`（加 `-StrictDevice` 两者都改为 FAIL + `exit 2`）。

```powershell
# 单查链况（一次调用即知链在跑 / 跑完 / 卡住）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-notify.ps1' -Action status
# 只分类一段 429 输出，不起任何进程
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-spawn.ps1' -Runtime claude-code -PromptFile '<repo>\docs\relay\next-relay-prompt.txt' -QuotaProbe '<file with the 429 text>'
# 续一次心跳
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action inflight-beat -Stage '<n>'
```

## 装完之后必须做的两件事

### 1. 把 `docs\RELAY-ADAPTATION.md` 的三项裁决问出来

安装器**不交互提问**（无 TTY），它只做「探测 + 生成提问包」，发问由托管 agent 完成。

| 首跑输出 | 含义 | 你要做的 |
|---|---|---|
| `ADAPTATION_STATUS=pending` | 文档里的三项是**探测默认值**，不是用户确认值 | 按 `docs\relay\adaptation-questions.md` 逐项问用户 → 写 `docs\relay\adaptation-answers.json` → 带 `-AnswersFile` 重跑 |
| `ADAPTATION_STATUS=confirmed` | 三项已由答案文件落定 | 直接进第 2 步 |

- **`pending` 不许起链。** 默认值是猜的，硬起会在第一环撞上「写集不明」而停链。重跑后必须看到 `ADAPTATION_STATUS=confirmed`（或 `ADAPTATION_SOURCE=answers`）才能激活。
- 一次只问 **2-3 项**：按问题包的三组（写集 / 门禁 / 模型）分批，别把 8 项一次抛给用户。
- 答案文件是**平铺键值**，键名与问题包里的「答案键」逐字一致；只写要覆盖的键，其余保留探测值。安装器只定点替换 §3/§4/§5。
- 首跑落的三个文件：`docs\relay\adaptation-questions.md`（人读的问题包）、`docs\relay\adaptation-questions.json`（机读）、`docs\relay\adaptation-answers.template.json`（照着填）。
- 三个状态行：`ADAPTATION_STATUS`（`pending`/`confirmed`）、`ADAPTATION_SOURCE`（`defaults`/`answers`）、`ADAPTATION_QUESTIONS`（只有 `pending` 时非空）。

### 2. 在目标项目内激活（起环权必须在目标项目内）

```
按 docs\relay\ACTIVATION-PROMPT.txt 启动接力链
```

激活包 `docs\relay\ACTIVATION-PROMPT.txt` 在四步之前还有 **STEP 0 目标确认轮（B33）**；四步本身不变：跑启动器 → `session_create` 开第一环 → 按 permit 闸门转交锁（先 `-Action prespawn -Stage 0` 领 nonce，再 `-Action verify -SessionId <id> -Nonce <nonce>`；CLI 用 `relay-spawn.ps1 -AdoptLock`）→ `session get` 回读校验。目标项目会话照做即可。

**目标确认轮（B33）**：跑启动器之前，激活会话先核对目标（激活包 target 行 + 计划文档）。目标明确 ⇒ 直接跑启动器；目标不明确（验收判据不可验证 / 范围有多解 / 与计划或家规矛盾 / 关键输入缺失）⇒ 只做**一轮** `ask_user` 确认（全部目标问题合并成一轮，不重复问适配三项）。用户确认后，把裁决**只追加**进计划文档的「目标确认（B33）」节（时间戳 + 用户裁决原文 + 确认后目标句；不改写、不删除既有计划内容），再以确认后的目标句作 `-Target` 跑启动器，链即无人值守逐环推进直到全部阶段 done（受 `max_stages` 硬上限约束）。一轮之后仍不明确、用户拒答或未答 ⇒ 不起链；计划文档解析不出来 ⇒ 不创建（只有安装器可创建），停下要 `-PlanDoc`。链上各环仍禁止提问、禁止改计划内容；链中途新歧义照旧写 `blocked`。详见协议 §14。

## 装置契约（实测可用）

```powershell
# 启动器（-PlanDoc 可省）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\start-relay.ps1' -Target '<批次>' -MaxStages 6
# 退出码 0 可起链 / 2 工作区非法、不是 git 仓库、计划文档解析不出来（plan_doc_missing / plan_doc_not_found）/
#         host_project_mismatch（期望项目 ≠ 仓库根，且没给 -AllowHostMismatch）/
#         3 已有链在跑或台账 blocked、耗尽 / 4 锁拿不到
# 干跑（只校验不起链）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\start-relay.ps1' -Target '<批次>' -DryRun
# 起链时把发起会话的 id 记进链身份（台账 chain_* / initiator_session、标题后缀、prompt 首行都靠它）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\start-relay.ps1' -Target '<批次>' -InitiatorSession '<你的 sessionId>'
# 仓库在别的目录下（期望项目 = 已注册的父目录）：显式托管，prompt 会强制绝对路径
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\start-relay.ps1' -Target '<批次>' -ExpectedHostProject '<父项目绝对路径>' -AllowHostMismatch

# 互斥锁
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action status
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action acquire -SessionId '<sid>' -Stage 1 -Title 'relay-1' -TtlSeconds 5400
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action renew  -SessionId '<sid>'
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action prespawn -Stage 0
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action verify   -SessionId '<new sid>' -Nonce '<nonce from SPAWN_PERMIT>'
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action release -SessionId '<sid>'

# 交接闸门（B25 起加的 7 个动作，与上面 5 个链锁动作同属一个脚本）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action prespawn -Stage '<n>'
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action verify -SessionId '<新 sid>' -Nonce '<n>'
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-lock.ps1' -Action gate-status

# 起环驱动（仅 CLI 运行时 claude-code / codex / cc-haha；默认只干跑，加 -Execute 才真跑）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-spawn.ps1' -Runtime claude-code -PromptFile '<repo>\docs\relay\next-relay-prompt.txt' -WorkspaceDir '<repo>'
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-spawn.ps1' -Runtime claude-code -PromptFile '<repo>\docs\relay\next-relay-prompt.txt' -WorkspaceDir '<repo>' -Execute -AdoptLock
```

起环驱动 `relay-spawn.ps1` 的退出码：`0` 建好命令（或起环成功且取到会话 id）/ `2` 参数非法、运行时不是 CLI 运行时、prompt 文件缺失或超 60000 字符 / `3` CLI 不存在、运行失败、锁转交失败、**在飞台账拒绝重复起环（B43）** / `4` 跑完了但取不到会话 id。

**起环驱动的两条 B49 语义**：① **子进程 pid 立刻落账** —— 驱动用 `Start-Process -PassThru` 起运行时进程，一起来就把子进程 pid（`pid`）与驱动自己的 pid（`driver_pid`）写进 attempt 行，不等运行结束（这是「双 pid 皆亡 ⇒ 死证据」的原料）。② **收工判据** —— **先读运行时自带的回合完成标记**（Claude 的 `{"type":"result"}` / Codex 的 turn 结束标记），**读不到才退回等子进程退出**（退出后 3 秒静默宽限把管道里已到的字节收干净）；**不以管道 EOF 为结束条件**（EOF 会挂在「回合结束但不退进程」的运行时上，永不收工）。证据文件的搬运是**原始字节复制**，不得 `Get-Content` 再写（控制台代码页 936 会把 CJK 全变乱码）。

**锁的 `-Action` 共 17 个合法值**（不是 5 个）：`acquire` / `renew` / `release` / `status` / `adopt`（链锁本体）+ `prespawn` / `verify` / `stop-mark` / `stop-clear` / `job-register` / `job-clear` / `gate-status`（**交接闸门**，B25 加的）+ `inflight-check` / `inflight-claim` / `inflight-record` / `inflight-clear`（**在飞台账**，B43 加的）+ `inflight-beat`（**续心跳**，B51 加：把活着的 attempt 标成 `running` 并刷新 `last_beat_at` / `beats`，让「在跑」与「卡住」可判定；看门狗每轮自动回写）。语义：`prespawn` 签发一次性 permit（nonce/owner/stage，300 s TTL）→ 新会话起来后 `verify -SessionId <新 id> -Nonce <n>` 一步完成「消费 permit + 锁归属轮转」；`stop-mark -Note <why>` / `stop-clear` 管停止哨兵 `docs\relay\.stop`；`job-register -ProcId <pid>` / `job-clear` 登记后台作业（**自报登记**，不登记的任务不会触发 `background_jobs_live`）；`gate-status` 一行回显 `GATE holder=.. stop=.. permit=.. jobs_live=N pids=.. lock=..`。B43 新增 4 个：`inflight-check` 查在飞台账（无活尝试 exit 0，有活尝试 exit 5——**含 suspect 弱证据**，有已死未关闭 exit 3）；`inflight-claim` 原子领取一次起环名额（被拒 exit 5，已死未关闭 exit 3）；`inflight-record` 记 attempt 的阶段/状态/session id；`inflight-clear` 人工清掉已死未关闭的 attempt。

**在飞 attempt 的判活口径（B46 · 三态；B49 修正读法）**：判活不是布尔值，而是**三态**，但**装置从不打印字面量 `live`**（唯一例外是 `gate-status` 的 `GATE_INFLIGHT live=<n>`，那是**活 attempt 的条数**，不是某一次 attempt 的判活结论）⇒ **判读只能靠「输出串 + 退出码」**，grep `live` 搜不到判活结论：

| 三态 | 含义 | 输出串 | 退出码 |
| --- | --- | --- | --- |
| 活 | 硬证据（进程在 / output 文件刚动过且无结束标记） | `SPAWN_REFUSED reason=stage_already_spawned …` | 5 |
| 可疑 | 弱证据（output 文件缺失或停更，但 attempt 自身未超硬上限 `$inflightHardSeconds`，2 h，以 `started_at` 为准） | `SPAWN_INFLIGHT suspect …` | 5 |
| 死 | 硬证据（终态 / **双 pid 皆亡** / output 文件里有 `SPAWN_EXIT` / 超硬上限） | `SPAWN_INFLIGHT stale …` | 3 |

只看 output 文件年龄有两个方向的错：① 长跑批期间 output 文件**不再被写**，跑超 30 分钟的**活** attempt 会被误判（曾让 doctor 报假阳性 `stage_session_dead`）；② 刚 claim、output 文件还没建的 attempt 也会被判死 ⇒ 第二个驱动能 claim 同一阶段（双写口子）。**两套口径**：① **闸门口径**（`inflight-check` / `inflight-claim`）——活与可疑**都阻断**（活 → `SPAWN_REFUSED reason=…` exit 5；可疑 → `SPAWN_INFLIGHT suspect …` exit 5），只有死才回 `SPAWN_INFLIGHT stale` exit 3：宁可多挡一次，不开双写口子。② **看门狗口径**（`relay-watch.ps1`）——可疑只报 `WATCH state=SUSPECT`，**不升级为 DEAD**（升级会误杀活着的长跑批），死才进死链收尾。**判 stale ≠ 可以直接清**：清活着的在飞记录就是双写口子，仍需人工拿证据判断。

**attempt 状态集没有 `running`**（B49 修正）：实际只写 `starting` / `finished` / `failed` / `cleared`；`starting` 覆盖整个在飞期，终态由关闭动作一次性写入，不存在 `starting→running`。

**双 pid 与死证据（B49）**：attempt 行有两个 pid —— `pid`（驱动拉起的运行时进程）与 `driver_pid`（驱动自己），子进程一起来就写进去。判活顺序固定：终态 ⇒ 死；`pid` 在 ⇒ 活；`driver_pid` 在 ⇒ 活；**双 pid 皆亡 ⇒ 死（死证据 `runtime_and_driver_processes_gone`，必须在「文件年龄」规则之前判）**；output 有 `SPAWN_EXIT` ⇒ 死；output 年龄 ≤ 1800 s ⇒ 活；attempt 年龄 ≤ 7200 s ⇒ 可疑；否则死。**单缺一个 pid 不算死**（缺 pid ⇒ 拿不到死证据 ⇒ 走弱证据）。

**死证据 ⇒ 自动接管（B49 · 已裁决）**：`inflight-claim` 拿到「双 pid 皆亡」这一硬证据时，把旧 attempt 置 `state=cleared` + `ended_by=gate:auto-clear:runtime_and_driver_processes_gone`，**放行新 attempt 并 exit 0**（stdout 打 `SPAWN_INFLIGHT_AUTO_CLEARED`）；旧 attempt 留在台账里当历史。可疑与「没有死证据的死」**仍须人工 `inflight-clear`**；`inflight-check` 口径不变（仍 exit 3）⇒ **查只报告，接管才动数据**。`SPAWN_INFLIGHT_CLAIMED` / `SPAWN_INFLIGHT_AUTO_CLEARED` **只打 stdout、不落盘** ⇒ 要留持久证据就看 `docs\relay\.spawn-inflight.json` 里有没有**新 attempt 行**（新 `attempt_id` + 新 `session_id` + `pid>0`）与旧行的 `state=cleared` + `ended_by=gate:auto-clear:…`。

**链是嵌套的 ⇒ 收工类判据的取样基准点（B49 铁律）**：接力链不是并行流水线，而是**嵌套**的 —— 环 N 的驱动起环 N+1，环 N+1 的驱动再起环 N+2。cc-haha 这类运行时的 sidecar **在自己这一环的回合结束时不会退出**（它在等自己 spawn 出去的下一环收工）⇒ **收工从最后一环往前逐层回卷**：attempt 的闭合与 supervisor 的退出**必然发生在整链收尾之后**。
⇒ **收工类判据（attempt 闭合 / supervisor 退出 / 下一链可 claim）必须在整链收尾之后取样；链内取样必然得到假 FAIL。** 验收链的判据表必须显式标注**取样基准点**（"以链收尾为基准" vs "以环交接为基准"）。实测：同一台机器、同一链，只差取样时点，环内取样 3 条全 FAIL，整链收尾后 3 条全 HOLD（协议 §15.7）。

**锁的退出码**：`0` 成功 / `2` 锁被占（`LOCK_HELD` / `LOCK_RACE`）/ `3` 锁不存在（`LOCK_MISSING`）/ `5` 不是持有人（`LOCK_NOT_MINE`）/ `6` **参数非法**（`LOCK_BAD_ARG`、`missing_session` 这类 —— 即调用方漏了 `-SessionId`，不是怪癖）。

**启动器的计划文档解析链**（在取锁**之前**跑完，所以失败不会留下活锁）：
`-PlanDoc` → 台账 `plan_doc` → 探测 `docs\plan-*.md` / `docs\plans\*.md` / `docs\superpowers\plans\*.md`。
唯一命中直接用（打印 `OK plan_doc=<相对路径> source=probe bytes=<n>`）；多命中告警 `plan_doc_ambiguous` 后按 mtime 取最新并列出候选；
零命中 `FAIL reason=plan_doc_missing` + `exit 2`，提示补 `-PlanDoc` / 台账 `plan_doc` / 新增 `docs\plan-<批次>.md` 三条出路。
解析出的相对路径会写进台账 `plan_doc`，之后每一环读的是同一个文件；**启动器绝不创建计划文档**（那是安装器的职责）。

起环参数（`session_create`）：只传 `agent_name` / `title` / `workspace_dir=<relay.json.host_workspace_dir 原文>` / `model` / `content`。
**禁止**传 `project`（宿主先把值小写化再查项目行 ⇒ 必然新插一行项目行 ⇒ 另起项目 + 要人确认）/ `effort` / `defer_first_turn` / `parent_session_id`（schema 无此字段）。
建环后立刻 `session get` 回读 `project_id` / `workspace_dir` / `effective_model` / `status`：`project_id` 必须等于期望项目，`workspace_dir` 不许落进 `...sessions\<sid>\workspace`。

## 五道并发闸门

1. `FileMode.CreateNew` 原子锁 —— 抢不到就退出，不存在「两个会话同时写」。
2. 台账闸门 —— 有 `in_progress` 阶段 / `status=running` 且有 `next_session_id` / `status=running` 且 `current_stage >= max_stages`（`chain_at_stage_cap`，触顶；判据行带 `stages=` 与 `all_done=`，HINT 按「全 done / 还有阶段没跑 / 台账无阶段记录」三种形态分开给，**只有全 done 才可提交 `{"set_status":"done"}` 收尾**；显式传 `-AutoFinalize` 时启动器只在该形态下替你提交这一步，写仍走 `relay-ledger.ps1`，失败只 WARN、台账不动，退码仍是 3）/ 台账 blocked / `status=done` 且耗尽 ⇒ 拒绝起链。
3. 写集指纹 —— 每环先读 `docs\relay.json` 的阶段写集与 `RELAY-ADAPTATION.md` 的并发检测口径。
4. 台账回写 CAS —— 由 `relay-ledger.ps1` 机制化：回写前必须先 `-Action status` 取在盘 `sha256`，提交时用 `-ExpectSha256` 传入（锁外、锁内各比一次）。sha 陈旧 = 视图过期，直接被 `cas_conflict` 判死，只能重取 sha、重建 patch、重试一次。
5. 在飞台账（B43）—— 起环驱动在构造/启动任何进程**之前**先领在飞台账（`relay-lock.ps1 -Action inflight-claim`），幂等键＝阶段号 + session id；同键已有活尝试 ⇒ `FAIL reason=stage_already_spawned` + `exit 3`，**一个进程都不起**；上一尝试已死但没关闭 ⇒ `SPAWN_INFLIGHT stale` + `exit 3`，须人工 `-Action inflight-clear`（宁可阻塞，不可双写）。审计落 `docs\relay\.spawn-inflight.json`（协议 §15）。

## 自检（安装器自动跑）

- 三个 `.ps1`（锁 / 台账 / 起环驱动）的**非 ASCII 字节数 = 0**、**无 BOM**。
- 家规落点文件里 `BEGIN/END RELAY-PORT` 标记各 **1** 个（`claude-code` 是 `AGENTS.md` 与 `CLAUDE.md` 各一对 ⇒ 打两行 `AGENTS_MARKERS` / `CLAUDE_MARKERS`）。
- `relay-lock.ps1 -Action status` 可执行。
- `start-relay.ps1 -DryRun` 退出码 0（已有链在跑时是 3，只告警不判失败）。

结论落盘在 `<repo>\docs\relay\install-report.md`，控制台最后一行 `INSTALL_VERDICT=PASS`。

## 本仓库的开发件（不随 skill 发布）

真源仓库 `scripts\` 下有两个一键件，**只在仓库里跑**，不属于装进目标项目的东西，也不复制到全局 skill：

```powershell
# 一键自测（家规 1 的落地）：临时 git 仓库跑安装器/启动器/锁/台账/编码/逐字一致
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\selftest.ps1 -EvidencePath "$env:TEMP\relay-selftest.log"
# 期望 exit 0 且日志 fail=0；改 tool\ 或 device\ 任何文件后必跑
```

它覆盖 ① fresh 仓（无家规无计划件）② 家规无 relay 字样（内容签名收编）③ 双 relay 节（歧义护栏）
④ `-PlanDoc` 解析链 5 个子用例 ⑤ 锁与并发 ⑥ `device\`↔`tool\templates\` 逐字一致 + 编码。
**不覆盖**真 `session_create` 起环 —— 日志里的 `MANUAL_STEP real_session_activation` 提醒那一环仍需人在目标项目内激活。

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\publish-relay.ps1 -Direction publish   # 同步 + 复核 + 提示刷 manifest
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\publish-relay.ps1 -Direction verify    # 只比对（exit 2 = 有漂移 / 3 = 找不到全局 skill 根 / 4 = 拷贝中断）
```

发布以**内容**为单位、不看目录形状：真源 `tool\SKILL.md` → 全局 `SKILL.md`，`tool\scripts\` / `tool\templates\` 整体镜像，
`tool\references\*.md|txt` 扁平到全局 `references\`；仓库 `scripts\` / `examples\` / `protocol\` 与根 `MANIFEST.txt` 不参与发布。
它会拒绝空源与缺装置件，并把 `device\` ↔ `tool\templates\` 逐字一致当作**发布前置条件**（不合格先 `Copy-Item tool\templates\<f> device\<f> -Force`）。
顺序固定：`selftest.ps1` → `publish-relay.ps1 -Direction publish` → `refresh-manifest.ps1`（清单必须最后，它包含自己）。

发布目标不止一个：除探测到的桌面全局 skill 根外，还会解析**第二个客户端**的 skill 根
（`$env:CLAUDE_CONFIG_DIR\skills\agentask-relay`，以及 `$HOME` / `%USERPROFILE%` 下的 `.claude\skills\agentask-relay`），
并用同一套逐件 sha16 规则比对——`verify` 有漂移即 exit 2 并打印 `mirror=` 与 `root=`，`publish` 逐件拷回并回读校验。
显式 `-MirrorRoot <绝对路径>`（可多个）优先于 `$env:RELAY_PORT_MIRROR_ROOTS`（分号分隔）优先于探测；`-NoMirror` 完全跳过。
主根被 `-SkillRoot` 或环境变量钉住时**不探测** mirror（`mirror_probe_skipped reason=primary_pinned`），
以免隔离自测误写真实客户端目录；确实要同步就显式给 `-MirrorRoot`。`pull` 是救援方向，只认单一来源，不碰 mirror。

## 台账写闸门 `relay-ledger.ps1`

`docs\relay.json` 的回写不靠散文约束：闸门脚本是**唯一**允许的程序化写入口。

```powershell
# 1) 读在盘版本与它的 sha256（输出两行：LEDGER_STATE ... sha256=<64hex>，
#    以及 LEDGER_CHAIN ... cap_reached=<true|false|unknown> stages=<id:status,...|none>
#    all_done=<true|false|unknown> open_stages=<n|none>；阶段数与阶段列表同名不同义，靠行前缀区分）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action status

# 2) 把本轮意图写成 ASCII JSON patch（放 docs\relay\ 下），只用追加式键：
#    stage_done / stage_fields / append_stage / sessions_append / notes_append /
#    ledger_docs_append / blocked_on_append / set_status / bump_current_stage / next_session_id /
#    stage_session_id

# 3) 先干跑（不落盘、不留锁）
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action commit -ExpectSha256 '<64hex>' -Patch '<repo>\docs\relay\p.json' -DryRun

# 4) 提交 => LEDGER_COMMITED before=<旧 sha> after=<新 sha>
pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action commit -ExpectSha256 '<64hex>' -Patch '<repo>\docs\relay\p.json'
```

机制四层：① 写锁 `docs\relay\.ledger.lock`（`FileMode.CreateNew`，超 `-LockStaleSeconds` 可接管）；② CAS —— `-ExpectSha256` **必传**，锁外锁内各比一次，陈旧视图必被判死；③ 只追加不变式 —— `stages` / `sessions` / `notes` / `ledger_docs` / `blocked_on` / `human_checkpoints` / `stop_conditions` 只许追加，改写别人的条目直接拒；④ 写后回读 —— 写临时文件 + `Move-Item -Force` + 逐字比对后才报 `LEDGER_COMMITED`。

退出码：`0` 提交或干跑通过（`doctor` 干净、`migrate-hint` 无建议也返回 `0`）/ `2` 参数与 patch 键非法（含 `commit` 未带 `-ExpectSha256`、`stage_fields` 未配 `stage_done`）/ `3` 拒绝（CAS 冲突、规则违反、台账缺文件；`doctor` 有 findings、`migrate-hint` 有建议也返回 `3`）/ `4` 锁超时 / `5` patch 不可解析。

- **动作只有 `status`、`commit`、`doctor` 与 `migrate-hint`**，没有 `-Action blocked` 这类便捷动作；blocked 状态由 patch 里 `set_status` + `blocked_on_append` 表达。
- **体检用 `doctor`（R4，只读）**：`-Action doctor` 不取锁、不建目录、不写一字节（连临时文件都不留），只把「盘上可判的自相矛盾」逐条打成 `DANGLING …`：`status` 不在 `running|pending|done|blocked`、`current_stage` 非整数、`current_stage > max_stages`、`current_stage` 在 `stages[]` 里找不到（`stages` 为空时跳过，避免启动器自举误报；stage 身份键优先取 `id`，缺失时回退老台账用的 `stage`，两者都无则逐个报 `stage_index=<i> reason=stage_id_missing` 且不计入重复）、同一 stage id 重复（只报一次，带 `count=<n>`）、`next_session_id` 非空但 `status≠running`（`dead_pointer`）、**当前阶段的 `session_id` 与 `next_session_id` 不是同一个 id**（`stage_session_mismatch`，见下条）、`blocked` 却没有 `blocked_on`、`done` 却还有未完成阶段。首行 `DOCTOR_STATE path=… sha256=… …`（就是它实际读到的那个），末行 `DOCTOR_VERDICT ok findings=0` 或 `DOCTOR_VERDICT dangling findings=<n>`。**它不猜**：会话是否已被归档需要问宿主，doctor 不编 `session_archived` 结论。
  ```powershell
  pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action doctor
  ```
- **旧 schema 只给建议、不迁移（R6，只读）**：`-Action migrate-hint` 与 `doctor` 问的不是同一个问题 —— `doctor` 查「台账自相矛盾」，`migrate-hint` 查「形状会让闸门行为变样」：`max_stages` 不是整数（阶段上限无法比较，`item=stage_max_unknown`）、`stages[]` 的身份键不是 `id`（`commit` 只按 `id` 解析 `stage_done`，这类阶段永远关不掉，`item=stage_key_not_id rename_to=id`）、阶段既无 `id` 也无 `stage`（`item=stage_id_missing keys=…`）、阶段状态不在 `pending|in_progress|done`（`set_status=done` 会永远被拒，`item=stage_status_unknown`）。首行 `MIGRATE_STATE path=… sha256=… stages=<n> max_stages=<raw|(none)>`，每条建议一行 `MIGRATE_HINT scope=… item=…`，末行 `MIGRATE_VERDICT none hints=0`（exit 0）或 `MIGRATE_VERDICT suggested hints=<n>`（exit 3）。**它只报不改**：迁移 `docs\relay.json` 是人决定的动作，本动作不取锁、不建目录、不写一个字节。
**B32 起老台账可以直接用**：`commit` 认得阶段键叫 `stage` 的老台账 —— 先按 `id` 匹配，认不到再按旧键 `stage` 唯一匹配；旧键**不改名**、老台账一个字节都不动；新旧同号时以带 `id` 的阶段为准，两个同号候选一律不认（`stage_not_found`）。缺 `ledger_docs` / `human_checkpoints` / `stop_conditions` 这类数组**不报** —— `commit` 追加时会自动创建，报了只会让每个老台账全红。
  ```powershell
  pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action migrate-hint
  ```
- **一次扫多本台账（B30，只读）**：`-LedgerPaths` 收多个台账 —— 单参数逗号 / 分号分隔（`-LedgerPaths a.json,b.json`），或 PowerShell 里直接给数组。每本一行 `MIGRATE_SCAN path=… readable=true sha256=… stages=… max_stages=… hints=<n>`，其建议行写成 `MIGRATE_HINT path=<该台账> scope=… item=…`，末行 `MIGRATE_SCAN_VERDICT ledgers=<n> hints=<n> unreadable=<n>`；**hints>0 或 unreadable>0 ⇒ exit 3，否则 exit 0**。缺文件 / 不可解析的台账只回 `readable=false reason=…` 并计入 `unreadable`，**不中断其余台账** —— 搬装时一次扫十个项目，不该因为其中一个是空目录就整批无结论。单台账模式（`-LedgerPath` 或默认路径）的输出与退出码逐字不变。
  ```powershell
  pwsh -NoProfile -ExecutionPolicy Bypass -File '<repo>\docs\relay\relay-ledger.ps1' -Action migrate-hint -LedgerPaths 'D:\a\docs\relay.json,E:\b\docs\relay.json'
  ```
- **身份键与计数（B30）**：① `stage_fields` 是唯一绕过规则循环的写入通道，因此 `id` / `stage` 在 `stage_fields` 里出现即拒（exit 2 `stage_fields_rewrites_identity`）—— 改写身份键会让 `current_stage` 指向一个已不存在的阶段号；② `append_stage.id` 与 `bump_current_stage` 时的 `current_stage` 必须可解析为整数，否则 exit 2（`append_stage_id_not_an_integer` / `current_stage_not_an_integer`），不再以未捕获的转换异常退出 1；③ `sessions[]` 判重是**精确匹配**（字符串逐字比，对象先比 `session_id` 再比 `id`），子串命中不再算已登记 —— 旧逻辑把 `sess-abc` 当成 `sess-abc-long` 已登记，真跑过的那一环因此没进流水；④ 台账缺 `sessions` / `notes` 等数组时按 **0** 计（`@($null).Count` 是 1，旧实现会报 `sessions=1`）。`LEDGER_CHAIN` 与启动器 cap 行的阶段身份统一为 `id` → `stage` → `#<序号>` 三级回退，两侧逐字同形。
- **会话流水由闸门兜底（F6）**：`stage_done` 提交时，闸门自己把本环会话 ID 登记进 `sessions[]` —— 先取 `stages[N].session_id`，没有就取台账里的 `next_session_id`（那正是当前在跑的那一环，**且只在链仍为 `running` 时回落** —— `blocked` / `done` 的链上它只是遗留值，此时回显 `LEDGER_SESSION_SKIPPED stage=… reason=chain_not_running status=…` 并且不动 `sessions[]`）；只追加、不改写、已登记过的不重复。⇒ 环忘了写 `sessions_append` 也不会留下空会话流水（B13 真链终态 `sessions=[]`，本条为此新增）；两个来源都没有时回显 `LEDGER_SESSION_SKIPPED reason=no_session_id`，**不编造**会话 ID。
- **会话身份重绑（F4 / B45）**：环被 429 / 崩溃打断后换新 session id 重启时，`stages[N].session_id` 仍是**死掉那次**的 id，而 `next_session_id` 已是**活的那次** ⇒ 同一阶段挂两个身份，关阶段时闸门还会把**死 session** 记成「跑完这一阶段的那个」，活 session 永远进不了轨迹。修法只有一个：**一个 patch 内同时写 `next_session_id` 和 `stage_session_id`**（新键，11 个键之一）—— 目标阶段固定是 `current_stage` 指向的那一个（patch 不带阶段号 ⇒ 无法篡改历史），前置是链 `running` + 目标阶段非 `done` + 新 id 为 UUID；拒绝路径 `stage_session_id_invalid` / `stage_session_rebind_not_running` / `stage_session_rebind_closed_stage` / `stage_session_id_unchanged` / `stage_session_id_in_use` / `stage_session_id_with_stage_done` 均 `exit 2`；落库回显 `LEDGER_STAGE_SESSION_REBOUND stage=<n> before=… after=…`，活 session 同时登记进 `sessions[]`（死的那次留在轨迹里，不许抹掉）。doctor 自报分叉：`DANGLING stage=<n> session_id=… next_session_id=… reason=stage_session_mismatch` ⇒ `exit 3`。
- `set_status: "running"` 是**人类专用**（起链时由人写入），会话侧提交一律被拒。
- **状态机（R3）**：`set_status` 只接受 `pending` / `done` / `blocked`（其余值 `exit 2 status_not_allowed`）；`done` 要求所有 `stages[].status` 都是 `done`，否则 `exit 3 status_done_but_stages_open open_stages=…`；`blocked` 要求 `blocked_on` 非空，同一 patch 里带 `blocked_on_append` 即合法，否则 `exit 3 status_blocked_without_blocked_on`。
- **`next_session_id` 按「键在不在」处理**：键缺省 = 不动；键存在但值为 `""` / `null` = 清空（回显 `LEDGER_NEXT_SESSION_CLEARED before=… after=(empty)`）；非空 = 写值（`LEDGER_NEXT_SESSION_SET`）。停链配方「`set_status=blocked` 且 `next_session_id` 为空」依赖这一条把旧 id 真正撤掉 —— 修前空值被静默丢弃。
- 正常收尾与停链分支（blocked / done）一律走闸门，不许手工编辑 `docs\relay.json`。
- 脚本按 `$PSScriptRoot\..\..` 推仓库根，所以它**必须**放在 `<repo>\docs\relay\` 下才能跑。

## 边界

- 安装器**不碰** `docs\relay.json`、不碰 `apps/**`、`packages/**` 等产品代码，不改门禁脚本。
- `.ps1` 一律纯 ASCII、无 BOM；仓库 Markdown 一律 LF。
- 装置的 `start-relay.ps1` / `relay-lock.ps1` / `relay-ledger.ps1` / `relay-spawn.ps1` 与 `tool\templates\`、`device\` 两侧**逐字一致**（sha16 见 `templates/`），`publish-relay.ps1` 按硬不变式判定，漂移 exit 2。项目差异一律落在参数与 `RELAY-ADAPTATION.md`，不改脚本本体。
- **锁 TTL 默认 5400 秒（90 分钟）**，不是 1800：实测最长原子动作约 2100 秒，TTL 撞墙会让链在还活着的时候被判成「锁可接管」（协议 §12.3）。长原子动作**之前**先把 TTL 抬到动作上沿 × 2（`-TtlSeconds` 或描述符 `lock_ttl_seconds`）；锁记录带 `renew_after`（拿锁时刻 + TTL/2），`renew` 只刷心跳、不延长 TTL。
- **看门狗 `relay-watch.ps1` 是观察者，不是闸门**：五道闸门一个不少；它只负责把「会话已死而链还标 running」的假死链收尾成 `blocked`，交给人。默认不开自动复活。
- **doctor 对终态链豁免**：`current_stage > max_stages` **且**阶段全 done **且** status ∈ {done, blocked} ⇒ 不计 finding、退出 0（协议 §16.4）。死环则报 `DANGLING stage=<n> reason=stage_session_dead` 并退出 3（协议 §16.5）。
## 锁的凭据与 TTL（B31）

- `prespawn` 发行一次性 permit（nonce 16 hex，TTL 300s）；`verify -SessionId <id> -Nonce <nonce>` 的 **nonce 必填**，缺则 `PERMIT_INVALID reason=nonce_required`（exit 6）。
- `adopt -SessionId <id> -Nonce <nonce>` 必须先有未消费的 permit 且 nonce 匹配，否则 `LOCK_REFUSED reason=permit_required|nonce_required|nonce_mismatch|permit_consumed|permit_expired`（exit 3）；停止哨兵存在时 `LOCK_REFUSED reason=chain_stopped`（exit 3）。CLI 运行时由 `relay-spawn.ps1` 先 `prespawn` 再 `adopt -Nonce`。
- TTL 优先级：显式 `-TtlSeconds` > 锁内记录值 > `relay-runtime.json` 的 `lock_ttl_seconds` > 1800；输出带 `ttl_source=`。启动器与安装器的 `-TtlSeconds` 都是字符串参数，非整数或越界 ⇒ `FAIL reason=ttl_invalid`（exit 2），不会走到绑定器的 exit 1。
- 锁文件读不出内容、或心跳落在未来 ⇒ 按「不可证明存活」接管并保留 `.stale.<epoch_ms>`；`status` 打印 `LOCK_STATE state=UNREADABLE`。
