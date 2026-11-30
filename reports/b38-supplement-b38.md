### B38 补记（收口后复核：filemanager 现场链仍在跑，装置热更继续推迟）

<!--LIVE-->

**结论**：filemanager 的接力链**没有结束、仍在推进**（台账 `status=running`、锁 `LIVE`、阶段仍在前进；精确值见上面 LIVE 行，均为脚本盘上回读）。因此「等链自然跑完再装新版 MCode 装置」这条用户裁决**继续有效**；本轮**没有**对 filemanager 做任何安装或热更动作（新版锁的 permit+nonce 握手会拒旧链的 adopt，B37 已验证该不兼容点）。

**本轮额外校正**：本节「已验证/推断/未验证」第 2 条里的 `MD_TXT_CR_TOTAL` 此前是中间态计数（Tee-Object 写出的 CRLF 日志尚未归一化时统计的），已按最终清单日志盘上回读值订正；订正后的取值同时写在上面的 LIVE 行里，可逐字复核。

**人工验收点（均未变）**

1. filemanager 链自然结束后装新版 MCode 装置（带 `-HostProject "F:\soft\00selfmade\filemanager"`），并由用户在该项目内起一条新链，验收「下一环留在原项目 + 不再要人工确认才起新会话」。
2. cc-haha 多环真链（要花真 provider 的钱）。
3. `tool\templates\AGENTS-RELAY-BLOCK.md` 第 4 条 permit+nonce 旧话（改它要再走一轮 selftest+publish）。
4. B36~B38 工作树改动的 commit/push 处置。
