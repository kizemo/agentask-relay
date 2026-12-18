# prompt · agentask-relay 修复执行单（承接 2026-12-18 移交单）

> 本文件是**给 agentask-relay 项目的执行指针**；完整缺陷清单与规格在同仓 `handoff-2026-12-18.md`（commit `7845132`），**以那份为准，本文件不重复**。

## 承接

- 上游仓：`F:\soft\00selfmade\agentask-relay`（HEAD `7845132`）
- 移交单：`handoff-2026-12-18.md` §2 缺陷表（R1–R8）· §3 可移植规格 · §4 待裁决项（U1/U2/U7/U8）
- ecclaw 侧已落地实现（**可直接移植**）：`F:\soft\00selfmade\ecclaw\docs\relay\relay-notify.ps1`（ecclaw commit `0c8c1a4`），已实测：`status` / `watch` / `once` 三动作 + 完成瞬间自动写 handoff / prompt / `CHAIN-RESULT.md` + `msg.exe` 桌面通知。

## 本轮必做（按优先级）

1. **R1（主项）**：`relay-notify.ps1` 收进 `device/`，镜像 `tool/templates/`；`start-relay.ps1` 起链成功后**自动拉起 watcher** ⇒ 链完成/阻塞即刻回报，激活侧不必再轮询台账。
   验收：起一条 2 环测试链，末环结束时**不依赖任何人在场**，链目录出现 `chain-status.json`（`chain_status` 为终态）+ handoff 被追加状态段 + prompt 被更新 + 收到桌面通知。
2. **R2**：`relay-spawn.ps1` 的 spawn 输出**改为流式追加**，或至少在起环后写首行 `SPAWN_STARTED` 与周期性心跳行（当前链在飞期间该文件恒为 701 B）。
3. **R3**：`relay-lock.ps1` 的 attempt 增 `state=running` + `last_beat_at`（`relay-watch.ps1` 续心跳时回写），使「在跑 vs 卡住」可判定。
4. **R4**：spawn 头行改打 `$resolvedStage`（当前打 `$Stage`，与记录里的 stage 自相矛盾）。
5. **R5**：`relay-wiring-check.cjs` 增加**启动器渲染自检**（读 `start-relay.ps1` 渲染产物反查标记逐字存在）⇒「wiring 绿」真正蕴含「启动器渲染对」。
6. **R6**：429 退避：区分「5 小时额度块」（可等块末重置 ⇒ 退避重试）与「日/周额度」（须人工 ⇒ 判 blocked 并留证）。
7. **R7**：起环前校验 cc-haha `providers.json` 的 `activeId` 所指 provider **与主会话 provider 一致**，不一致则起环前报错退出；或让 `--model` 支持 `providerId/modelId` 限定形式（同名同 URL 不同 key 会串额度池，ecclaw C53 环 2 因此被 5 小时额度打死）。
8. **R8**：装置升级改**整件 sha 校验和比对**（ecclaw 侧 `relay-watch.ps1` 已比上游旧一版）。

## 约束

- 写集：`device/` · `tool/templates/` · `tool/SKILL.md` · `scripts/selftest.ps1` · 上游仓 md 文档。
- **禁**：改 ecclaw 仓（那边只提交交接文档）；改上游协议语义而不写 `protocol/AGENT-RELAY.md`；用「删文件」来清理旧实现。
- **必须自带自测**：`scripts/selftest.ps1` 全绿（当前基线 `pass=713 fail=0`，不得回退）；新增能力要配自测用例。
- 版本与发版、push 属人工检查点。

## 完成后回写

在上游仓写 `handoff-<date>.md`（做了什么 / 每条 R 的落点与验收输出 / 未解决项），并在 ecclaw 侧 `handoff-ecclaw-relay-c53-start-2026-12-18.md` 追加一段「上游已吸收的条目」，保持两个项目信息同步。

## 必读顺序

1. `handoff-2026-12-18.md`（本单正文）
2. `handoff-2026-12-17.md`（B49 起环装置：双 pid / 收工判据，**勿重复做**）
3. `device/relay-watch.ps1`（已有「死链接自动接管：换 session id + 台账 patch + 重写 prompt + 拿锁」能力，R1 应复用它而不是另起炉灶）
4. `F:\soft\00selfmade\ecclaw\docs\relay\relay-notify.ps1`（ecclaw 已跑通的实现）
