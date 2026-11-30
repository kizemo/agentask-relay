# selftest 2026-11-29 B38 — 接力链两处缺陷修复的门禁留证

**原始日志**：同目录 `selftest-2026-11-29-b38.txt`（LF，= `reports\selftest-b38-run2.txt`）。
**背景与裁决**：见 `HANDOFF.md` 的 `## B38` 章节。

## 0. 这一轮修了什么

两处用户报告的接力链缺陷：

1. **MCode（filemanager）链**：下一环必须留在原项目「filemanager」里，且每环不再需要人工确认。
2. **cc-haha（ecclaw）链**：不再每环都要人工 review 确认。

根因（盘上坐实，非推测）：

- ① MCode 宿主把 `session_create` 的 `project` 参数**小写化**后再查项目行；既有行是含大小写的原字符串 ⇒ 必然匹配不上 ⇒ 宿主插入一条**新项目行**（实测 `project_id=2801`）⇒ 链被挂到第二个几乎空的侧栏项目，同时弹模型分配/确认卡等人点。同一宿主上 `workspace_dir="F:\soft\00selfmade\filemanager"` 实测命中既有行（`project_id=7`）。
- ② ecclaw 现场装的是 **mcode 契约**的旧装置；cc-haha 自己的 `CreateSession` 恒返回 `state=review / requiresReview=true` 等人确认。

裁决：把 B24 的规则翻回来 —— 下一环**只传 `workspace_dir`**（`project_list` 中那一行的 `workspace_dir` 原文，逐字含大小写），**禁传 `project`**。另加三条工具侧加固：仅大小写不同 ⇒ `WARN host_project_case_differs`（值仍按原文用）；`-AllowHostMismatch` 只允许仓库根的**祖先**目录，否则 `FAIL reason=host_project_not_ancestor` exit 2；台账 seed 增 `host_workspace_dir` + `host_project_field='workspace_dir'`（保留 `host_project` 兼容旧台账）。

改动共 10 个文件（含两处镜像副本），盘上指纹见 `reports\b38-fingerprints.txt`：

| 文件 | sha16:字节 |
|---|---|
| `tool\templates\start-relay.ps1` | `C6855ACFB4B90D8A:64019` |
| `device\start-relay.ps1` | `C6855ACFB4B90D8A:64019` |
| `tool\templates\AGENT-RELAY.md` | `96347932F64A48DA:42594` |
| `protocol\AGENT-RELAY.md` | `96347932F64A48DA:42594` |
| `tool\templates\ACTIVATION-SPAWN-mcode.md` | `FDBD67B4162A702F:3223` |
| `tool\templates\ACTIVATION-PROMPT.md` | `70216265A66EE5B7:3965` |
| `tool\templates\RELAY-ADAPTATION.md` | `86ADF22249D21285:5997` |
| `tool\SKILL.md` | `EA24D095638D2FA6:34827` |
| `tool\scripts\install-relay.ps1` | `513A31108E30F960:54387` |
| `scripts\selftest.ps1` | `8D461F6A80E52FD4:212760` |

## 1. 为什么本轮跑了两次自测（run1 作废）

- **run1**（证据留在 `reports\selftest-b38-console.txt`）：运行期间我并发改了 `tool\scripts\install-relay.ps1`（把误用的 `Fail` 函数改成 `Write-Host … exit 2`）与 `tool\templates\AGENT-RELAY.md`，并复制了 `protocol\` 副本 ⇒ 出现两条瞬时 `CASE_FAIL`（`ledger_dryrun_is_non_destructive exit=1`、`unparsed_action_no_guess`）。两条夹具单独复现均正常（`AGENTS action=present_unparsed reason=n/a`；该夹具 exit 5 属预期），判定为并发编辑造成的瞬时干扰，**run1 不作为门禁证据**。
- **run2**（本文件所指）：全程**不再编辑 `tool\`**，是最终门禁。

## 2. 判据（case 38 块 + 反转后的 B24 断言）

```
b38_case_only_near_miss_warns exit=0                    ← 好样本：仅大小写不同 ⇒ 只 WARN 不硬停
b38_case_only_near_miss_uses_the_operator_string        ← 值仍按原文用，不替换成 Resolve-Path 结果
b38_case_only_near_miss_is_not_a_hard_stop exit=0
b38_install_exit_zero exit=0
b38_host_project_not_an_ancestor_hard_fails exit=2      ← 坏样本：非祖先目录 ⇒ 硬停
b38_host_project_not_an_ancestor_names_the_rule exit=2
b38_installer_accepts_the_host_project exit=0
b38_installer_records_the_host_project_verbatim         ← 逐字记录，不小写化
b38_host_project_exact_launch_exit_zero exit=0
b38_seed_records_the_workspace_dir_value
b38_seed_records_the_field_name field=workspace_dir
b38_prompt_hands_out_the_workspace_dir                  ← prompt 里给的是 workspace_dir=
b38_prompt_never_hands_out_the_project_argument         ← prompt 里不出现 project=
```

被反转的 B24 旧断言（原先要求「要 `project`、禁 `workspace_dir`」，本轮翻回）：

```
prompt_asks_for_the_workspace_dir_argument
prompt_never_hands_out_the_project_argument
```

case 28 块（B23/B24 宿主项目闸门）本次同样全绿，含 `host_project_mismatch_hard_fails exit=2`（坏样本）与 `host_project_match_is_quiet`（好样本）。

## 3. 结果

__VERDICT_LINE__

- 证据文件：`tool\references\selftest-2026-11-29-b38.txt`
- 自测沙箱：`%TEMP%\agentask-relay-selftest\<run 时间戳>\`
- 运行控制台原始流：`reports\selftest-b38-run2-console.txt`

## 4. 已验证 / 推断 / 未验证

**已验证（盘上回读）**

1. 自测全绿 + 退出码 0（见 §3）。
2. 镜像不变式：`tool\templates\start-relay.ps1` == `device\start-relay.ps1`；`tool\templates\AGENT-RELAY.md` == `protocol\AGENT-RELAY.md`；kit `.ps1` 与留证 `.txt` 均 CR=0、无 BOM、纯 ASCII。
3. **ecclaw 现场已重装为 cc-haha 契约**：`install-relay.ps1 -RepoRoot F:\soft\00selfmade\ecclaw -Runtime cc-haha -Force` ⇒ `INSTALL_EXIT=0`、`INSTALL_VERDICT=PASS`、`INSTALL_RUNTIME=cc-haha`；`docs\relay\relay-runtime.json` 回读 `runtime=cc-haha` / `next_link_mode=cli_driver`；`spawn_rule` 明文禁止 `CreateSession`（恒 `state=review` 等人确认），起环改为 `relay-spawn.ps1 -Runtime cc-haha … -Execute -AdoptLock`；`AGENTS.md` 与 `CLAUDE.md` 两个规则文件均已改写。回滚快照在 `reports\b38-ecclaw-backup\`。
4. **ecclaw 旧台账不需人工重置**：闸门 `chain_already_running` 只在 `status=running` **且 `next_session_id` 非空** 时触发；现场 `next_session_id` 为空 ⇒ 用户可在 ecclaw 项目内直接起新链。
5. 事故侧：filemanager 的 425 条会话**没有丢**（`project_id=7` 仍在，422 条可见未归档）；重复侧栏项目行 2801 / 2787 已按用户授权移除，聊天与文件全部保留。

**推断（有依据但未单独取证）**

- 「修复后 MCode 下一环会落在原项目」：依据是同一宿主上 `workspace_dir=原文` 实测命中既有行（落 7）、`project=` 实测新插行（2801），且 prompt 侧已改成只发 `workspace_dir=`。
- 「cc-haha 不再每环要人确认」：依据是装置契约已从 mcode 换成 cc-haha，下一步由 `relay-spawn.ps1` 起无头进程，不经过恒 `state=review` 的 `CreateSession`。

**未验证**

- **filemanager 现场装置未热更**：该链仍在跑（`LOCK_STATE state=LIVE`、`status=running current_stage=5 max_stages=9`），新版锁的 permit+nonce 握手会拒旧链的 adopt ⇒ 等它自然结束后再装（带 `-HostProject "F:\soft\00selfmade\filemanager"`）。
- **cc-haha 多环真链未跑**（要花真 provider 的钱，属人工验收点）；本轮只验到装置契约、安装结果与规则文件。
- 「MCode 侧确认卡彻底消失」只在本机验到「`workspace_dir` 原文 ⇒ 落既有项目行、无审批等待」，未在用户 UI 上确认卡片形态。
- 探针会话 `mvs_1cbfa72827234cc095372d1b9019c20b` 仍挂在 filemanager 原项目内可见，未归档（等用户点头）。
- 遗留文字不一致（本轮未改，避免作废门禁）：`tool\templates\AGENTS-RELAY-BLOCK.md` 第 4 条仍写「拿到 `session_id` 立刻 `relay-lock.ps1 -Action adopt -SessionId <id>`」，而 B25 之后 `-Action adopt` 已要求一次性 permit + nonce（无 permit ⇒ `LOCK_REFUSED reason=permit_required`）。现代流程由 `relay-spawn.ps1` 内部完成交接，该句是冗余旧话。

## 5. 工具坑（本轮新增）

- **自测运行期间不得编辑 `tool\`** —— run1 的两条瞬时 `CASE_FAIL` 就出自这个窗口；最终门禁必须是「不碰 `tool\` 的干净重跑」。
- 补丁脚本的幂等判断要**先查新文本是否已存在**（B37 同款坑），否则「新文本含旧锚点行」会被重复插入。
- 本仓库没有 `Fail` 函数：写 `Write-Host "FAIL reason=…" + exit 2`，别照抄别处的 `Fail`。
- `WriteAllLines` 在 Windows 上写 CRLF；改 `.ps1` / `.md` / `.txt` 一律用 `[IO.File]::WriteAllText` + 显式 `` `n ``（`MD_TXT_CR_TOTAL` 必须为 0）。
- `Tee-Object` 独占写日志时 `[IO.File]::ReadAllLines` 会报「被另一进程占用」；共享读用 `[IO.File]::Open($p,'Open','Read','ReadWrite')` + `StreamReader`。
- 可移植性审计 `kit_no_home_literals_in_code` 只扫 kit 文件（`tool\` / `device\`），不扫 `reports\`，所以取证快照里带 `C:\Users\Duanyi\...` 不会判红。
