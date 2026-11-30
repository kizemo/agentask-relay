# Stage 4 · 浏览器线候选探针与实施 —— 垂直标签栏（第一百四十一阶段）

- 会话：`f69c0d69-e1ba-4ff9-b67f-32ee8b127750`（relay-04of06-browser-line-probe）
- 阶段号：**第一百四十一阶段**（承接 stage 3 = 第一百四十阶段）
- 性质：**探针 + 实施**（产品代码有改动，`src/views/Workbench.tsx` + `src/styles.css`）
- 门禁：`pnpm typecheck` 退出 0 / `pnpm build` 退出 0 / `phase95-e2e` **288 PASS / 0 FAIL / 1 SKIP**

---

## 1. 候选池判读（先按候选池逐条证伪，再选题）

候选池来源：记忆 `dabi_browser_line_reference.md`（达笔浏览器线对齐台账）。

| 候选 | 裁决 | 依据 |
| --- | --- | --- |
| 达笔 `other` 根右键 / 新建语义 | **证伪** | 只有存储层语义，无 UI 可仿；沿用 phase118 结论（`other` 无宿主、无界面） |
| 清理数据「已保存的密码」项 | **证伪** | ecclaw 无密码管理器 → 按「有后端才给真控件」铁律不给假开关 |
| `browser-passwords-*.js` 密码页 | **证伪（红线）** | 明文密码存储，安全红线，不做 |
| 达笔 `browser-downloads-*.js` 下载内容页 | **证伪（已过期）** | phase122 已做 |
| 达笔 `browser-history-*.js` 历史记录页 | **证伪（已过期）** | phase121 已做 |
| **标签分组（browser-group-panel）** | **保留到后续阶段** | 涉及分组数据模型 + 颜色 + 折叠 + 关闭整组恢复，范围大于垂直标签栏 |
| **垂直标签栏（tabPosition）** | **本轮实施** | 范围可控（1 个偏好键 + 布局 + 收起 + 宽度）；默认 horizontal 不破坏既有布局与断言 |

**选题**：垂直标签栏（对齐达笔 `browserTabPosition`）。

---

## 2. 达笔侧铁证（asar 快照渲染层 chunk 原文片段）

探针方式：`node -e` / `C:\Temp\ecclaw-verify\scan-*.cjs` 把 chunk 读成纯文本做 token 扫描，**不起 dabi 进程**。

### 2.1 `browser-ctx-menu-CJWIQ-ow.js`（右键菜单 chunk）

末尾动作位（原文）：

```js
t.jsx("div",{className:"group-sep"}),
t.jsx("button",{className:"ctx-item",onClick:()=>s("toggle-tab-position"),
  children:o.tabPosition==="vertical"?"水平显示标签页":"垂直显示标签页"})
```

→ 动作 id = `toggle-tab-position`；文案随 `tabPosition` 二选一。

同文件另有「关闭右侧」文案随位置变（原文）：

```js
onClick:()=>s("close-right"),
children:o.tabPosition==="vertical"?"关闭下方标签页":"关闭右侧标签页"
```

### 2.2 `browser-popover-De8vLMx_.js`（浏览器菜单）

```js
m("set-tab-position",{position: t.tabPosition==="vertical"?"horizontal":"vertical"})
```

→ 浏览器菜单里也有同一入口（动作 id `set-tab-position`）。

### 2.3 `mermaid-GHXKKRXX-BVo0TXde.js`（工作台主 chunk，1200790 字符）

垂直态判据（原文）：

```js
T = !v && t?.browserTabPosition === "vertical"
```

（`!v` = 仅 user 变体生效，与达笔其它偏好同口径）

动作落盘（原文）：

```js
await window.dabiai.preferences.set("browserTabPosition", i.position)
window.dabiai.preferences.set("browserVerticalTabsCollapsed", !R)
window.dabiai.preferences.set("browserVerticalTabsWidth", bd(m))
```

CSS 类名与 ARIA（原文 token 集合）：

- 类：`vertical-tabs` / `vertical-tabs-layout` / `vertical-tabs-collapsed` / `vertical-tabs-sizing`
- 变量：`--vertical-tabs-width`
- 收起按钮：`.vertical-collapse`（aria-label = 展开标签栏 / 收起标签栏，带 `aria-expanded`）
- 固定标签页分段：`.vertical-pinned-viewport`（`role=tablist` `aria-label="固定标签页"` `aria-orientation=vertical`）+ `.vertical-pinned-tabs`
- 宽度分隔条：`.vertical-tabs-resizer`（`role=separator` `aria-label="调整标签栏宽度"` `aria-valuemin=160` `aria-valuemax=400` `aria-valuenow=<width>`）

---

## 3. ecclaw 现状核对（实施前）

- 工作台标签条在 `src/views/Workbench.tsx`，根容器 `data-testid="wb"`，标签条 `data-testid="wb-tabs"`，
  浏览器菜单 `data-testid="wb-menu"`，标签页右键菜单 `data-testid="wb-tab-ctx"`（phase120 已落地）。
- 设置落盘走 `window.ecclaw.settings.set`（顶层扁平键），phase77 起的新键必须是**顶层扁平**。
- 浏览器视图用 `.shell.wb-mode` 栅格（`48px 0 1fr`）——**工作台自身左边界不一定是视口 0**，
  这一点决定了本阶段断言必须相对 `.wb` 容器测量（见 §6 口径坑）。

---

## 4. 实施内容（对照达笔逐条对齐）

### 4.1 偏好键（3 个，顶层扁平）

| 键 | 取值 | 达笔对应 |
| --- | --- | --- |
| `browserTabPosition` | `horizontal`（缺省） / `vertical` | `browserTabPosition` |
| `browserVerticalTabsCollapsed` | `true` / `false`（缺省 false） | `browserVerticalTabsCollapsed` |
| `browserVerticalTabsWidth` | 160 ~ 400（缺省 220） | `browserVerticalTabsWidth` |

脏值回落：位置只认 `'vertical'`；折叠只认 `true`；宽度夹紧到 160~400。

### 4.2 UI 与行为

- 根容器：垂直态加类 `wb wb-vertical`（折叠再加 `wb-vert-collapsed`）+ `data-tab-position` +
  内联 CSS 变量 `--wb-vert-w`（折叠时 44px，否则当前宽度）。
- 标签条：垂直态加类 `wb-tabs-vertical`（脱离文档流贴左侧整列，列方向排列）。
- 收起/展开按钮：`.wb-vert-collapse`（`data-testid="wb-vert-collapse"`，aria-label 随状态在
  「收起标签栏」/「展开标签栏」间切换，带 `aria-expanded`）。
- 宽度分隔条：`.wb-vert-resizer`（`role=separator`、`aria-label="调整标签栏宽度"`、
  `aria-valuemin=160` / `aria-valuemax=400` / `aria-valuenow=<width>`；pointer 拖动 160~400，pointerup 落盘）。
- 浏览器菜单项：`data-testid="wb-menu-tab-position"`，文案随状态「垂直显示标签页」/「水平显示标签页」。
- 标签页右键菜单项：`data-testid="wb-tab-ctx-tab-position"`，**两个分支都出现**
  （标签页分支与标签条空白处分支），与达笔 `browser-ctx-menu` 末尾无条件项一致。
- 标签页右键菜单「关闭右侧标签页」文案随状态切为「关闭下方标签页」（对齐达笔 `close-right`）。

### 4.3 样式（`src/styles.css` 新增区块「第一百四十一阶段：垂直标签栏」）

- `.wb.wb-vertical > .wb-tabs`：绝对定位贴左侧整列，`width: var(--wb-vert-w, 220px)`，列方向，右侧描边。
- `.wb.wb-vertical > .wb-bar`：`padding-left: calc(var(--wb-vert-w) + 8px)`。
- `.wb.wb-vertical > .wb-page`：`margin-left: var(--wb-vert-w)`。
- 折叠态隐藏标签本体与新建按钮，只留一枚展开按钮。

---

## 5. 与达笔的有意偏差（明确记录）

1. **未做垂直态「固定标签页」单独分段**（达笔 `.vertical-pinned-viewport` / `.vertical-pinned-tabs`）——
   ecclaw 沿用单一 tabs 数组的顺序渲染（phase110 标签条顺序稳定化口径），固定标签页只是标签上的角标（phase120），
   不单独分出一段纵向视口。若后续做「标签分组」阶段，可一并引入 pinned 分段。
2. **宽度分隔条用 pointer 事件自绘**，未复用原生 `role=separator` 键盘调节；aria 值齐（160/400/now）。
3. **缺省宽度取 220**（达笔运行时宽度由用户拖动决定，无硬编码缺省可抄）；范围 160~400 与达笔一致。

---

## 6. 口径坑（留给下一环）

- **位置断言必须相对 `.wb` 容器，不能拿视口 0 当基准**：`.shell.wb-mode` 栅格是 `48px 0 1fr`，
  工作台左边界在视口 x=48 → 绝对坐标断言 `left === 0` 必假红（本轮已踩，改成 `sr.left - wbRect.left`）。
- **标签页右键菜单动作位数量随阶段增长**：新增 `toggle-tab-position` 后，右键菜单从 7 项变 8 项、
  标签条空白处菜单从 2 项变 3 项 → 旧的逐字断言必须更新（只改断言，不回退产品）。
- **前置用例可能把真实标签用光**：`wb-tab-[0-9]+` 找不到任何元素时右键菜单根本不会弹出
  （本轮踩过一次）→ 右键类断言前先 `ensureTabs(1)`。

---

## 7. 验证

```
pnpm typecheck        → 退出 0（两套 tsconfig 0 错）
pnpm build            → 退出 0
node tools/run-gui-suites.cjs phase95-e2e → PASS=288 FAIL=0 SKIP=1
```

新增断言（并入 `tools/suites/phase95-e2e.cjs` ⑫ 段，共 17 条，无新建套件文件）：

- 显式 horizontal → 重挂载后 `data-tab-position=horizontal`、标签条 `flex-direction=row`；
- 浏览器菜单出现「垂直显示标签页」→ 点击后 `settings.browserTabPosition === 'vertical'`、
  工作台 vertical、标签条 `flex-direction=column`、标签条相对左边界 0 且宽度 < 400、
  `.wb-page` 让出等宽左边距、收起按钮 aria-label、resizer aria-label/valuemin/valuemax；
- 收起 → `browserVerticalTabsCollapsed === true` 且按钮文案变「展开标签栏」；展开 → false；
- 垂直态标签页右键菜单出现「水平显示标签页」→ 点击后 settings 回 horizontal、标签条恢复 row；
- 收尾还原原值。

同时更新两处随功能增长的旧断言（phase120 段）：右键菜单 7 → 8 项、空白处菜单 2 → 3 项，
末项用 `/^(垂直|水平)显示标签页$/` 判（不锁死方向文案）。

---

## 8. 下一环（Stage 5）

全量 L1 对拍：起 `ECCLAW_SANDBOX=1 node tools/run-gui-suites.cjs`，跑前确认 8897/8898 mock 在监听、
无同名 runner；与 Stage 1 基线 run179 = 2976 PASS / 4 FAIL / 3 SKIP 逐套差分。
