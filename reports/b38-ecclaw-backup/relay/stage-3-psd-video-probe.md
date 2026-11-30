# Stage 3 — 画布线 PSD / 视频导出立项探针（裁决：**不立项**）

- 计划：`docs/plan-relay.md` Stage 3
- 执行会话：`7d20641c-3298-49ce-83eb-86437e6d0c48`（worktree `.claude/worktrees/desktop-main-7d20641c`；**所有写操作落在主仓** `F:\soft\00selfmade\ecclaw`）
- 基线 HEAD：`24d0bc8`（docs：下一环指向 stage 3）
- 阶段号：**第一百四十阶段（探针轮 · 产品代码零改动）**
- 写集：`docs\relay\stage-3-*.md` + `README.md` / `task.md` 追加 + 台账 patch 文件 + 交叉核对文件（随本文一并提交）
- **产品代码零改动**（`src\` / `electron\` / `resources\mcp\` / `tools\` / `package.json` 全未动；未新增任何依赖；未跑全量 L1 —— Stage 5 才跑）

---

## 0. 裁决摘要

| 候选 | 裁决 | 一句话理由 |
|---|---|---|
| 画布 **PSD** 节点 / 导出 | **不立项（证伪）** | 达笔的 PSD 是**图层编辑器**的产物（`layered-image` 节点 + 图层树 + `ag-psd` 编解码 + 独立导出作业系统）；ecclaw 连图层编辑都没有，只补「导出 PSD」= 半截功能，且必然新增 `ag-psd` 依赖（撞「零新增依赖」铁律 = 人工验收点） |
| 画布 **视频**节点 / 导出 | **不立项（证伪）** | 达笔视频节点本质是**媒体记录的一种 `kind`**，本身不难；但 ecclaw 媒体层是**位图专用**（`IMAGE_EXTS` 白名单 + 「读不出像素就明确报错」策略），扩到视频要改存储白名单 / 像素探测 / poster 缩略图，并牵出**外部 ffmpeg 二进制**（达笔自己都只是运行时 PATH 解析、不打包）；ecclaw 画布当前定位是图文排版，视频无对应产品场景 |
| 二者合计 | **进候选池，不在本轮立项** | 「新节点类型 + 新依赖 + 新存储形态 + 新导出作业系统」是组合拳，**不是单阶段可闭环**；作为独立阶段立项（而非搭车某个导出阶段）才合理 |

**明确回答 Stage 3 的两个动作要求**：
1. 「探针 ecclaw 是否存在 PSD/视频节点类型」→ **不存在**（铁证见 §1），「不立项」证据成立。
2. 「探针达笔批量导出对 PSD/视频的文件处理」→ 已挖到底（§2）：PSD 走**独立 IPC + 独立作业系统 + ag-psd**；视频走**媒体搬运**（收集阶段 `kind:"media"`），渲染靠 HTML5 `<video>` + poster，**转码/抽帧靠外部 ffmpeg**。

---

## 1. ecclaw 侧现状（铁证：文件 + 行号 + 原文）

| # | 探针 | 位置 | 原文 / 结果 |
|---|---|---|---|
| 1 | **节点类型联合（唯一真源）** | `electron/shared/types.ts:786` | `export type CanvasNodeType = 'text' \| 'image' \| 'group'` |
| 2 | 节点类型注释（上游 doc） | `electron/shared/types.ts:780-785` | `画布节点类型。` / `- text：多行文案节点（中文友好）` / `- image：图片节点（只存媒体引用，不存二进制）` / `- group：分组容器（可装子节点）` |
| 3 | 渲染侧建节点入口 | `src/views/Canvas.tsx` | `type: 'text'` @792；`type: 'group'` @807、@842；`type: 'image'` @921、@967 —— **无 psd / video / layered-image / audio** |
| 4 | 渲染侧节点渲染映射 | `src/views/Canvas.tsx:57-61` | `const NODE_TYPES: NodeTypes = { text: CanvasTextNode, image: CanvasImageNode, group: CanvasGroupNode }` |
| 5 | `src\` 全目录 psd/video 词 | `grep -rni "psd\|video" src electron` | 仅 2 处**与画布无关**：`electron/main/browser-page-tree.ts:22`（HTML 标签白名单 `'audio','video',...`）、`electron/main/platform-actions.ts:147`（`"saveVideos: async () => null,"` 平台桩）→ **画布侧 0 命中** |
| 6 | **主进程批量导出只认 image** | `electron/main/canvas/export.ts:584` | `const images = doc.nodes.filter((n) => n.type === 'image')` |
| 7 | 导出契约（**无 scope 枚举字段**） | `electron/shared/types.ts:1070-1079` | `CanvasImagesExportOptions { format?: 'png' \| 'jpg'; background?: 'white' \| 'transparent'; padding?: number; scale?: number }` |
| 8 | 渲染侧 scope 联合 | `src/views/Canvas.tsx:245` | `scope: 'all' \| 'selected' \| 'images'` —— **无 psd / videos** |
| 9 | 导出面板范围 radio | `src/views/Canvas.tsx:1713-1758` | 「全部内容」@1719 / 「选中内容」@1733 / 「全部图片」@1753（无 image 节点时 `disabled` @1752） |
| 10 | **媒体存储白名单（位图专用）** | `electron/main/canvas/media.ts:16` | `const IMAGE_EXTS = new Set(['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.svg', '.avif'])` |
| 11 | 像素读取边界（显式报错策略） | `electron/main/canvas/media.ts:139` | `只支持位图（PNG/JPG/WEBP/BMP/GIF/AVIF）；SVG 等矢量格式读不出像素 → 明确报错，不猜。` |
| 12 | ecclaw 依赖集 | `package.json` | 7 个：`@napi-rs/canvas` / `@xyflow/react` / `fflate` / `openclaw` / `pdfjs-dist` / `react` / `react-dom` —— **无 ag-psd、无 ffmpeg 封装** |

**§1 结论**：ecclaw **既没有 PSD 节点类型，也没有视频节点类型**；连「媒体层只收位图」都是写进注释的显式设计决策（#11）。Stage 3 动作 1 的「记录不立项证据」成立。

---

## 2. 达笔（dabi）侧口径（铁证）

> 快照：`C:/Temp/ecclaw-verify/asar/dist/renderer/assets/CanvasPanel-BUNuSzgr.js`
> **偏移口径澄清**（stage-2 文档留下的坑）：该文件**磁盘字节 = 763788**，但 **JS 字符串字符数 = 758673**（含多字节中文）。
> stage-2 写的「758673 字节」其实是**字符数**；下文偏移一律是 **node `indexOf` 在 UTF-8 字符串上的字符偏移**，不是字节偏移。
> 引用时以**原文片段**为准，不依赖裸偏移数字。

### 2.1 导出范围枚举（ecclaw 缺 psd / videos 两项）

```
const $k=[{value:"all",label:"导出全部内容"},{value:"images",label:"导出全部图片"},
          {value:"psd",label:"导出全部 PSD"},{value:"videos",label:"导出全部视频"},
          {value:"selected",label:"导出选中内容"}];
```

→ 达笔五项；**ecclaw 已有 all / images / selected，缺 psd / videos**（与 §1 #8 一致）。

### 2.2 收集函数本体 `xa(t, scope, ...)`（即 stage-2 提法里的 `collectItems`）

```js
function xa(t,e,n=[]){ ...
  const u=c.type==="layered-image"||!!c.data.layeredImage, d=Mn(c),
        f=u?"psd":(d==null?void 0:d.kind)??(c.data.type==="video"?"video":c.type);
  if(e==="images"&&f!=="image"||e==="videos"&&f!=="video"||e==="psd"&&f!=="psd")continue;
  const h=((a=c.data.title)==null?void 0:a.trim())||(d==null?void 0:d.name)||"未命名素材";
  u&&((l=c.data.layeredImage)!=null&&l.layers.length)
    ? o.push({nodeId:c.id,title:h,kind:"psd",image:c.data.layeredImage,media:c.data.layerMedia??{}})
    : !u&&c.type!=="text"&&(d!=null&&d.id)
      ? o.push({nodeId:c.id,title:h,kind:"media",media:d})
      : s.push({nodeId:c.id,title:h,message:c.type==="text"?"文本不生成素材文件":"暂无可导出的结果"})
  ...
  return {items:o,skipped:s}
```

**两条关键口径**：

1. **PSD 不是「图片的一种」，是独立节点类型 `layered-image`** —— 判据 `c.type==="layered-image" || !!c.data.layeredImage`；
   其载荷是**图层树 + 媒体引用**（`data.layeredImage.layers` + `data.layerMedia`），**不是光栅**。
   → ecclaw 要「导出 PSD」，得先有**图层化图像节点**，否则无从收集。
2. **视频不是节点类型，是媒体记录的一种 `kind`** —— `(d?.kind) ?? (c.data.type==="video" ? "video" : c.type)`，
   其中 `d = Mn(c)` = 节点的当前媒体（`data.media` + `data.mediaItems` + `data.activeMediaIndex`）。
   → ecclaw 要「导出视频」，得先把媒体层从**位图**扩到**任意媒体**。

### 2.3 视频节点的渲染（HTML5 `<video>` + poster 缩略图）

```js
fe.kind==="video" ? g.jsx("video",{src:Yt,poster:fe.posterUrl,crossOrigin:"anonymous",
  controls:!0,autoPlay:!0,onLoadedMetadata:F=>K({width:F.currentTarget.videoWidth,
  height:F.currentTarget.videoHeight})},fe.id) : null
```

→ 需要 **poster 缩略图**（达笔另有一个 `video`/`audio` 节点的独立渲染分支与「查看视频 / 播放音频」预览态，见
`"(a==null?void 0:a.kind)==="video"?"查看视频":(a==null?void 0:a.kind)==="audio"?"播放音频":"查看大图"`）。

### 2.4 达笔节点类型全集（ecclaw 只覆盖 3/5）

- 渲染态判据：`e.type==="image"||e.type==="layered-image"||e.type==="video"||e.type==="audio"||e.type==="group"`
- 复制态判据：`Z.type!=="image"&&Z.type!=="layered-image"&&Z.type!=="video"&&Z.type!=="audio"&&Z.type!=="group"` → 被跳过

→ 达笔画布节点 = **image / layered-image / video / audio / group**；ecclaw = **text / image / group**。

### 2.5 PSD 导出 = 独立 IPC + 独立作业系统（**不复用图片导出管线**）

```js
// 渲染层 → 主进程
J = await U(M, V.data.layerMedia || {});
G = await Ce.canvas.exportLayers({documentId:R.documentId, nodeId:v.id, bytes:J});
if(!G.ok) throw new Error(G.message);
```

```js
class zk { constructor(e,n){ rr(this,"jobs",new Map); rr(this,"listeners",new Set); rr(this,"unsubscribe");
                              rr(this,"psd",new Map); rr(this,"pending",new Set); ... }
  async start(e,n){ ... const r = await this.api().startExport(e); ... this.api().onExportChanged(r=>this.accept(r)) ... }
  async encodePsd(e,n,r){ const o = await this.api().getExportPsd(e,n); ...
      const {createLayeredImagePsd:s} = await Cu(async()=>{ const {createLayeredImagePsd:a} = await import("./layeredImagePsd-BcA_C5NA.js"); ... });
      const i = await s(o.image, o.media, r);
      await this.api().submitExportPsd({jobId:e, itemId:n, bytes:i}) ... }
}
```

→ PSD 导出是**带 `jobId` / `revision` / `psdItemId` / `AbortController` 取消 / `onExportChanged` 推送**的**导出作业管理器**；
ecclaw 现在的 `canvas.exportImages` 是**一次 `ipcRenderer.invoke`**（主进程跑完整批才回结果）—— 两套东西。

### 2.6 PSD 编码实现（独立 chunk，依赖 ag-psd）

- `dist/renderer/assets/layeredImagePsd-BcA_C5NA.js`（**3773 字节**）：导出 `createLayeredImagePsd` / `getPsdLayerBounds`；
  内部逐图层 `drawImage` 到离屏 canvas → 合成 → 调用
  `const {writePsdUint8Array:p} = await import("./index-Ci9DnNL-.js").then(d=>d.i)` → `p({width,height,children,canvas},{generateThumbnail:!0,noBackground:!0})`；
  另有体积闸门 `if(m.reduce(...) > 128*1024*1024) throw new Error("图层尺寸过大，无法导出 PSD")`。
- `dist/renderer/assets/PsdPreview-c7i1dGZs.js`（**4124 字节**）：PSD **预览**（另一个独立 chunk）。
- `dist/renderer/assets/index-Ci9DnNL-.js`（293187 字符）：**ag-psd 本体** —— 导出面
  `readPsd / writePsd / writePsdUint8Array / writePsdBuffer / getLayerCanvas / decodeLayerPixels / getCompositeCanvas / byteArrayToBase64 / initializeCanvas`；
  内部含 PSD 二进制标记 `8BIM`、层遮罩 `layerMask`、合成图 `composite`。

### 2.7 依赖成本（达笔真身 → ecclaw 若要引入）

| 能力 | 达笔实现位置（已独立复核） | 依赖 | ecclaw 现状 |
|---|---|---|---|
| PSD 读写（主进程） | `dist-electron/electron/thumbnail-utility.js`：`writePsd` ×8、`writePsdBuffer` ×3、`writePsdUint` ×4、`readPsd` ×8、`readPsdHeader` ×3；`dist-electron/electron/main.js`：`readPsd` ×6（含 `readPsdPreview`） | **`ag-psd` ^31.0.2**（`asar/package.json:25`，包名 `com.dabiai.desktop` 3.0.20） | **无**（deps 仅 7 个） |
| PSD 预览 | 渲染层独立 chunk `PsdPreview-c7i1dGZs.js` | ag-psd 读取 + 自绘 | 无 |
| PSD 编码 | 渲染层独立 chunk `layeredImagePsd-BcA_C5NA.js` → 字节交主进程 `exportLayers` 落盘 | ag-psd | 无 |
| 视频转码 / poster | 主进程多处 `ffmpeg` / `ffmpegBinaryPath`；**实现是** `ffmpegBinaryPath(){let bin=process.platform==="win32"?"ffmpeg.exe":"ffmpeg"` → **运行时 PATH 解析** | **外部 ffmpeg 二进制**（`find asar -iname "*ffmpeg*"` = **0 命中 → 不在包内**） | 无 |
| 视频导出（收集阶段） | `kind:"media"` = **搬运原文件**（收集阶段不转码） | 无新编码库（前提：只搬运） | 媒体层位图专用（§1 #10/#11） |

### 2.8 若立项的最小可行范围 + 依赖评估（**本轮不实施**）

按依赖由浅到深，**只有第 1 档是单阶段可闭环**：

| 档 | 内容 | 新依赖 | 新节点类型 | 风险 |
|---|---|---|---|---|
| **档 1（本轮唯一可考虑的单阶段项）** | **只搬运视频原文件**（不转码、不抽帧）：媒体层 `IMAGE_EXTS` → 媒体白名单扩容 + 视频节点渲染（`<video>` 无 poster，占位图）+ 「导出全部视频」= 复制媒体文件 | **零**（不引 ffmpeg、不引 ag-psd） | `video` | 但：poster 缺失、无法在画布上预览画面 → 产品体验残缺；且视频文件可能几十上百 MB，落盘体积与 `MAX_BYTES=20MB` 上限冲突要重新定 |
| 档 2 | 档 1 + ffmpeg 抽帧做 poster + 转码 | 外部 ffmpeg 二进制（**分发链路问题**，达笔自己都是运行时解析） | `video` | 依赖外部二进制 = 安装/分发/离线场景全要处理 |
| 档 3 | **PSD**：图层化图像节点（`layered-image` + `data.layeredImage.layers` + `data.layerMedia`）+ 图层编辑器 + PSD 导出作业系统（`startExport` / `getExportPsd` / `submitExportPsd` / `onExportChanged` / 取消）+ ag-psd 编码 | **`ag-psd` ^31.0.2**（撞「零新增依赖」铁律 = 人工验收点） | `layered-image` | **工作量最大**：达笔这块横跨图层编辑器 + 导出作业 + 编解码三层；ecclaw 只补导出 = 半截功能 |

**档 2 / 档 3 的结论**：**不是单阶段可闭环**，且都命中人工验收点（新依赖 / 外部二进制分发）→ 本轮**不立项**，进候选池。

---

## 3. 交叉核对（重复派发副本会话 `c811803d` 的只读材料）

控制会话同时派发了**两份内容完全相同的 stage 3 链接**（owner = `7d20641c` / 副本 = `c811803d`），写集同一绝对路径 → 真冲突。
按 `relay-lock.ps1 -Action adopt` 的先到先得语义，owner = `7d20641c`（本会话）；副本已把锁交还并停手，
**未写 stage-3 文档、未碰台账、未起 relay-04、未做任何 git 写操作**。

副本的只读材料留在 `docs/relay/crosscheck-stage3-psd-video-c811803d.md`（9127 字节，**本轮随本文一并提交**）。
**本文已把副本的每条关键主张重新独立复核**，逐条结果：

| 副本主张 | 独立复核结果 |
|---|---|
| `types.ts:786` 节点联合 = text/image/group | ✅ 一致（§1 #1） |
| `export.ts:584` 只导 image | ✅ 一致（§1 #6） |
| `media.ts:16` `IMAGE_EXTS` 位图白名单 | ✅ 一致（§1 #10） |
| `media.ts:139` 「只支持位图…明确报错，不猜」 | ✅ 一致（§1 #11） |
| ecclaw deps 7 个、无 ag-psd / 无 ffmpeg | ✅ 一致（§1 #12） |
| `asar/package.json:25` `"ag-psd": "^31.0.2"` | ✅ 一致（§2.7；补：包名 `com.dabiai.desktop` 3.0.20） |
| 主进程 `writePsd` / `readPsd` / `readPsdPreview` | ✅ 一致，计数微调：`thumbnail-utility.js` `writePsd` ×8 / `writePsdBuffer` ×3 / **`writePsdUint` ×4**（副本记 ×3，实为 ×4，`writePsdUint8Array` 含在内）/ `readPsd` ×8 / `readPsdHeader` ×3；`main.js` `readPsd` ×6 |
| `PsdPreview` + `layeredImagePsd` 两个独立渲染层 chunk | ✅ 一致（4124 / 3773 字节，§2.6） |
| ffmpeg **不在 asar 包内** | ✅ 一致（`find asar -iname "*ffmpeg*"` = 0；补：实现是 `ffmpegBinaryPath(){let bin=...?"ffmpeg.exe":"ffmpeg"` → 运行时 PATH 解析） |
| 达笔节点全集 image/layered-image/video/audio/group | ✅ 一致（§2.4） |
| 字节数 763788 vs stage-2 的 758673 | ✅ 已澄清：763788 = **磁盘字节**，758673 = **字符数**（多字节中文）；stage-2 把字符数写成了字节数。§2 开头已加口径说明 |

> 副本与本会话结论**无冲突**，最终裁决由 owner（本会话）定稿 = §0。

---

## 4. 门禁 / 数字

- **产品代码零改动** → `pnpm typecheck` / `pnpm build` 无需重跑（本阶段不动 `src\` / `electron\` / `package.json`）；
  Stage 1 采纳的 L1 基线 **2976 PASS / 4 FAIL / 3 SKIP** 不受本轮影响。
- **未跑任何套件**（Stage 3 是纯探针轮，计划明文「产品代码零改动」）。
- MCP 工具数**恒 27**（未动 `resources/mcp/`）；**零新增依赖**（未改 `package.json`）。
- 未起全量 L1 runner（Stage 5 才跑）。
- 产物文件：`docs/relay/stage-3-psd-video-probe.md`（本文）+ `docs/relay/crosscheck-stage3-psd-video-c811803d.md`（副本只读材料，随文提交）。

---

## 5. 本轮踩坑（留给下一环）

1. **偏移口径混淆（字节 vs 字符）**：stage-2 文档写「758673 字节」，实测该文件**磁盘 763788 字节 / 758673 字符**（多字节中文）。
   `node -e` 的 `indexOf` 给的是**字符偏移**。**引用达笔 chunk 一律引原文片段，不引裸偏移数字**（否则跨快照必错）。
2. **`node -e` 里 `require("./package.json")` 会炸**：`ERR_INVALID_PACKAGE_CONFIG` —— 达笔的 `asar/package.json` 里有
   `">` 之类的非标准内容，`require` 走 nearest-package-json 解析失败。改用 `fs.readFileSync` + 手工切字符串。
3. **重复派发**：控制会话同一阶段派了两份（stage 1 也有同款）。锁是「无条件 adopt」不是 CAS → **先到先得**，
   后到者必须让位；副本的只读材料要**重新独立复核**再引用（副本自报的 `writePsdUint` 计数就与实测差 1）。
4. **写操作必须落在主仓**：本会话 cwd 是 harness 建的 worktree（`.claude/worktrees/desktop-main-7d20641c`），
   但 `relay.json` / 锁文件 / 台账闸门脚本（`relay-ledger.ps1` 由 `$PSScriptRoot` 推 `repoRoot`）**全部解析到主仓**
   `F:\soft\00selfmade\ecclaw` → 文档与 commit 必须走主仓路径，worktree 只做只读探针。

---

## 6. 下一阶段指针

`docs/plan-relay.md` **Stage 4** —— 浏览器线候选探针与实施（最多探 3 条，证伪则换下一条）。
本阶段留给 Stage 4 的两条候选（**已证伪、勿再探**）：
① 达笔导出范围枚举里的 `psd` / `videos` 两项 → ecclaw 不引入（理由见 §0）；
② ecclaw 节点类型只有 text / image / group → 「补 video 节点（只搬文件、档 1）」是**唯一无新依赖**的可选后续，
   但需用户/人工确认「零新依赖 + 产品体验残缺（无 poster）」是否值得，属**人工裁决点**，本轮**不擅自立项**。
