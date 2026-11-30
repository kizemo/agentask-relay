# 断言刷新轮 · 接力链 Stage 2（不占阶段号）

> 链：`docs/relay.json`（max_stages=4 / current_stage=2）· 计划：`docs/plan-relay-next.md` Stage 2
> 基线：run182 = **3072 PASS / 4 FAIL / 3 SKIP（107 套）**（`C:/Temp/ecclaw-verify/run182-full.log`）
> 写集：**仅 `tools/suites/*.cjs`**；产品码（src/ / electron/）一行未动，无新建套件文件。

---

## 一、这轮做什么

清掉上一链遗留的 4 条长期红（phase89 ×1、phase3r ×2、phase4s ×1），
逐条先证「断言过期 / 口径错」，再改断言；全量 L1 run183 对拍 run182 要求零新红。

---

## 二、逐条裁定（先证据，后改动）

### 1. phase89-e2e「窗口取到图标位图（WM_GETICON 非零）」— 环境不可见，断言过期

**证据（run182 逐套日志 `gui-phase89-e2e.log`）**

- `窗口图标取证: NO_ELECTRON_WINDOW`，随后品牌位 CDP/截屏断言全 PASS → 产品窗口确实活着。
- 取证脚本 `tools/fixtures/get-window-icon.ps1:23-26` 用 `Get-Process -Name electron | Where { $_.MainWindowHandle -ne 0 }`；
  `MainWindowHandle` 只枚举**调用进程所在桌面**的窗口。
- 跑批器把 phase89 放进 ISOLATED 族：`tools/run-gui-suites.cjs:149-160` → `startIsolatedInstance(9231)`，
  `desktopName='ecclaw-t9231'`（`tools/lib/launch-sandbox-instance.cjs:37/47`）→ **独立虚拟桌面**，窗口在别的桌面上。

**结论**：环境限制，不是产品缺陷。OS 级窗口查询在沙箱不可验证（与「OS 级按键断言记 SKIP」同口径）。

**处置**：`ECCLAW_SANDBOX=1` 且取证返回 `NO_ELECTRON_WINDOW|NO_ICON_HANDLE` → 记 `[*] SKIP` 并写明原因；
非沙箱真机仍按原判据 FAIL（不回退判据）。套件自摘要加 SKIP 计数。

> 注：其后两条「窗口图标位图含藏青方章 / 白色字形」在取证失败时会读仓内 `tools/fixtures/window-icon.png`
> 兜底（run182 亦如此 PASS）。这是本套件既有行为，本轮不动，留作后续候选。

### 2. phase3r-e2e「B3 kinds=[observe,approval] = 两类之和」— 漏算服务端回放上限

**证据**

- run182：B1 approval=1605、B2 observe=**2000**、B3 并集=**2000**；summary 全量 observe=**4233**。
- 产品口径：`electron/main/host-events.ts:403-409` —— 回放**默认 200、上限 2000**（`Math.min(...,2000)`）。
  observe 单类已被截到 2000，并集合集同样被截到 2000 → 旧断言 `并集 == 单类之和(3605)` 的前提（未截断）不成立。

**处置**：先取「不带 kinds 的 summary」拿全量总数，再按「某类回放条数 < 该类全量数 ⇒ 该类被截断」反推上限，
断言 `并集 == min(回放上限, 全量 approval + 全量 observe)`。未截断时退化为原等式（严格相等，不放水）。

### 3. phase3r-e2e「C3 summary 不带 kinds 时按全量聚合」— 两边口径不同

**证据**：旧断言拿 no-kinds 的 **summary 全量聚合**（observe 4233 / approval 1605 / page 2409）
去对 **回放条数**（受 2000 上限截断的那一窗：approval=372 / observe=1197）→ 永远不等。

**处置**：改成与**逐类 summary**（同样是全量口径）对拍：approval / observe / page 三类
`sumAll.byKind[k] === sumKind.byKind[k]`；这正是「不带 kinds = 全类并集」的原意。

### 4. phase4s-e2e「表格对象 · 多表每表各占一行」— 漏掉 phase53 的 `[表格属性]` 行

**证据**

- run182 实际：`[工作表 数据]` → `[表格] 仅显示名 (A1:A2) · 列 日期` → `[表格属性] 表头1行`（旧断言期待下一行就是第二张表）。
- 产品口径：`electron/main/document-preview.ts:7679` 每张表输出 `[表格] ${f.line}\n${f.props}\n`；
  `parseXlsxTablePropsLine`（6448-6462）在 `headerRowCount` 缺省时按 1 行输出 `[表格属性] 表头1行`。
- 夹具核查（解压 `tools/fixtures/st4s/tb2.xlsx`）：table1 `displayName=仅显示名 ref=A1:A2`、table2 `name=带&amp;名 ref=C1:D2`，
  两表均无 `tableStyleInfo/autoFilter/headerRowCount` → 各出一条 `[表格属性] 表头1行`；名字经实体解码输出 `带&名`。

**处置**：断言改为「两张 `[表格]` 行各自紧跟自己的 `[表格属性] 表头1行`」的完整 4 行序列。

---

## 三、改动清单（全部在 `tools/suites/`）

| 文件 | 改动 |
|---|---|
| `tools/suites/phase89-e2e.cjs` | 加 `skip()` 与 SKIP 计数；WM_GETICON 断言在沙箱且取证不可见时记 SKIP（原因入日志） |
| `tools/suites/phase3r-e2e.cjs` | B3 改「回放上限内并集」；C3 改「与逐类 summary 对拍」；不再把截断回放当全量数 |
| `tools/suites/phase4s-e2e.cjs` | 多表断言补入 phase53 的每表 `[表格属性]` 行 |

未改产品码、未新建套件文件、未跑真站套件 phase3s / phase3q。

---

## 四、验证证据

| 装置 | 结果 |
|---|---|
| `node --check` ×3 | 0 错 |
| 定向跑批（`node tools/run-gui-suites.cjs phase89 phase3r phase4s`，ECCLAW_SANDBOX=1） | **88 PASS / 0 FAIL / 1 SKIP**（phase89 19/0/1；phase3r 31/0；phase4s 38/0）· `C:/Temp/ecclaw-verify/run183-targeted.log` |
| 全量 L1 **run183** | 见下 |

### run183 对拍

- 跑批：`ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs` → `C:/Temp/ecclaw-verify/run183-full.log`
- 结果：**3076 PASS / 0 FAIL / 3 SKIP（107 套）**，0 个套件有红
- 对拍 run182（3072/4/3）= **+4 PASS / −4 FAIL / SKIP 持平**：phase89 19/1 → 19/0/1、phase3r 29/2 → 31/0、
  phase4s 37/1 → 38/0、phase96 59/0/2 → 60/0/1（上轮环境抖动恢复）；其余 103 套逐套同值 → **零新红**

---

## 五、边界 / 未做

- 只清 4 条长期红；其余套件未改。
- phase89 两条「窗口图标位图」兜底 PASS 的诚实性问题未处理（见 §二.1 注），留作候选。
- 产品缺陷：本轮未发现需要回退产品的项；4 条红全部定性为断言/口径过期。

---

## 六、链状态偏差（如实记录）

- 本环启动时台账 `status=blocked`（上一环因 `CreateSession` 被额度闸门拒绝而停链，`blocked_on` 已记）。
- 用户以 `relay-02of04` 明确派发本环（工作目录与阶段计划逐项指定）→ 视为人类放行；
  `set_status=running` 属人类专属（`relay-ledger.ps1` 会拒绝），本环**不伪造**该状态。
- 本环收尾按闸门提交 `stage_done=2 + bump_current_stage + sessions_append + notes_append`，
  并在 `notes` 留痕本偏差；台账终态 `status` 仍由人决定。