# Stage 5 · 全量 L1 对拍（run180）（2026-11-27）

- 会话：`c837bb02-fbdf-4759-8c49-42d1d3b6f4dc`（relay-05of06-l1-regression）
- 阶段号：**不占阶段号**（对拍轮，与 stage 1 的 run179 回填轮同性质；功能阶段号止于第一百四十一阶段）
- 性质：**纯验证轮**（产品代码零改动、零新增依赖、未跑单个补跑套件）

---

## 1. 结论

- `run180` = **3002 PASS / 4 FAIL / 3 SKIP（3 个套件有红）**；对照基线 `run179` = 2976 / 4 / 3。
- 增量 = **+26 PASS**，与 stages 2-4 的新增断言**逐条对得上**：
  - `phase132-e2e` 41 → 50（+9）＝ stage 2「画布批量导出完成态汇总卡」新增断言；
  - `phase95-e2e` 271 → 288（+17）＝ stage 4「工作台垂直标签栏」新增断言（stage 4 已单独跑过 288/0/1，此处复现）。
  - 9 + 17 = 26 = 3002 − 2976 → **数字完全闭合，无来源不明的增量**。
- 红点**逐套同名同数**，与 run179 完全一致：
  `phase89 19/1 rc=1`、`phase3r 29/2 rc=1`、`phase4s 37/1 rc=1`；
  另有三个 `rc=1` 但 0 FAIL 的老面孔（`login-state` / `poll-subscribe` / `whitelist`）与 run179 一致（套件启动即 FATAL，非断言红）。
- SKIP 集合一致：`phase95-e2e` SKIP=1、`phase96-e2e` SKIP=2（OS 级按键断言）。
- **无新增红点** → 不需要单跑复核（无红可复），也**没有任何产品回滚**。
- **采纳 run180 为新基线**。

---

## 2. 证据

| 项 | 路径 / 数字 |
| --- | --- |
| 跑批日志 | `C:/Temp/ecclaw-verify/stage5-l1-run180.log`（末行 `=== ALL: 3002 PASS / 4 FAIL / 3 SKIP（3 个套件有红）===`） |
| 摘要 | `C:/Temp/ecclaw-verify/gui-summary.txt`（107 行 `PASS=` 行；跑批器自写） |
| 本轮逐套清单 | `C:/Temp/ecclaw-verify/stage5-run180.txt`（107 行） |
| 基线逐套清单 | `C:/Temp/ecclaw-verify/stage5-baseline-run179.txt`（107 行，自 `run179-full.log` 提取） |
| 基线原始日志 | `C:/Temp/ecclaw-verify/run179-full.log` |
| 套件数 | 107 套（run179 = 107 套，一致；无新增/下线套件） |

### 2.1 逐套差分（run180 − run179）全量

```
9c9
< phase132-e2e.cjs: PASS=41 FAIL=0
---
> phase132-e2e.cjs: PASS=50 FAIL=0
99c99
< phase95-e2e.cjs: PASS=271 FAIL=0 SKIP=1
---
> phase95-e2e.cjs: PASS=288 FAIL=0 SKIP=1
```

**只有这两套变了，其余 105 套逐字相同。**

---

## 3. 预检（PRE-FLIGHT）记录

跑批前逐项核过，缺一项就是成片假红：

1. **8897 / 8898 mock 在监听**：两个都不是跑批器自己起的。
   - 8897 = `C:\Temp\ecclaw-verify\fixture-writer.cjs`（`/api/writer/stats` 探针返回 `{"echoCount":0,"echoes":[]}`）；
   - 8898 = `C:\Temp\ecclaw-verify\fixture-server.cjs`（`GET /` → HTTP 200）。
   - 本轮两进程都是**本会话新起**的（跑批前 `netstat` 两个端口均无 LISTENING）。
2. **无同名 runner 在跑**：`C:/Temp/ecclaw-verify/gui-runner.lock` 不存在（跑批器自建的互斥锁，跑前无残留 pid），
   且进程表里没有 `run-gui-suites` 进程、没有 `electron.exe` 实例 → 不存在抢 REAL 调试端口 / 抢焦点 / 抢 profile 的风险。
3. **不用陈旧 worktree 副本跑**：跑批在**主检出** `F:\soft\00selfmade\ecclaw` 下执行
   （本会话 cwd 是 harness worktree `.claude\worktrees\desktop-main-c837bb02`，只做只读探查与文档写入目标路径，不用于跑批）。
4. 跑批环境：`ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs`（跑批器自身也会把 `ECCLAW_SANDBOX=1` 注入每套件环境）。

---

## 4. 红点判读（逐条）

| 套件 | run179 | run180 | 判读 |
| --- | --- | --- | --- |
| `phase89-e2e` | 19 PASS / 1 FAIL | 19 PASS / 1 FAIL | 同名同数 → 老红，非本轮引入 |
| `phase3r-e2e` | 29 PASS / 2 FAIL | 29 PASS / 2 FAIL | 同名同数 → 老红，非本轮引入 |
| `phase4s-e2e` | 37 PASS / 1 FAIL | 37 PASS / 1 FAIL | 同名同数 → 老红，非本轮引入 |
| `login-state-e2e` | 0/0 rc=1 | 0/0 rc=1 | 启动即 FATAL（无断言红），与 run179 一致 |
| `poll-subscribe-e2e` | 0/0 rc=1 | 0/0 rc=1 | 同上 |
| `whitelist-e2e` | 0/0 rc=1 | 0/0 rc=1 | 同上 |

**没有需要单跑复核的新红点**，因此本轮**未做任何补跑套件**、**未改任何断言**、**未回滚任何产品码**。

---

## 5. 本轮验证到的改动（stages 2-4 累计）

| 阶段 | 改动 | L1 体现 |
| --- | --- | --- |
| Stage 2（第一百三十九阶段） | 画布批量导出「完成态汇总卡」：契约拆 `failed`/`skipped`，面板渲染成功/失败/跳过清单 | `phase132-e2e` +9（全绿） |
| Stage 3（第一百四十阶段） | PSD / 视频导出**立项探针**：裁决不立项，产品代码零改动 | L1 无变化（预期） |
| Stage 4（第一百四十一阶段） | 工作台垂直标签栏（`browserTabPosition` 等 3 偏好键 + 布局 + 收起 + 宽度） | `phase95-e2e` +17（全绿，与 stage 4 单跑 288/0/1 一致） |

---

## 6. 回填

- `README.md` §5.146：写入 run180 数字、逐套差分、红点集合、采纳结论。
- `task.md`：状态段 + 「全量 L1 对拍轮（run180）」阶段节。
- 新基线：**L1 = 3002 PASS / 4 FAIL / 3 SKIP**（红套件 phase89 19/1、phase3r 29/2、phase4s 37/1）。

---

## 7. 下一环（Stage 6 · 收尾与接力）

写 `handoff-ecclaw-phase141+-final-2026-11-27.md` + `prompt-ecclaw-phase142-next.md`（<30 行，只留指针），
更新 `task.md` / `README.md`，台账写 `status=done`，结束接力链。
