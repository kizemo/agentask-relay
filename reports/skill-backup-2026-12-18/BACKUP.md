# 技能备份 · 2026-12-18（agentask-relay B51 发布态）

## 这是什么

本目录是 **本仓库 B51 批次发布完成后**，「已发布技能」的**项目内备份**：把发布到全局 skill 根的技能文件
（`SKILL.md` + `scripts/` + `templates/`）原样复制一份到项目路径 `F:\soft\00selfmade\agentask-relay` 内，
供**离线对照 / 回滚 / 审计**使用。

- **备份来源（发布目标）**：
  - MiniMax Code：`D:\Users\Duanyi\.minimax\skills\agentask-relay`
  - cc-haha 镜像 1：`C:\Users\Duanyi\.claude\skills\agentask-relay`
  - cc-haha 镜像 2：`D:\Users\Duanyi\.claude\skills\agentask-relay`
- **备份脚本**：`C:\Users\Duanyi\AppData\Local\Temp\relay-b51-skillbackup.ps1`（一次性；备份动作本身无副作用，不改全局 skill 根）。
- **备份时间**：2026-12-18（B51 收尾：`selftest` → `publish` → `refresh-manifest` 之后）。

## 目录内容

| 路径 | 内容 |
|---|---|
| `SKILL.md` | 发布态技能说明书（与全局 skill 根逐字一致） |
| `scripts/` | 发布态安装器等脚本（与全局 skill 根逐字一致） |
| `templates/` | 发布态装置模板 17 件（含本轮新增 `relay-notify.ps1`），与全局 skill 根逐字一致 |
| `MANIFEST-SHA256.txt` | **发布态技能全树**（含 `references/` 留证）的 `sha16 \| bytes \| relpath` 清单 |

## 为什么 `references/` 只入清单、不入拷贝

`tool/references/` 是本仓库自己的留证区（约 120 个文件 / 2.9 MB），它**本来就在项目路径内**，
再复制一份只会制造重复与清单噪音。因此：**功能件（`SKILL.md` / `scripts/` / `templates/`）逐字备份，
`references/` 只记校验和**——想比对留证时用清单里的 sha16 对 `tool/references/` 现盘即可。

## 怎么用

1. **核对发布是否真落地**：比对三处 skill 根的 `templates/relay-notify.ps1` 与本目录 `templates/relay-notify.ps1` 的 sha256。
2. **回滚**：把本目录的 `SKILL.md` / `scripts/` / `templates/` 拷回对应 skill 根即可（**回滚属人工动作**）。
3. **换机/重装**：本目录可直接当作一份「已发布技能」离线包。

## 注意

- 本目录**不参与** `publish-relay.ps1` 的同步（它是备份，不是真源）；真源永远是 `tool/`。
- 本目录文件受仓库门禁约束：`.md` / `.txt` 一律 LF，`.ps1` 一律纯 ASCII 无 BOM。
