# Stage 2 — 画布批量导出「完成态汇总卡」（成功 / 失败 / 跳过）

- 计划：`docs/plan-relay.md` Stage 2
- 执行会话：`9a405849-66a6-43e1-8364-e9de8133829f`（本会话直接执行；锁 holder 已由 `relay-lock.ps1` 接管，TTL 3600s）
- 基线 HEAD：`0ed4eed`（feat `13209e6` = 第一百三十八阶段；同提交回填 run179 = 2976 PASS / 4 FAIL / 3 SKIP）
- 阶段号：**第一百三十九阶段**

## 1. 探针（达笔渲染层 chunk · 铁证）

来源：`C:/Temp/ecclaw-verify/asar/dist/renderer/assets/CanvasPanel-BUNuSzgr.js`（758673 字节，达笔 asar 解包快照）。
探针方式：`node -e` 逐 token 定位 + 上下文切片（不启达笔进程）。

| 探针命中 | 原文片段 | 结论 |
|---|---|---|
| `导出全部图片` @243149 | `[{value:"all",label:"导出全部内容"},{value:"images",label:"导出全部图片"},{value:"psd",label:"导出全部 PSD"},{value:"videos",label:"导出全部视频"},{value:"selected",label:"导出选中内容"}]` | 达笔导出范围枚举五项；ecclaw 已有 all / images / selected（psd / videos 见 Stage 3） |
| 同段 @242733 | ``const n=`成功 ${t.succeeded} 项，失败 ${t.failed.length} 项，跳过 ${t.skipped.length} 项` `` | **达笔把「失败」与「跳过」分成两栏**，文案格式固定 |
| 同段 | `t.phase==="succeeded"?Ae.ok(\`导出完成：${t.succeeded} 项\`,1e4,r):t.phase==="partial"?Ae.warn(\`导出完成：${n}…\`):t.phase==="cancelled"?Ae.info("导出已取消"):Ae.err(t.message\|\|"导出失败，请重试")` | 达笔相位：succeeded / partial / cancelled / failed；partial 走 warn |
| `进度` @248582 | `section.oc-canvas-export-progress` + `div.oc-canvas-export-status[role=status]` + `p=t.phase==="packing"?"正在打包…":t.phase==="preparing"?"正在准备…":l?"正在导出…":…` + `<progress aria-label="已处理素材" max={Math.max(1,t.total)} value={t.completed}>` + 取消按钮 `oc-canvas-export-action.is-secondary` | 达笔进度卡 = **流式**（phase / completed / total 持续推送 + `<progress>` + 取消） |

**裁决（关键）**：达笔进度卡是流式的，因为它背后是一个**持续推送的导出任务对象**；
ecclaw 的 `canvas.exportImages` 是**一次 `ipcRenderer.invoke`**（主进程跑完整批才回结果）→ **拿不到任何中间态**。
`docs/plan-relay.md` Stage 2 明文授权「能只做完成态汇总就只做汇总」→ 本轮**只落完成态汇总**，
流式进度 + 取消需另开事件通道（改 IPC 形态、触发更重的契约变更），超出本阶段最小范围，留作候选。

## 2. 产品改动（本阶段写集内）

| 文件 | 改动 |
|---|---|
| `electron/shared/types.ts` | `CanvasImagesExportResult` **增字段** `failed: CanvasImagesExportSkip[]`；`skipped` 语义收窄为「没开始」（缺媒体引用）。达笔同口径：**跳过 ≠ 失败** |
| `electron/main/canvas/export.ts` | `exportCanvasImages` 把渲染 / 写盘异常从 `skipped` 改记 `failed`；返回 `{ dir, files, skipped, failed }` |
| `electron/preload/index.ts` | **零改动**（`exportImages` 是透传，返回类型随共享契约自动带上 `failed`） |
| `src/views/Canvas.tsx` | 新增 `exportReport` state；批量导出完成 → 落**成功 / 失败 / 跳过**三张清单；状态栏文案改达笔口径「导出完成：成功 N 项，失败 M 项，跳过 K 项」；工具条下渲染汇总卡（`canvas-export-report` / `-summary` / `-files` / `-failed` / `-skipped` / `-close`，可手动关闭） |
| `src/styles.css` | `.canvas-export-report` 系列样式（只用既有 CSS 变量，**渲染侧零裸 hex**） |
| `tools/suites/phase132-e2e.cjs` | 新增 **9** 条断言（不另起套件） |

## 3. 门禁数字

- `pnpm typecheck` → **0 错**（`tsconfig.node.json` + `tsconfig.web.json`）
- `pnpm build` → **通过**（out/main 635.16 kB · out/preload 11.90 kB · out/renderer/index 1385.09 kB）
- `tools/suites/phase132-e2e.cjs` → **SUMMARY 50 PASS / 0 FAIL**（原 41，**+9**）

  新增断言：
  1. 批量导出：渲染失败的项目进 `failed`（`batch-d`，与 `skipped` 分开）
  2. 批量导出：缺媒体的节点仍在 `skipped`（`batch-c`）
  3. 重载后「全部图片」范围可选（文档里已有图片节点）
  4. 面板范围切到 `images`
  5. 批量导出后出现完成态汇总卡
  6. 汇总卡文案含 成功 2 项 / 失败 1 项 / 跳过 1 项
  7. 汇总卡列出失败项（坏图2：图片缺失：…）
  8. 汇总卡列出跳过项（坏图：图片节点缺少媒体引用）
  9. 汇总卡列出成功文件（批量图）

- MCP 工具数**恒 27**（未动 `resources/mcp/`）；**零新增依赖**（未改 `package.json`）
- 未跑全量 L1（Stage 5 才跑；Stage 1 采纳基线 2976/4/3 不受本轮影响）

## 4. 本轮踩坑（留给下一环）

1. **JS 模板串内联 `evaluate`**：`JSON.parse((await evaluate(\`…\`)) || '{}')` 少一个右括号 → `SyntaxError: missing ) after argument list`（本轮踩到一次）。
2. **同作用域重复 `const scopeAttr`** → `SyntaxError: Identifier 'scopeAttr' has already been declared`（本轮踩到一次）。
3. **图片节点插不进 UI**（要走系统文件对话框）→ 磁盘改 `<userData>/openclaw/.openclaw/canvas/<docId>.json` 造节点；
   **渲染侧要看到新节点必须重载视图**：切到别的视图（`act-files`）再切回 `act-canvas` → CanvasView 卸载重挂 → 重新从磁盘 `loadDoc`。
   （只改磁盘不重载 → 渲染侧 `doc` 里没有图片节点 → 「全部图片」radio 仍 disabled → 点不动。）
4. 旧断言「缺媒体的节点进 skipped」在契约拆分后**依然成立**（`batch-c` 无 mediaCode → skipped；渲染出错才进 failed）—— 拆分不回归既有断言。

## 5. 下一阶段指针

`docs/plan-relay.md` **Stage 3** —— 画布线 PSD / 视频导出立项探针（产品代码零改动，除非裁决为「立项」则只落方案不实现）。
候选遗留：① 达笔导出范围枚举里的 `psd` / `videos` 两项 ecclaw 尚无；② ecclaw 节点类型目前只有 text / image / group。
