# Stage 1 · C2 取证复核与范围裁定（拖拽让位 = 逐格 translate，非预览框）

> 链路：接力链 worker `relay-01of04-c2-evidence`，Stage 1 of 4。
> 本阶段**产品码零改动**，唯一产物 = 本文件（`docs/relay/stage-1-c2-inventory.md`）。
> 中间产物只落 `C:\Temp\ecclaw-verify\`（仓库外）。

---

## 一、取证方法（偏移量与字节长度**本环当场重取**，不沿用上一链数值）

探针源（达笔 asar 渲染层 chunk）：

```
C:\Temp\ecclaw-verify\asar\dist\renderer\assets\mermaid-GHXKKRXX-BVo0TXde.js
```

| 项 | 本环实测 | 与前链是否一致 |
| --- | --- | --- |
| 字节长度（`fs.statSync().size`） | **1,230,842 B** | 一致 |
| UTF-16 长度（`readFileSync(...,'utf8').length`） | 1,200,790 | 一致 |
| mtime | 2026-11-17T15:59:11.849Z | 一致 |
| `--group-preview-left` charOffset | **1189738**（byteOffset 1219467） | **一致（前链 @1189738）** |
| `--group-preview-right` charOffset | **1189771**（byteOffset 1219500） | **一致（前链 @1189771）** |

- 偏移口径 = **JS 字符串 UTF-16 code unit 下标**（`str.indexOf(tok)`），与前链同口径，故可直接对拍。
- 含引号 token 的起点分别为 char **1189737** / **1189770**（`"` 字符本身）。
- `group-preview` 在该 chunk 内**仅 2 处命中**（即上述两处写入点），无其它读取点；读取发生在 CSS 侧（见 §2.3）。
- 探针脚本（可重跑，同目录）：`c2-probe-stage1.cjs`（偏移统计）、`c2-probe-stage1-slice.cjs`（±700 窗口）、
  `c2-probe-stage1-ctx.cjs`（模式计数 + CSS 资产扫描）、`c2-probe-stage1-slice2..16.cjs`（分段切片）、
  `c2-probe-stage1-css.cjs` / `css2.cjs`（CSS 规则）、`c2-probe-stage1-final.cjs`（token 精确偏移）、
  `c2-probe-stage1-slice15.cjs`（`rn.current=` 定位）；同名 `.txt` 日志同目录。

---

## 二、铁证原文（达笔 asar 逐字）

### 2.1 `--group-preview-*` 的写入点（char 1189038–1190438 窗口，group render 内）

```js
const I=!!(Z!=null&&Z.active&&Z.kind==="group"&&Z.id===k.group.id),
      F=(tn==null?void 0:tn.get(`g${k.group.id}`))??0,
      G=(tn==null?void 0:tn.get(`c${k.group.id}`))??0,
      ie=I||rn.current;
let he=G,Ce=0;
if(Z!=null&&Z.active&&Z.kind==="tab"){
  const Ne=Z.top.find(ct=>ct.kind==="group"&&ct.id===k.group.id),
        Fe=(Me=Z.tabs.find(ct=>ct.id===Z.id))==null?void 0:Me.groupId;
  if(Ne&&(wn===k.group.id||Fe===k.group.id)){
    let ct=wn===k.group.id?Ne.width:G+(Ne.chipRight??0)+(Ne.paddingRight??0);
    for(const Be of Z.tabs){
      if(!(Be.id===Z.id?wn===k.group.id:Be.groupId===k.group.id))continue;
      const $e=Be.left+((tn==null?void 0:tn.get(`t${Be.id}`))??0)-Ne.left-F;
      he=Math.min(he,$e-(Ne.paddingLeft??0)),
      ct=Math.max(ct,$e+Be.width+(Ne.paddingRight??0))
    }
    Ce=Ne.width-ct
  }
}
const He={"--group-preview-left":`${he}px`,"--group-preview-right":`${Ce}px`,
  ...F||I?{transform:`translate${T?"Y":"X"}(${F}px)`}:{},
  ...ie?{transition:"none"}:{}};
return d.jsxs("div",{"data-group-id":k.group.id,
  className:`tab-group group-${k.group.color}`+(I?" dragging":"")+(wn===k.group.id?" drag-target":""),
  style:He,children:[ d.jsx("button",{type:"button","data-group-chip":k.group.id,
    className:"tab-group-chip"+(k.group.collapsed?" collapsed":""),
    style:{transform:G?`translate${T?"Y":"X"}(${G}px)`:void 0,
           transition:rn.current?"none":"transform 0.18s ease"}, ...}) ]})
```

token 精确偏移（char / byte）：

| token | char | byte |
| --- | --- | --- |
| `let he=G,Ce=0` | 1189168 | — |
| `if(Z!=null&&Z.active&&Z.kind==="tab")` | 1189182 | — |
| `const Ne=Z.top.find` | 1189220 | — |
| `let ct=wn===k.group.id` | 1189388 | — |
| `for(const Be of Z.tabs)` | 1189461 | — |
| `const $e=Be.left` | 1189553 | — |
| `he=Math.min(he,$e-` | 1189623 | — |
| `ct=Math.max(ct,$e+` | 1189662 | — |
| `Ce=Ne.width-ct` | 1189711 | — |
| `const He={` | 1189727 | — |
| `"--group-preview-left"` | 1189737 | 1219466 |
| `"--group-preview-right"` | 1189770 | 1219499 |
| `...F||I?{transform` | 1189804 | — |
| `...ie?{transition:"none"}` | 1189859 | — |
| ``className:`tab-group`` | 1189937 | — |

### 2.2 两个变量的**真实语义**（不是预览框宽高）

- 基坐标 `Ne` = `Z.top` 中该分组槽位（`left` / `width` / `paddingLeft` / `paddingRight` / `chipRight`，来自 DOM 实测 rect + `getComputedStyle`，chunk 1171900–1172320 的 `Mn()` 构建）。
- `Be.left` / `Be.width` = 被拖标签在 `Z.tabs` 里的实测 rect；`tn.get('t'+id)` = 该标签的实时让位位移；`F = tn.get('g'+groupId)` = 整组位移。
- `$e = Be.left + tOffset - Ne.left - F`（相对组内容原点的标签左边界）。
- `he`（= `--group-preview-left`）= min over 参与标签 of (`$e - paddingLeft`)；初值 `G = tn.get('c'+groupId)`（组徽标位移量）。
- `ct` = max over 参与标签 of (`$e + width + paddingRight`)；初值 = `Ne.width`（当 `wn===group.id`，即落点目标是本组）或 `G + chipRight + paddingRight`。
- `Ce`（= `--group-preview-right`）= `Ne.width - ct`（组右侧剩余空白）。

⇒ **左变量 = 目标区间左边界（相对组左边界）；右变量 = 组右边界到目标区间右端的空白。**
⇒ 结论：**这是「组内目标区间的左右 inset」，不是拖拽预览框的宽/高。**

### 2.3 CSS 读取点（真实消费方 = 组容器装饰层裁切）

`asar/dist/renderer/assets/index-sm8e1fV4.css`（87,564 B，命中 char 69332 / 69369 / 69568 / 69605）与
`toolbar-xCCiRX_h.css`（74,834 B，char 68425 / 68462 / 68661 / 68698）同款：

```css
.tab-group{position:relative;display:flex;align-items:flex-end;align-self:flex-end;gap:2px;height:100%;padding:6px 8px 0;flex-shrink:1;min-width:0;border-radius:9px 9px 0 0;transition:transform .18s ease}
.tab-group:before{content:"";position:absolute;top:0;bottom:0;left:var(--group-preview-left, 0px);right:var(--group-preview-right, 0px);border-radius:inherit;background:color-mix(in srgb,var(--g) 14%,transparent);z-index:0;pointer-events:none}
.tab-group:after{content:"";position:absolute;bottom:0;left:var(--group-preview-left, 0px);right:var(--group-preview-right, 0px);height:2px;background:var(--g);z-index:1;pointer-events:none}
.tab-group.dragging{z-index:3;cursor:grabbing;box-shadow:0 4px 12px #0000002e}
```

垂直态版 `mermaid-GHXKKRXX-CuKaQx1s.css`（59,141 B；char 50433 / 50466 / 50689 / 50734 / 51405 / 56054 / 56105）：

```css
#toolbar.vertical-tabs .tab-group:before{inset:var(--group-preview-left, 0px) 0 var(--group-preview-right, 0px);background:transparent}
#toolbar.vertical-tabs .tab-group.drag-target:before{background:color-mix(in srgb,var(--g) 10%,transparent)}
#toolbar.vertical-tabs .tab-group:after{inset:max(34px,calc(var(--group-preview-left, 0px) + 34px)) auto var(--group-preview-right, 0px) 4px;height:auto;width:2px;border-radius:1px}
#toolbar.vertical-tabs .tab-group.drag-target:has(>.tab-group-chip.collapsed):after{top:var(--group-preview-left, 0px)}
.vertical-tabs-collapsed #toolbar.vertical-tabs .tab-group:after{top:max(4px,calc(var(--group-preview-left, 0px) + 4px));bottom:calc(var(--group-preview-right, 0px) + 4px);left:0}
```

⇒ 两个变量裁切 `.tab-group` 的 **`:before` 背景层** 与 **`:after` 底边条** ⇒ 视觉即「组内落点区间高亮 / 底边条收缩」。
⇒ 达笔**没有独立的 preview box 元素**；拖拽本体是 `Z.deltaX` 驱动的 transform，不是预览框。

### 2.4 让位机制本体：`tn` Map（chunk 1178600–1180100，逐字）

```js
tn=p.useMemo(()=>{ if(!Z||!Z.active||Z.kind==="pinned") return null;
 const k=new Map;
 if(Z.kind==="tab"){
  const I=Z.tabs.findIndex(ie=>ie.id===Z.id); if(I<0)return null;
  const F=Z.tabs[I].width+nT, G=en.targetIndex;          // nT=2, jne=4, rT=8, Hne=40 (chunk 1140373)
  for(let ie=0;ie<Z.tabs.length;ie+=1){ const he=Z.tabs[ie].id;
    ie===I ? k.set(`t${he}`,Z.deltaX)
           : I<ie&&ie<=G ? k.set(`t${he}`,-F)
           : G<=ie&&ie<I && k.set(`t${he}`,F) }
  for(const ie of Z.top.filter(he=>he.kind==="group")){
   const he=Z.tabs.filter(Ce=>Ce.groupId===ie.id);
   if(ie.id===wn&&Z.tabs[I].left<ie.left) k.set(`g${ie.id}`,-F);
   else if(ie.id!==wn&&he.some(Ce=>Ce.id===Z.id)){ const Ce=he.filter(He=>He.id!==Z.id);
     if(Ce.length){ const He=Math.min(...Ce.map(Me=>Me.left+(k.get(`t${Me.id}`)??0))); k.set(`c${ie.id}`,He-he[0].left) } }
   else if(ie.id!==wn&&he.length&&he.every(Ce=>Ce.id!==Z.id)){ const Ce=k.get(`t${he[0].id}`)??0;
     if(Ce&&he.every(He=>(k.get(`t${He.id}`)??0)===Ce)) k.set(`g${ie.id}`,Ce) }
   else if(ie.id!==wn&&!he.length){ const Ce=Z.tabs[I]; if(T&&wn===Ce.groupId)continue;
     const He=ie.left+ie.width/2;
     ie.left<Ce.left&&Ce.left+Z.deltaX<He ? k.set(`g${ie.id}`,F) : ie.left>Ce.left&&Ce.left+Ce.width+Z.deltaX>He && k.set(`g${ie.id}`,-F) }
  }
 } else { // Z.kind==="group"
  const I=Z.top.findIndex(ie=>ie.kind==="group"&&ie.id===Z.id); if(I<0)return null;
  const F=Z.top[I].width+nT, G=wm(Z.top,I,Z.deltaX);
  for(let ie=0;ie<Z.top.length;ie+=1){ const he=Z.top[ie], Ce=he.kind==="group"?`g${he.id}`:`t${he.id}`;
    ie===I ? k.set(Ce,Z.deltaX) : I<ie&&ie<=G ? k.set(Ce,-F) : G<=ie&&ie<I && k.set(Ce,F) }
 }
 return k},[Z,...]);
```

- **单标签让位 = 逐格 translate**：每个被挤开的标签平移 `±F`（`F = 被拖标签宽 + gap(2px)`），不是整体位移；被拖标签自身 = `Z.deltaX`。
- **整组让位 = 同一 `tn` Map 的 `g${groupId}` 键** → 整组容器 `transform: translateX(F)`（`F = 组宽 + 2px`）；组徽标另有 `c${groupId}` 位移；空组按指针相对组中心 `±F` 让位。
  ⇒ **整组让位与单标签让位是同一机制、同一 Map 的两档**，区别只在作用对象（组容器 vs 单标签）。
- 渲染端消费（chunk 1181553 起的 tab render `Kt`）：`he=((tn?.get('t'+k.id))??0)-ie`、`ie=tn.get('g'+k.groupId)`；
  style：`...G?{transform:translate(G.x px, G.y px)}:he||F?{transform:translate${T?"Y":"X"}(${he}px)}`；
  transition 串 `"background 0.15s, color 0.15s, transform 0.18s ease"`，且 `F||rn.current?"none"`（拖拽中禁用过渡）。

### 2.5 触发时机

- 拖拽态 `Z` 由 pointermove 驱动：chunk 1173860 起 `function dl(k){...}`（`dl` 出现点 1173839），每次 move 计算
  `G=(...)-F.pointerStartX+(...)`、`he=F.active||Math.abs(G)>=jne`（`jne=4` 阈值），然后
  `Ct({...F,deltaX:G,active:he})`（1174300–1174470）。
- `Ct` = `useCallback` 直接 `ue(k)`（setState）→ React 重渲染 → `tn` useMemo 重算 → 样式更新。
  ⇒ **每次 pointermove 都更新（无节流、无 rAF）**；`requestAnimationFrame` 只出现在 agent-panel inset 那条无关路径。
- 视觉平滑来自 CSS transition `transform 0.18s ease`（`.tab-group` / `.tab` 内联 transition）；拖拽中 `transition:none`
  （`ie?{transition:"none"}` / `F||rn.current?"none"`）。

### 2.6 预览只在拖拽中 / pinned 不参与

- `tn` 仅在 `Z && Z.active && Z.kind!=="pinned"` 时存在；`--group-preview-*` 的 `he`/`Ce` 计算只在 `Z.active && Z.kind==="tab"` 分支内。
- 无拖拽时 `he = G = 0`、`Ce = 0` ⇒ 变量恒为 `0px` / `0px`（与 CSS fallback 同值）⇒ **预览只存在于拖拽过程中**。
- `Z.kind==="pinned"` 时 `tn` 直接 `return null` ⇒ **pinned 不参与任何让位**（达笔 pinned 标签在 `Mn()` 构造时被单独分段，不进 `Z.tabs`）。
- 组徽标被拖（`Z.kind==="group"`）时：`wn = (en?.groupId)??null`，其中 `en = Z&&Z.active&&Z.kind==="tab"?gs(Z):null`
  ⇒ **`wn` 只在 tab 拖拽时来自 `gs()` 的落点组 id**；group render 里 `wn===k.group.id?" drag-target":""` 标出目标组。

### 2.7 落点 / 目标下标算法（算法口径参考）

- `function wm(e,t,n)` @1140396：`r=e[t]`；`s=r.left+n`；`i=r.left+r.width+n`；遍历找目标下标（**指针中点法**）。
- `function gs(k)` @1174700 起：算 `F=wm(k.tabs,I,k.deltaX)`、`G=被拖tab.groupId`、`ie=k.top.find(group)`、
  `he=k.draggedCenter+k.deltaX`；垂直态 `Ce = T&&ie!=null&&he>=ie.left-rT&&he<=ie.left+ie.width+rT` 时把 F 夹到组内成员区间；
  返回 `{beforeId, groupId, targetIndex}`。

---

## 三、三项裁定

### 3.1 语义裁定 —— `--group-preview-left/right` = **组内落点区间边界**，不是拖拽预览框

- 铁证：达笔**不存在独立的 preview box 元素**；`--group-preview-*` 只被 `.tab-group:before/:after` 读取，
  用途是**裁切组容器的背景层与底边条**（横排 = 左右 inset；竖排 = 上/下 inset）。
- 拖拽本体 = `Z.deltaX` 驱动的 transform（`translate` 跟随指针），不是「半透明预览框」。
- ⇒ **修正前链「整组预览的让位边界」的模糊说法**：它不是「预览框的边界」，而是「**组内目标区间的裁切区间**」，视觉等价于「组内落点区间高亮」。
- ecclaw 现状：`src/views/Workbench.tsx` 的 `renderItems`(:1616) **扁平渲染** chip 与 tab，**没有分组包裹元素**
  ⇒ 达笔那套 `:before/:after` 裁切在 ecclaw 里**没有落点容器**。
  ⇒ **裁定**：Stage 2 **不追求 1:1 DOM 对齐**，做**等价但简化**口径（见 §6）。

### 3.2 算法裁定 —— **逐格 translate**，不是整体位移；整组让位与单标签让位同机制两档

| 维度 | 达笔口径 | ecclaw 落点 |
| --- | --- | --- |
| 单标签让位 | 每个被挤开的标签**逐个**平移 `±(被拖标签宽 + gap)`；被拖标签自身 = `deltaX` | 逐元素 translate，量级 = 被拖标签宽 + gap |
| 整组让位 | 整组容器平移 `±(组宽 + gap)`；徽标另有 `c` 位移；空组按指针相对组中心 `±F` | 同上，量级 = 组宽 + gap |
| 插入锚点 | **中点法**（指针落在标签左半 → 插到它前面；右半 → 插到它后面），实现见 `wm()` / `gs()` | ecclaw 现有 `resolveOrderDrop` 已是中点法 ⇒ **直接复用，不新写** |
| 位移来源 | 单一 `tn` Map：`t{id}`（标签）/ `g{id}`（组）/ `c{id}`（徽标） | 同构 Map，纯函数输出 |

### 3.3 通道适用性裁定 —— 三条通道各归哪一档

| ecclaw 通道 | 现有入口 | 达笔对应分支 | 让位档位 |
| --- | --- | --- | --- |
| **通道三**：多成员组的**成员标签**被拖 | `onTabPointerDown`(:1453) → `dragRef` → `onDragPointerMove`(:1478) → `onDragPointerUp`(:1497) | `Z.kind==="tab"` 分支 | **单标签逐格让位**（最贴近） |
| **通道四·徽标**：组徽标被拖 | `onGroupChipPointerDown`(:1405) → `startGroupDrag`(:1401) → `onGroupDragPointerMove`(:1413) → `onGroupDragPointerUp`(:1424 → `moveGroupTo`) | `Z.kind==="group"` 分支 | **整组让位** |
| **通道四·成员**：单成员组的成员被拖 = 拖整组 | `onTabPointerDown` 内 `singleMemberGroupId(...)` 命中 → `startGroupDrag(e, gid)` 并 return（**只设 `groupDragRef`，不设 `dragRef`**） | `Z.kind==="group"` 分支 | **整组让位** |

附加裁定：
- **pinned 不参与让位**（达笔 `Z.kind==="pinned"` ⇒ `tn=null`）。
- **让位只在拖拽过程中存在**，松手即复位（位移量归零 / 元素回原位）。
- 通道四·成员在 ecclaw 里走的是 `groupDragRef`，**与通道三的 `dragRef` 互斥**（phase151 已定）⇒ 让位计算必须按通道分流，不能共用一条路径的位移语义。

---

## 四、ecclaw 现状复核（`src/views/Workbench.tsx` / `src/styles.css` / `src/lib/tab-groups.ts`）

| 项 | 实测 | 判定 |
| --- | --- | --- |
| `grep group-preview src/` | **0 命中** | 无 CSS 变量管道 |
| 让位位移机制 | `Workbench.tsx` 4500 行内**无任何 translate / 位移计算**；`.wb-tab` / `.wb-group-chip` 无 transform/transition | **零让位预览**，需新增 |
| 拖拽态现有样式 | `.wb-tab.dragging{opacity:.5}`(:865)、`.wb-group-chip.drop-target{outline:2px solid currentColor;outline-offset:-1px}`(:864)、`.wb-tab.in-group{box-shadow:inset 0 -2px 0 var(--wb-group-color,transparent)}`(:862) | 只有透明度/描边，**无位移、无过渡** |
| 布局基座 | `.wb-tabs{display:flex;gap:2px;…}`(:759)、`.wb-tab{max-width:220px;min-width:90px;…}`(:769) | 与达笔 `gap:2px` 同源 ⇒ 位移量 = 元素宽 + 2px 可对齐 |
| 分组 DOM | `renderItems`(:1616) **扁平渲染** chip + tab，group 仅表现为「chip + in-group class 的连续段」 | **无分组容器** ⇒ 达笔 `:before/:after` 裁切口径不可 1:1 移植 |
| refs/state | `dragRef`(:380) / `dragSuppressRef`(:381) / `groupDragRef`(:384) / `tabDrag`(:379) / `groupDrag`(:383) | 通道分流点已具备 |
| 落点提交 | `collectGroupSlots`(:1325) → `resolveGroupSlotDrop` → `moveGroupInOrder` → `api.host.reorderTabs(next)` | **契约不变** |
| `src/lib/tab-groups.ts` | 664 行 / 26,132 B（LF、无 BOM）。导出：`GROUP_COLORS,GroupColor,TabGroup,GroupableTab,GroupAssignment,TabSegment,groupLabel,isGroupColor,createGroup,buildSegments,groupMembers,assignTab,unassignTab,pruneEmptyGroups,pruneAssignment,DropRect,GroupDropZone,GroupDropResult,rectHit,unionRects,resolveGroupDrop,OrderRect,resolveOrderDrop,moveTabInOrder,reorderWithinBucket,moveGroupInOrder,GroupEntry,PersistedGroupState,GroupKeyedTab,tabGroupKey,serializeGroupState,parseGroupState,groupEntryId,restoreGroupAssignment,mergeGroupState,GroupSlotRect,resolveGroupSlotDrop,PersistedTabOrder,serializeTabOrder,parseTabOrder,restoreTabOrder,tabOrderSignature,groupStateSignature,singleMemberGroupId` | 有「落点判定 + 序重排」+ 矩形工具，**无「让位位移量」纯函数** ⇒ 需新写 |
| `tools/suites/phase95-e2e.cjs` | 2517 行；C3 段 :2345 起约 20 条断言，用 `p143Drag(from, to, async () => {...})` **在拖拽进行中**读 className 判通道 | C2 断言**并入此文件**，沿用 `p143Drag` 回调内读样式模式；**不新建套件** |

---

## 五、三通道语义差异表（实现时按此判读，勿踩错通道）

| 判读点 | 通道三（多成员组成员标签拖拽） | 通道四·徽标（拖组徽标） | 通道四·成员（单成员组拖成员） |
| --- | --- | --- | --- |
| ecclaw ref | `dragRef` | `groupDragRef` | `groupDragRef`（`startGroupDrag` 分流） |
| 达笔 `Z.kind` | `"tab"` | `"group"` | `"group"` |
| 被拖主体 | 单个标签 | 整个组容器 | 整个组容器 |
| 让位量级 | `被拖标签宽 + 2` | `组宽 + 2` | `组宽 + 2` |
| 位移作用对象 | 同级标签逐个 translate | 组容器 translate（组内成员不动） | 组容器 translate（组内成员不动） |
| 落点判定 | `resolveOrderDrop`（中点法） | `resolveGroupSlotDrop` / `resolveOrderDrop`（组槽位） | 同徽标通道 |
| pinned 参与 | 否 | 否 | 否 |
| 拖拽结束 | 位移清零 | 位移清零 | 位移清零 |

---

## 六、Stage 2 的确切范围与写集（本环裁定，Stage 2 照此实施）

### 6.1 纯函数（`src/lib/tab-groups.ts`，新增 1~2 个）

```ts
// 建议签名（与既有族风格一致）
export interface GiveWayItem {
  id: string;
  left: number;
  width: number;
  groupId?: string | null;
}
export interface GiveWayPlan {
  /** 单标签位移量：id -> translateX(px) */
  tabOffsets: Map<string, number>;
  /** 整组位移量：groupId -> translateX(px) */
  groupOffsets: Map<string, number>;
}
export function computeGiveWayOffsets(
  items: GiveWayItem[],
  draggedId: string,
  targetIndex: number,
  gap: number,
): GiveWayPlan;
```

- 只做**纯计算**，不做 DOM 测量（DOM 测量留在 `Workbench.tsx`）。
- 位移量级口径：单标签 = `dragged.width + gap`；整组 = `group.width + gap`。
- 插入锚点**复用**既有 `resolveOrderDrop`（中点法），不新写第二套。

### 6.2 渲染侧（`src/views/Workbench.tsx`）

- 在既有 `onDragPointerMove`(:1478) / `onGroupDragPointerMove`(:1413) 的 pointermove 分支内，额外计算让位 plan，
  存为 state（如 `giveWay`），驱动渲染侧 `transform: translateX(Npx)`。
- 拖拽中 `transition:none`（对齐达笔 `ie?{transition:"none"}`）；非拖拽态不加 transition 或按需加 `transform .18s ease`。
- **通道分流**：通道三走 `dragRef`（单标签档）；通道四两条走 `groupDragRef`（整组档）⇒ 两条路径各自计算，互不串味。
- 落点判定与提交路径**完全不动**（`reorderTab` / `addTabToGroup` / `removeTabFromGroup` / `moveGroupTo` / `moveGroupInOrder` 保持原样）。

### 6.3 写集（Stage 2 唯一允许改动）

| 文件 | 改动性质 |
| --- | --- |
| `src/lib/tab-groups.ts` | 新增让位纯函数 + 类型 |
| `src/views/Workbench.tsx` | 新增让位 state / pointermove 计算 / 渲染 transform |
| `src/styles.css` | 新增位移 + transition 样式（`transform` + `transition: transform .18s ease`），复用现有 `--wb-*` 变量体系，**零裸 hex** |
| `tools/suites/phase95-e2e.cjs` | 并入 C2 断言（**不新建套件文件**） |

### 6.4 `electron/` 与 L1 结论

- **`electron/` 不涉及** ⇒ IPC 契约不变（`reorderTabs` 等签名不动）⇒ **不跑全量 L1**。
- 沿用当前基线：**run183 = 3076 PASS / 0 FAIL / 3 SKIP（107 套）**（见 `docs/relay/stage-1-inventory.md` 与项目记忆）。
- 硬门槛：**若 Stage 2 实现中被迫改动 `electron/`（哪怕只是常量）⇒ 必须改跑 run184 全量并逐套对拍**，
  且需在 Stage 2 报告里写明改了哪个 `electron/` 文件、为何不能只跑相关套件。
- 仅需跑：相关套件（`phase95-e2e.cjs` 及其同族）+ 与 `Workbench.tsx` 相关的既有套件。

---

## 七、风险与坑（Stage 2 必读）

1. **别把 `--group-preview-*` 当预览框**：达笔没有 preview box；它是组容器 `:before/:after` 的裁切 inset。ecclaw 无分组容器 ⇒ 别去造「预览框元素」，走 §3.1 的等价简化口径。
2. **别做整体位移**：单标签让位是**逐格**平移（每个被挤开的标签各移一次），不是整段一起移。
3. **位移量含 gap**：达笔 `F = 元素宽 + nT(2)`，漏掉 2px 会与达笔差 2px。
4. **通道四·成员与通道三是两条 ref**：单成员组拖成员走 `groupDragRef`（整组档），别误接到单标签档。
5. **pinned 排除**：pinned 标签既不参与让位计算，也不应被当让位对象。
6. **拖拽结束必须复位**：让位位移在 pointerup 后归零；否则松手后标签错位。
7. **transition 与拖拽态**：达笔拖拽中 `transition:none`，靠 `transform .18s ease` 在拖拽中段产生「平滑让位」；ecclaw 若照抄 `transition:none` 会失去平滑感，需按 §6.2 明确取舍。
8. **DOM 测量时机**：`left`/`width` 必须在 pointermove 时读当前 rect（布局已被前一次 translate 影响），否则量级会漂；建议缓存「未位移基准 rect」并与当前 delta 叠加。
9. **别改契约**：让位纯在渲染层，不得新增 IPC、不得改 `reorderTabs` 签名 ⇒ 否则触发 run184 全量。
10. **断言别落新建文件**：并入 `tools/suites/phase95-e2e.cjs` 的 C2 段，沿用 `p143Drag` 回调内读 `getComputedStyle(el).transform` 的模式。
11. **`transform` 读值口径**：浏览器 `getComputedStyle(el).transform` 返回 `matrix(...)`，断言须解析矩阵的 tx（或读 inline style 字符串），别直接等号比 `translateX(...)`。

---

## 八、本环门禁证据

### 8.1 门禁（实际执行，真实输出）

```
$ pnpm typecheck
$ tsc -p tsconfig.node.json --noEmit && tsc -p tsconfig.web.json --noEmit
TYPECHECK_RC=0
```

```
$ pnpm build
✓ 57 modules transformed.
out/renderer/index.html                          0.63 kB
out/renderer/assets/brand-icon-DIbvf8v_.png   24.33 kB
out/renderer/assets/index-Bl4M_Yl1.css          94.86 kB
out/renderer/assets/index-CAyiUlC8.js       1,439.33 kB
✓ built in 179ms
BUILD_RC=0
```

- 日志：`C:\Temp\ecclaw-verify\stage1-c2-typecheck.log`、`C:\Temp\ecclaw-verify\stage1-c2-build.log`（仓库外）。

### 8.2 写集自检

- 本环**产品码零改动**。
- 仓库内唯一新增/修改文件：`docs/relay/stage-1-c2-inventory.md`（本文件）。
- 未触碰：`src/**`、`electron/**`、`tools/**`、`README.md`、`task.md`、`docs/relay.json`、`docs/relay/p-*.json`。
- 未执行：`git add` / `git commit` / `git add -A` / `push` / `tag` / `stash` / `checkout` / `reset` / `clean` / 任何删除。
- 未跑：真站套件 phase3s / phase3q；全量 L1（本阶段沿用 run183 基线）。
- 中间产物全部落 `C:\Temp\ecclaw-verify\`（仓库外）。

### 8.3 编码自检

- 本文件：**UTF-8 无 BOM**（首字节非 `0xEF`）+ **纯 LF**（全文无 `0x0D`）。
