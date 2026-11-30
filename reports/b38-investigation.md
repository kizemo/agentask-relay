# B38 取证：接力链开新会话跑到了别的项目、且要人工确认（2026-11-28）

> 起因：用户报告两件事——
> ①「在项目 filemanager 中起链，又起了两个新的项目 sigma-file-manager 开新会话，而不是在原项目中，
> 并且仍然需要确认执行，才会起新会话」；
> ②「在 cc-haha 中起链，可以保持在原项目中，但也还是需要确认执行」。
> 本文件是本轮的事实来源（全部盘上回读），结论与改动写进 `HANDOFF.md` 的 `## B38` 节。

## 一、用户看到的两行新项目，从哪来

`local_runtime_projects`（MCode 运行时库，`v2\sqlite\runtime-state.sqlite`，只读打开）盘上回读：

| project_id | workspace_dir | display_name | session_count |
|---|---|---|---|
| 7 | `F:\soft\00selfmade\filemanager` | `filemanager` | 186 |
| 2565 | `F:\soft\00selfmade\filemanager\sigma-file-manager` | `sigma-file-manager` | 1 |
| 2787 | `f:\soft\00selfmade\filemanager\sigma-file-manager` | （null） | 1 |
| 2801 | `f:\soft\00selfmade\filemanager` | （null） | 1（本次探针造成） |

**同一个目录出现了两行**，区别只在盘符大小写。MCode 用 `workspace_dir` 字符串**逐字**做项目键，
**大小写敏感**，所以 `F:\...` 与 `f:\...` 是两个不同的键。

链的三环与它们的归属（`local_runtime_sessions` 回读）：

| session_id | title | project_id | workspace_dir |
|---|---|---|---|
| `mvs_1ef61d6a2975467fb2c9673278377d02` | `84`（起链的那一环） | **7** | `F:\soft\00selfmade\filemanager` |
| `mvs_943352f199e14bf2b8f82e2c5e8b302b` | `relay-01of09-batch84` | 2787 | `f:\soft\00selfmade\filemanager\sigma-file-manager` |
| `mvs_ea5ebe51838e4e49908505258cae3c21` | `relay-02of09-batch85-…` | 2565 | `F:\soft\00selfmade\filemanager\sigma-file-manager` |

起链那一环在项目 7（用户日常看的 `filemanager`），链的两环却各自新建了一个项目行。

## 二、为什么链会传 `workspace_dir`

filemanager 现场装置是**旧版**（2026-11-27 11:04 装的 11-25/11-26 世代），四个脚本与工具本体全部漂移：

| 文件 | 现场 sha16 | 工具本体 sha16 | |
|---|---|---|---|
| `docs\relay\start-relay.ps1` | `753FBF3C03BB083E` | `C182B8B4BBF0F0DF` | DRIFT |
| `docs\relay\relay-spawn.ps1` | `438D5C375C7D92F4` | `D78DAA124E737BDB` | DRIFT |
| `docs\relay\relay-ledger.ps1` | `032C49C2BE21D1A7` | `C8E393FC848C3D38` | DRIFT |
| `docs\relay\relay-lock.ps1` | `23E51FB2619230DC` | `E6720164D93E2027` | DRIFT |

现场 `docs\relay\relay-runtime.json` 写的是：

```
runtime = mcode ; next_link_mode = session_tool
spawn_rule = "... pass only agent_name / title / workspace_dir (backslash absolute path) / model / content ..."
```

**旧装置的家规就是「传 `workspace_dir`」**，而 `workspace_dir` 让宿主按该目录精确匹配项目，
匹配不到就**插一行新项目**。B24 之后的工具本体已经改成「只传 `project`，禁传 `workspace_dir`」，
但**现场装置没换**。

链上真跑出来的调用（`mvs_943352f1…` 的 transcript）证实了这一点：
第 1 环用 `workspace_dir: "f:\\soft\\00selfmade\\filemanager\\sigma-file-manager"`（小写盘符），
第 2 环用 `"F:\\soft\\00selfmade\\filemanager\\sigma-file-manager"`（大写盘符）——
**一环一个大小写，于是侧栏出现两个 `sigma-file-manager` 项目**。

## 三、「要人工确认」是什么（实测，不是推测）

探针 1（本轮实跑）：`session_create(project="filemanager")` →

```
{"ok":true,"session_id":"mvs_2732fedeb39349c38f46f06a6e2d0bf2",
 "turn":{"mode":"activated"},"location":{"mode":"current","workspace_dir":"f:\\soft\\00selfmade\\filemanager"}}
```

- **没有要确认**：`ok:true`、`turn.mode=activated`、无审批等待、无 `questionnaire_requests` 记录。
  ⇒ MCode 的 `session_create` **不是天然带确认门的**；会话确实起得来、无人介入。
- **但传「项目名」会新建一行**：宿主把名字解析成 `f:\soft\00selfmade\filemanager`（盘符小写），
  与既有的第 7 行 `F:\soft\00selfmade\filemanager` 逐字不等 ⇒ **插了第 2801 行新项目**。
  ⇒ **项目键必须传 `project_list` 里那一行的 `workspace_dir` 原文，不能传 `display_name`。**

探针 2（本轮实跑，用于确认「传路径原文」是否复用既有行）：`session_create(project="F:\\soft\\00selfmade\\filemanager")`。

## 四、cc-haha 侧：确认门的来源

- 现场 cc-haha 主会话 transcript
  `E:\Users\Duanyi\.claude\projects\F--soft-00selfmade-ecclaw\88544396-….jsonl`：
  4 次 `CreateSession`，入参键 `{title, workDir, prompt, runtime:{providerId, modelId}}`，
  tool_result 全是 `"state":"review"`；链的 stage notes 原文：
  `CreateSession … returned state=review requiresReview=true … the desktop model-allocation card is awaiting human approval`。
- ⇒ cc-haha 的确认门 = **`CreateSession` 的 model-allocation 审阅卡**，只在主会话里有这个工具。
- B37 已经把 cc-haha 升为一等运行时（`next_link_mode=cli_driver`，链走无头 sidecar CLI，**不碰 `CreateSession`**），
  但**ecclaw 现场装置至今是旧版**（B37 补记已裁决「不热更」，因为当时那条链还在跑）。
  ⇒ 用户这次看到的 cc-haha 行为，跑的是**旧装置**。

## 五、根因汇总

| 症状 | 根因 | 证据 |
|---|---|---|
| 链开出两个 `sigma-file-manager` 项目 | 现场装置是旧版，家规写「传 `workspace_dir`」；且路径大小写在两环间不一致 | 现场 descriptor + transcript + 项目表逐字比较 |
| 链不在原项目 `filemanager` | 仓库根是 `F:\...\filemanager\sigma-file-manager`，它是项目 7 的**子目录**，不是任何注册项目键 ⇒ 只能「父目录托管」 | 项目表 7/2565/2787 |
| 每环都要人工确认 | 传 `workspace_dir` 触发宿主新建项目行 ⇒ 宿主对该新项目要人确认 | 探针 1：`project=` 直接 `ok:true`，无确认 |
| cc-haha 每环都要人工确认 | 现场装置是旧版 ⇒ 仍走主会话 `CreateSession` ⇒ review 审阅卡 | ecclaw transcript |

## 六、本轮要做的（工具本体 + 部署）

1. **项目键口径**：链开下一环只允许传 `project_list` 中那一行的 `workspace_dir` **原文**；
   **禁传 `display_name`**（宿主会把名字解析成小写盘符 ⇒ 新建项目行）。
2. **父目录托管**（filemanager 的形状）：仓库根是注册项目的子目录时，链必须托管到那个**祖先项目**，
   并把「所有命令走绝对路径」写进家规。工具本体已有 `-ExpectedHostProject` + `-AllowHostMismatch`，
   但**没有任何一步告诉使用者该用**，且默认路径会把链卡在「键不匹配 ⇒ 写 blocked」。
3. **装置漂移体检**：现场装置与工具本体不一致这件事**没有任何告警**（`publish` 只管两端技能根，不管现场）。
   要有一条只读体检，能报出「现场装置是旧契约（mcode/session_tool）」「现场文件与工具本体漂移」。
4. **cc-haha**：现场按 `-Runtime cc-haha` 重装（需等在跑的链自然收尾，否则新版锁的 permit/nonce 握手会拒掉旧链的交接）。
5. **侧栏垃圾项目**：`sigma-file-manager` 两行（2565/2787）与探针行 2801 的清理，等链收尾后一并处理（2565 里住着在跑的那一环）。

## 七、本轮实测记录（原始）

- 探针 1 返回：`{"ok":true,"session_id":"mvs_2732fedeb39349c38f46f06a6e2d0bf2",...,"workspace_dir":"f:\\soft\\00selfmade\\filemanager"}`
- 探针 1 回执（跨会话消息）：`RELAY_PROBE_B38_OK f:\soft\00selfmade\filemanager`
- 探针 2 返回：见下方「B38 补记」。
