# 接力 Stage 2（新一轮 · 2026-11-27）：工作台「标签分组」跨重启持久化

> 阶段：**第一百四十四阶段**（交付）
> 会话：桌面端 `phase144`（接力链 stage 2）
> 上一环基线：stage 1 收尾（`docs/relay/stage-1-tab-drag-group.md` / `handoff-ecclaw-phase143-final-2026-11-27.md`）

## 一、选题与铁证

- 来源：phase142 / phase143 handoff 候选清单「分组跨重启持久化」。
- 铁证（达笔主进程 asar 快照）：`asar/dist-electron/electron/browser/session/serialization/utility.js`
  序列化 `tab.groupId` → **分组归属随会话跨重启恢复**。
- ecclaw 现状（stage 2 开局核对）：分组定义与归属**只在 React state 里** → 重启全丢
  （phase142 记录里明写「分组不跨重启持久化」）。

## 二、实施

| 文件 | 改动 |
|---|---|
| `src/lib/tab-groups.ts` | 追加持久化纯函数：`tabGroupKey(partition,url)`（派生键 `partition + '\0' + url`）、`serializeGroupState(groups,assignment,tabs)`、`parseGroupState(raw)`（坏数据 → `null`，fail-closed）、`groupEntryId(entry)`、`restoreGroupAssignment(entries,tabs,used)`（按键配对 + `used` 集合防重复认领）、`mergeGroupState(live,disk,deletedGroupIds,removedKeys)`、`groupStateSignature(state)`（顺序无关指纹） |
| `src/views/Workbench.tsx` | 持久化块：启动读回 settings → 按派生键还原归属（标签没回来就不还原）→ 改名/改色/入组/出组/关组 → 指纹变了才写回；用户**显式移出分组 / 删组**分别记 `groupRemovedRef` / `groupDeletedRef` → 盘上旧条目作废 |
| `tools/suites/phase95-e2e.cjs` | 第一百四十四阶段断言段（**并入已有套件，未新建套件文件**）：Part A = 写回 settings 的 6 条断言；Part B = 隔离实例（独立 user-data-dir + CDP 9244）跨重启 10 条断言 |

**键口径**：**不能用 `tabId`** —— 主进程 tabSeq 顺延分配，重启后重排 → 改用
`partition + '\0' + url` 派生键；同一 partition 同一 URL 多开 → 按出现顺序一一配对。

**落盘位置**：settings 顶层扁平键 `browserTabGroups`（`ecclaw-settings.json`）——
`settings:get` / `settings:set` 本就是通用键值通道 → **零 IPC 契约改动**
（`electron/shared/types.ts` / preload / `main/index.ts` 全不动 → 不触发全量 L1）。
**不放渲染侧 localStorage**：prod 走 file:// origin 不可靠 + 仓内零先例。

**有意偏差**：达笔把 `groupId` 挂在 tab 序列化体上；ecclaw 用派生键旁路（tabId 不稳定）。

## 三、门禁

- `pnpm typecheck` 退出 0 / `pnpm build` 退出 0。
- 持久化纯函数自测 **26 PASS / 0 FAIL**（`C:/Temp/ecclaw-verify/tg144-selftest.cjs`）。
- `phase95-e2e` **350 PASS / 0 FAIL / 1 SKIP**（基线 334/0/1 → **+16**）。
  跨重启实测：`g1 → g1`（分组 id 跨重启一致）、组内标签恢复 `in-group`、徽标计数 = 1。
- 受影响族 `phase96 phase97 phase98 phase99 phase100 phase105 phase106`
  **187 PASS / 0 FAIL / 2 SKIP**（与 stage 1 同值 → 无回归）。
- 未改 IPC 契约 → **不触发全量 L1**（基线沿用 run180 = 3002 PASS / 4 FAIL / 3 SKIP）。

## 四、踩坑（真机取证）

1. **`mergeGroupState` 的判据不能用「键在当前标签里」**：启动时归属**还没还原**，
   那样会在还原前把盘上状态抹平 → 改用「运行时已有同键归属」+ 显式
   `deletedGroupIds` / `removedKeys` 两个集合。
2. **settings 是浅合并 → 键删不掉**：套件收尾只能把 `browserTabGroups` **原样写回原值**
   （原本没有则写回 `null`），不能"删键"。
3. **跨重启验证必须用隔离 profile**：真实 profile 会被用户实例占用 → 用
   `tools/lib/launch-sandbox-instance.cjs` 起独立 user-data-dir + 独立 CDP 端口（9244），
   重启时**同一个 user-data-dir**（换目录 = 丢会话 = 假红）。
4. **`tabId` 跨重启重排**：跨重启断言要比**派生键与分组 id**，不能比 tabId。
5. **用户显式移出分组 / 删除分组必须显式记账**：否则盘上旧条目被当"标签还没回来"保留
   → 重启后分组又回来了（与用户操作矛盾）。

## 五、下一环

- 台账：stage 2 → `stage_done`（见 `docs/relay.json`，只经 `docs\relay\relay-ledger.ps1` 两段式写回）。
- 下一环（stage 3）：L1 全量对拍 **run181**（本轮未改契约，但 stage 3 需与拖拽排序候选一并核）
  + 拖拽排序候选（达笔拖拽排序 / 整组拖动 / 组内插入位置，本轮有意不做）。
