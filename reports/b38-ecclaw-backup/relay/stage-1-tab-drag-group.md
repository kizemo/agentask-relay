# 接力 Stage 1（新一轮 · 2026-11-27）：工作台「标签拖拽入组」

> 阶段：**第一百四十三阶段**（交付）
> 会话：桌面端 `phase144`（session `f0ad6b56-59bf-49c9-a092-14e9b2320833`）
> 上一环基线：phase142 收尾（`handoff-ecclaw-phase142-final-2026-11-27.md`）→ 本轮 = 新接力链 **stage 1**

## 一、选题（探针铁证自选，用户未显式勾选）

- 来源：phase142 handoff 候选清单第 2 项「拖拽标签入组（达笔 `gs()` 落点判定）」。
- 铁证（asar 快照 `C:/Temp/ecclaw-verify/asar/dist/renderer/assets/`，165 chunk）：
  - 拖拽真身在**渲染层 chunk** `mermaid-GHXKKRXX-BVo0TXde.js`（**不是** `browser-*` chunk）——
    探针脚本 `C:/Temp/ecclaw-verify/probe-drag-143.cjs` / `probe-groupdrag-143.cjs` / `probe-groupstr-143.cjs` / `probe-move-143.cjs`。
  - 函数 `gs()` 判落点，提交载荷 `e().drag({kind:'tab', tabId, beforeId, groupId})`。
  - 落点规则：落在**别的分组徽标**（空组 chip，`groupId = je.id`）或**该组成员标签范围** → 加入该分组；
    落在**自己所在分组** → 保持原分组；落在其它空白处 → `groupId = null`（移出分组）；徽标边缘有容差常量 `rT`。
  - 达笔 ctx menu / group panel **无拖拽**（只有 group-create / group-add / group-remove 菜单动作）。
  - 达笔主进程 `asar/dist-electron/electron/browser/session/serialization/utility.js` 有 `tab.groupId` 序列化
    → **分组跨重启持久化**（下一阶段选题依据）。
- ecclaw 现状：`src/` 里工作台标签条**无任何拖拽**（画布有、书签栏 phase114 有）。

## 二、实施

| 文件 | 改动 |
|---|---|
| `src/lib/tab-groups.ts` | 追加落点判定纯函数：`DropRect` / `GroupDropZone` / `GroupDropResult` 类型；`rectHit(r,x,y,tol)`（边缘容差，对齐达笔 `rT`）、`unionRects(rects)`（包围盒，空 → null）、`resolveGroupDrop(x,y,zones,currentGroupId,tol=6)` |
| `src/views/Workbench.tsx` | 标签条 pointer 拖拽基建（pointerdown → pointermove（4px 阈值）→ pointerup，监听挂 window）；`collectDropZones()` 从 DOM 实测落点区域（徽标 `[data-group-chip="gN"]` + 组内标签 `[data-group-id="gN"]` 包围盒）；成立则 `addTabToGroup` / `removeTabFromGroup`；命中徽标加 `.drop-target`；标签加 `data-tab-id` / `data-group-id` / `dragging` class；拖完 400ms 抑制误触 click；标签/徽标 `draggable={false}` + `onDragStart` 阻止默认 |
| `src/styles.css` | `.wb-group-chip.drop-target`（描边高亮）+ `.wb-tab.dragging`（半透明）+ 标签条与 `.wb-tab` 加 `user-select: none` |
| `tools/suites/phase95-e2e.cjs` | 第一百四十三阶段断言段（**并入已有套件，未新建套件文件**） |

**有意偏差**：① 达笔的拖拽**排序 / 整组拖动 / 组内插入位置**本轮不做（只做 groupId 归属语义）；
② ecclaw 标签条原本无任何拖拽，本轮新建 pointer 拖拽基建（达笔排序拖拽留待后续阶段）；
③ 徽标边缘容差取 6px（达笔 `rT` 为等效常量）。

## 三、门禁

- `pnpm typecheck` 退出 0 / `pnpm build` 退出 0。
- 落点纯函数自测 **16 PASS / 0 FAIL**（`C:/Temp/ecclaw-verify/tg143-selftest.cjs`；
  产物由 `npx tsc src/lib/tab-groups.ts --outDir C:/Temp/ecclaw-verify/tg143 --module commonjs --target es2020 --skipLibCheck` 生成）。
- `phase95-e2e` **334 PASS / 0 FAIL / 1 SKIP**（基线 324/0/1 → **+10**）。
- 受影响族（标签条 / 浏览器族）`phase96 phase97 phase98 phase99 phase100 phase105 phase106`
  **187 PASS / 0 FAIL / 2 SKIP**。
- 未改 `electron/shared/types.ts` / preload / `electron/main/index.ts` → **IPC 契约未变 → 不触发全量 L1**
  （基线沿用 run180 = 3002 PASS / 4 FAIL / 3 SKIP）。

## 四、踩坑（真机取证，产品侧已修）

1. **浏览器原生文本拖拽会打断指针序列**（本轮最硬的坑）：
   拖动标签标题时 Chromium 选中文本并触发原生 `dragstart`，紧跟一个 `pointercancel`
   → 指针序列在 `pointerup` 之前被掐断 → **落点判定根本没执行**（表现为「拖完没反应」，无任何报错）。
   证据：页面内挂事件记录器抓到 `pointerdown@889,53 → pointermove@789,53 → dragstart@889,53 → pointercancel`。
   修法：`user-select: none`（标签条 + `.wb-tab`）+ 标签/徽标 `draggable={false}` + `onDragStart` 阻止默认。
2. **「添加到新分组」菜单项只在没有任何分组时出现**：已有分组时菜单是「添加到分组 ›」两级
   （子菜单里才有「新建分组」）→ 脚本按 `wb-tab-ctx-group-create` 直接点会**静默落空**，分组根本没建出来。
3. **取分组徽标 id 不能用 `querySelector('[data-group-chip]')`**：标签条已有别的分组时取到的是**第一个**徽标，
   未必是本轮新建的 → 改用「新建前后 id 差集」。
4. **拖拽起点不能用标签几何中心**：窄标签的中心可能被关闭按钮 `.wb-tab-x` 盖住
   → 产品按设计（点在关闭按钮上不启动拖拽）不启动拖拽 → 脚本改用 `elementFromPoint` 校验过落在标签本体上的点。
5. **落点几何取自 DOM 实测**，不是推算：落点区域必须用 `getBoundingClientRect` 现取
   （组内标签会因入组重排而移动）。

## 五、交接

- 交付：`handoff-ecclaw-phase143-final-2026-11-27.md`；下一轮指针 `prompt-ecclaw-phase145-next.md`。
- 下一环选题（探针已确认成立）：**第一百四十四阶段 = 分组跨重启持久化**
  （达笔主进程 `session/serialization/utility.js` 有 `tab.groupId` 序列化）。
