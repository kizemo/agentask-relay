# Stage 3 交叉核对笔记（PSD / 视频导出探针）· 会话 c811803d

> **性质**：这是 stage 3 的**重复派发副本**会话留下的只读交叉核对材料。
> stage 3 的**唯一owner** = 会话 `7d20641c-3298-49ce-83eb-86437e6d0c48`（它先 adopt 了 `docs\relay\.relay.lock`；
> 本会话已把锁 adopt 回它，回显 `LOCK_ADOPTED holder=7d20641c prev_holder=c811803d stage=3`）。
> 本文件**不**是 stage 3 的交付物（交付物 = `docs\relay\stage-3-*.md`，由 owner 写），仅供交叉核对与审计。
> 本会话**未**改任何产品代码、**未**碰 `docs\relay.json`、**未**起 relay-04of06。

## 0. 重复派发事实

| 项 | 值 |
|---|---|
| 控制会话（发信方） | `9a405849-66a6-43e1-8364-e9de8133829f`（同时是 stage 2 的执行会话） |
| 副本 A（owner） | `7d20641c-3298-49ce-83eb-86437e6d0c48`，worktree `desktop-main-7d20641c` |
| 副本 B（本会话） | `c811803d-c1b1-477e-91be-e8d5cd52cafa`，worktree `desktop-main-c811803d` |
| 两份 brief | 逐字相同，同一目标 batch（stage 3 = PSD / 视频导出立项探针） |
| 写集冲突 | 两边都写 `F:\soft\00selfmade\ecclaw\docs\relay\stage-3-*.md` + 同一台账 → 真冲突 |
| 仲裁 | 锁先到先得：`relay-lock.ps1 -Action adopt` 是无条件覆盖（非 CAS），所以只能靠「谁先持有」判定；A 先持有 → A 拥有 stage 3 |

## 1. ecclaw 侧现状（铁证：文件 + 行号 + 原文）

| 探针 | 位置 | 原文 / 结果 |
|---|---|---|
| 节点类型联合 | `electron/shared/types.ts:786` | `export type CanvasNodeType = 'text' \| 'image' \| 'group'` |
| 渲染侧建节点 | `src/views/Canvas.tsx` | `type: 'text'` @792；`type: 'group'` @807、@842；`type: 'image'` @921、@967 —— **无 psd / video / layered-image / audio** |
| 渲染侧 psd/video 词 | `src\` 全目录 grep `\b(psd\|video)\b` | **0 命中** |
| 主进程导出只认 image | `electron/main/canvas/export.ts:584` | `const images = doc.nodes.filter((n) => n.type === 'image')` |
| 导出契约（无 scope 枚举字段） | `electron/shared/types.ts:1070-1079` | `CanvasImagesExportOptions { format?: 'png' \| 'jpg'; background?: 'white' \| 'transparent'; padding?: number; scale?: number }` |
| 导出面板 scope 文案 | `src/views/Canvas.tsx:1721 / 1735` | `全部内容`（all）/ `选中内容`（selected）；「全部图片」radio 在无 image 节点时 disabled（@1742-1752） |
| 媒体存储只收位图 | `electron/main/canvas/media.ts:16` | `const IMAGE_EXTS = new Set(['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.svg', '.avif'])` |
| 像素读取边界 | `electron/main/canvas/media.ts:139` | 注释原文：`只支持位图（PNG/JPG/WEBP/BMP/GIF/AVIF）；SVG 等矢量格式读不出像素 → 明确报错，不猜。` |
| ecclaw 依赖集 | `package.json` | 7 个：`@napi-rs/canvas, @xyflow/react, fflate, openclaw, pdfjs-dist, react, react-dom` —— **无 ag-psd、无 ffmpeg 封装** |

## 2. 达笔（dabi）侧口径（chunk = `C:/Temp/ecclaw-verify/asar/dist/renderer/assets/CanvasPanel-BUNuSzgr.js`）

> 字节数实测 **763788**（`ls -la` 2026-11-27）。`docs/relay/stage-2-export-progress.md` 写的是 758673 —— 快照不同，
> **stage 3 文档里请按当前文件实测值引用，或直接引原文片段而不引裸偏移**。

| 探针 | 字节偏移 | 原文片段 | 结论 |
|---|---|---|---|
| 导出范围枚举 | @243197 | `const $k=[{value:"all",label:"导出全部内容"},{value:"images",label:"导出全部图片"},{value:"psd",label:"导出全部 PSD"},{value:"videos",label:"导出全部视频"},{value:"selected",label:"导出选中内容"}];` | 达笔五项；ecclaw 已有 all / images / selected，**缺 psd / videos** |
| 收集函数（collectItems 本体） | @158452 起 | `const u=c.type==="layered-image"\|\|!!c.data.layeredImage, d=Mn(c), f=u?"psd":(d?.kind)??(c.data.type==="video"?"video":c.type); if(e==="images"&&f!=="image"\|\|e==="videos"&&f!=="video"\|\|e==="psd"&&f!=="psd")continue;` | **psd 来自独立节点类型 `layered-image`**（`data.layeredImage.layers` + `data.layerMedia`）；**video 不是节点类型**，是 media 的 `kind==="video"` |
| psd 项结构 | @158756 | `u&&((l=c.data.layeredImage)!=null&&l.layers.length)?o.push({nodeId:c.id,title:h,kind:"psd",image:c.data.layeredImage,media:c.data.layerMedia??{}}):...` | psd 项 = 图层树 + 媒体引用，**不是光栅** |
| 节点类型全集 | @256384 / @680863 / @681509 | `(e.type==="image"\|\|e.type==="layered-image"\|\|e.type==="video"\|\|e.type==="audio")`；`x.type!=="image"&&x.type!=="layered-image"&&x.type!=="video"&&x.type!=="audio"&&x.type!=="group"` | 达笔画布节点 = image / layered-image / video / audio / group（ecclaw 只有 text / image / group） |
| 视频预览渲染 | @224714 | `fe.kind==="video"?g.jsx("video",{src:Yt,poster:fe.posterUrl,crossOrigin:"anonymous",controls:!0,autoPlay:!0,onLoadedMetadata:F=>K({width:F.currentTarget.videoWidth,height:F.currentTarget.videoHeight})},fe.id):null` | 视频节点渲染 = HTML5 `<video>` + **poster 缩略图** + 元数据回填宽高 |
| PSD 导出走独立 IPC | @739621 | `G=await Ce.canvas.exportLayers({documentId:R.documentId,nodeId:v.id,bytes:J}); if(!G.ok)throw new Error(G.message); Ud(G.filePath)` | PSD 导出 = `canvas.exportLayers` IPC → 主进程写盘，**不复用图片导出管线** |
| PSD 导出是独立作业系统 | @240246 起 | `class zk{...rr(this,"psd",new Map);...}async start(e,n){...const r=await this.api().startExport(e)...}` + `this.psd.get(e)` / `e.psdItemId` / `controller.abort()` / `onExportChanged` / `revision` | PSD 导出 = **带 jobId/revision/取消的导出作业管理器**，与 `exportImages` 的一次性 invoke 是两套东西 |

## 3. 依赖成本（达笔真身 → ecclaw 若要引入的代价）

| 能力 | 达笔实现位置 | 依赖 | ecclaw 现状 |
|---|---|---|---|
| PSD 读写 | `dist-electron/electron/thumbnail-utility.js`：`writePsd` ×8、`writePsdBuffer` ×3、`writePsdUint` ×3、`readPsd` ×8、`readPsdHeader` ×3；`dist-electron/electron/main.js`：`readPsdPreview` ×4 | **`ag-psd` ^31.0.2**（`asar/package.json:25`） | **无**（deps 仅 7 个） |
| PSD 预览 | 渲染层独立 chunk `PsdPreview-c7i1dGZs.js`（4124 字节） | ag-psd 读取 + 自绘 | 无 |
| PSD 编码 | 渲染层独立 chunk `layeredImagePsd-BcA_C5NA.js`（3773 字节，导出 `createLayeredImagePsd`）→ 字节经 `exportLayers` 交主进程落盘 | ag-psd | 无 |
| 视频 | 主进程 42 处 `ffmpeg` / 11 处 `ffmpegBinaryPath` / 6 处 `ffmpegBin`；**asar 包内 `find -iname "*ffmpeg*"` = 0 命中**（二进制**不在包内**，运行时外部解析） | 外部 ffmpeg 二进制 + 分发 | 无 |
| 视频导出 | 收集阶段 kind="media"（媒体记录），即**搬运原文件**而非转码 | 无新编码库（前提：只搬运） | 媒体层只收位图（media.ts:16） |

**引入代价清单（若立项）**：
1. 新节点类型（`layered-image` / `video` / 可选 `audio`）→ 渲染层 `NODE_TYPES` + 渲染分支 + 落盘文档 schema + 历史/快照兼容；
2. 新依赖 **`ag-psd` ^31.0.2**（PSD 编解码）—— 与「零新增依赖」铁律冲突，属人工裁决点；
3. 新依赖/分发 **ffmpeg 二进制**（视频转码或抽帧 poster）—— 二进制分发是发布链路问题；
4. 媒体存储扩展（位图 → 视频容器 / PSD 图层树），现 `IMAGE_EXTS` 白名单与「只支持位图」注释都要改；
5. 导出作业系统（PSD 走 jobId/revision/取消，ecclaw 现在是一次性 `ipcRenderer.invoke`）；
6. 渲染侧新增 `<video>` 分支 + poster 缩略图生成。

## 4. 交叉核对建议的裁决（供 owner 参考，裁决权在 owner）

- **PSD 导出：不立项。** 达笔的 PSD = 图层编辑器产物（`layered-image` 节点 + 图层树 + ag-psd 编解码 + 独立导出作业），
  ecclaw 侧**连图层编辑能力都没有**，只补「导出 PSD」会产生「导不出可编辑 PSD」的半截功能；
  且必然新增 `ag-psd` 依赖（零新增依赖铁律 + 人工验收点）。
- **视频导出：不立项。** 达笔视频节点是媒体记录的一种（`kind==="video"`），本身不难；
  但 ecclaw 媒体层是**位图专用**（`IMAGE_EXTS` + 显式报错策略），扩到视频要改存储白名单、像素探测与缩略图生成，
  并牵出 ffmpeg 外部二进制的分发问题；ecclaw 画布当前定位是图文排版，视频无对应产品场景。
- 两条都属于「新增依赖 + 新节点类型 + 新存储形态」的组合拳，**不是单阶段可闭环**，建议进候选池但不在本轮立项。

## 5. 本会话的动作边界（合规声明）

- 未改任何产品代码（`src\` / `electron\` / `resources\mcp\` / `tools\` / `package.json` 全未动）。
- 未写 `docs\relay\stage-3-*.md`（属 owner 写集）、未改 `docs\relay.json`（台账只经闸门，由 owner 操作）。
- 未执行任何 git 写操作（未 add / 未 commit / 未 push）。
- 只做了锁 adopt 两次（把锁交还 owner）+ 纯只读探针 + 跨会话消息。
