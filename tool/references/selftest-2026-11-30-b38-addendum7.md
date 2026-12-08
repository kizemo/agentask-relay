# selftest 留证 · B38 补记7（2026-11-30）：「裸 adopt」旧话术全面改 permit 闸门

- **原始日志**：`tool\references\selftest-2026-11-30-b38-addendum7.txt`（69040 B，LF，cr=0；CASE_PASS=597、CASE_FAIL=0、b38a7 新断言 9 条全 PASS）
- **背景与裁决**：`HANDOFF.md` B38 补记7（本文件是其证据附件）
- **运行根**：`C:\Users\Duanyi\AppData\Local\Temp\agentask-relay-selftest\20261130-142933`

## §0 修了什么

病根：B38 把锁升级为 prespawn/permit 闸门（verify 必须带 SPAWN_PERMIT 打印的 nonce；adopt 必须先有 permit）之后，多处文档仍教「拿到 session_id 立刻 `-Action adopt`」的旧话术（裸 adopt：无 permit、不带 `-Nonce`）。照抄旧话会被现代锁拒绝（`LOCK_REFUSED reason=permit_required / nonce_required`）。本轮把同一病根的全部旧话一次修齐，共 22 处精确替换（TEMP 一次性补丁脚本逐处计数=1 校验，预检残留裸 adopt=0）：

1. `tool\templates\AGENTS-RELAY-BLOCK.md`：A.4 / B.9 改 permit 闸门口径。
2. `tool\SKILL.md` 7 处：标题补 cc-haha；运行时表补 cc-haha 行；openclaw 行改「手动走 permit 闸门」；锁转交唯一路；起链四步；CLI 示例改 prespawn+verify 两行；注释补 cc-haha。
3. `protocol\AGENT-RELAY.md`：两处旧话改 permit 口径；补回缺失的 §10.7（PRE-SPAWN GATE）节。`tool\templates\AGENT-RELAY.md` 逐字同步（硬不变式）。
4. `tool\templates\ACTIVATION-SPAWN-openclaw.md`：L2 / STEP 3 改 verify；文末补 PRE-SPAWN GATE 节；全篇零 adopt（openclaw 无 CLI 驱动，只走手动闸门）。
5. `tool\templates\ACTIVATION-SPAWN-cc-haha.md` / `ACTIVATION-SPAWN-claude-code.md` / `ACTIVATION-SPAWN-codex.md`：STEP 3 手动兜底改「先 prespawn -Stage 0，再 adopt 带 -Nonce」。
6. `tool\references\deployment-openclaw.md`：第 4 步与 §6.5 改 permit 闸门。
7. `tool\templates\relay-lock.ps1`：帮助示例补 `-Nonce <nonce from SPAWN_PERMIT>`；`device\relay-lock.ps1` 逐字同步（硬不变式）。

CLI 驱动内部的 prespawn→adopt+nonce 路径本就现代，保留不动。`scripts\selftest.ps1` 新增 9 条 b38a7 断言（见 §2）。

## §1 运行

- 命令：`pwsh -NoProfile -File scripts\selftest.ps1 -EvidencePath E:\Users\Duanyi\AppData\Local\Temp\relay-selftest-b38a7.log`
- 后台任务 `bg_f0a00fc5-9ad5-4e1d-8453-334a88c707ee`：succeeded，Command exited with code 0（收口轮 task_query 复核）。
- 起讫 14:29:33 → 14:35:52（约 6 分钟），全程 CASE_PASS，无 CASE_FAIL。
- 运行期间未编辑 `tool\` 与工作区任何文件（B38 工具坑约束）。

## §2 判据

- 总判据：EXIT=0 且 SUITE_END fail=0（家规1）。
- 新增 9 条断言（插在 `f5_protocol_copies_are_byte_identical` 行后，全 ASCII 锚，不触 B.11/B33 既有断言锚）：
  - `b38a7_block_permit_gate`
  - `b38a7_block_adopt_lines_carry_nonce`
  - `b38a7_skill_adopt_lines_carry_nonce`
  - `b38a7_openclaw_shard_verify_no_adopt`
  - `b38a7_cc-haha_adopt_lines_carry_nonce`
  - `b38a7_claude-code_adopt_lines_carry_nonce`
  - `b38a7_codex_adopt_lines_carry_nonce`
  - `b38a7_protocol_permit_gate_section`
  - `b38a7_lock_usage_adopt_carries_nonce`
- 行规则（helper `B38AdoptLinesCarryNonce`）：凡含 `-Action adopt` 的行必带 `-Nonce`；openclaw shard 零 adopt；协议 §10.7 存在；block permit 三要素；lock 帮助示例带 nonce。
- 鉴别力（坏样本真被拒；b31l 块本轮实测，自 txt 盘上回读）：
  - `b31l_verify_without_a_nonce_is_refused exit=6 text=PERMIT_INVALID reason=nonce_required`
  - `b31l_adopt_without_a_permit_is_refused exit=3 text=LOCK_REFUSED reason=permit_required hint=take a permit with -Action prespawn before the hand-over`
  - `b31l_adopt_without_a_nonce_is_refused exit=3 text=LOCK_REFUSED reason=nonce_required`
  - `b31l_adopt_with_a_nonce_is_accepted exit=0 text=LOCK_ADOPTED holder=b31l-d prev_holder=b31l-c stage=0 nonce=e293515c27e34ea9`

## §3 结果（盘上回读）

- `14:35:52 SUITE_END pass=597 fail=0 root=C:\Users\Duanyi\AppData\Local\Temp\agentask-relay-selftest\20261130-142933`
- SELFTEST_EXIT=0（运行 wrapper stdout，不在 txt 内）；任务终态 succeeded / exited with code 0。
- raw txt 回读：bytes=69040 cr=0 CASE_PASS=597 CASE_FAIL=0 b38a7_pass=9。
- 断言总数 588 → 597（+9）。
- `MANUAL_STEP real_session_activation`：本套件从不真调 session_create，真链属人工验收点。

## §4 已验证 / 推断 / 未验证

- **已验证**：22 处替换全部落盘（22/22 PATCH_OK＋预检零残留）；device↔templates、protocol↔templates 逐字一致（selftest f5/b32 断言全绿）；597/0/EXIT=0；raw txt LF（cr=0）；改动 .ps1 纯 ASCII 无 BOM（补丁时 PS1_CHECK cr=0 nonascii=0 bom=False，收口门禁再复核）。
- **推断**：新话术与启动器 prompt 字面量一致——由既有 b31 锚断言本轮全绿背书，未逐字人工比对全部运行时。
- **未验证**：cc-haha 多环真链未跑（花真额度，问卷④未答）；filemanager 旧台账归档未批准（问卷①）；kizemo-profile 两处死链裁决未回（问卷⑤）；README 两件套（README.md / README.zh-CN.md）仍写 588 口径，候选、本轮未改。

## §5 工具坑（本轮新增/重申）

1. `$env:TEMP` 盘符陷阱：shell 的 TEMP=`C:\Users\Duanyi\AppData\Local\Temp`，而 write 工具落在 `E:\Users\Duanyi\AppData\Local\Temp`；补丁脚本首跑 exit=64，改字面 E 路径即成功。跨盘符引用一律用字面绝对路径。
2. 批量补丁走 TEMP 一次性脚本：22 处精确匹配、计数≠1 即 throw、预检残留裸 adopt 即 exit 2——比逐条 edit 省调用且可复核。
3. selftest 全程约 6 分钟：后台跑＋task_output 等待（wait_ms 上限 30000）；运行期间不得编辑 `tool\` 与工作区文件。
4. raw 留证收进 `tool\references\` 前统一 CRLF→LF（门禁 MD_TXT_CR_TOTAL 同时统计 .md 与 .txt，必须为 0）。