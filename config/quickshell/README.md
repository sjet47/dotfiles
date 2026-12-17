# Quickshell 桌面组件

整个桌面只跑**一个** quickshell 实例（`qs`，不带 `-c`）。

| 文件 | 内容 | IPC target |
| --- | --- | --- |
| `shell.qml` | 入口。共用的聚焦显示器播种放在这里 | — |
| `osd/Osd.qml` | 音量 / 亮度 / 麦克风 OSD | `osd` |
| `osd/Notifications.qml` | 通知守护（替代 mako） | `notif` |
| `osd/Power.qml` | 电源菜单（替代 wlogout） | `power` |
| `screensaver/Screensaver.qml` | matrix 雨屏保（仅手动开启） | `saver` |
| `screensaver/MatrixRain.qml` | 雨的画面本体，不管什么时候该出现 | — |
| `calibrate/Calibrate.qml` | 拖十字校准多屏坐标，几何计算在同目录 `align.js` | `calib` |
| `local/Local.qml` | 本机配置（不入库，模板 `local/Local.example.qml`）：通知钉在哪块屏、校准以哪块屏为基准 | — |

`osd/` 放的是转瞬即逝的屏上覆盖层。`screensaver/` 是常驻但平时零成本的组件——不下雨时
整棵对象树都不存在（`LazyLoader`）。将来做真·常驻组件（比如 waybar 的替代）再另开目录。

放在 `~/.config/quickshell/shell.qml` 就是 quickshell 的 "default" 配置 —— 此时**子目录不会再被
当成独立配置**，但那只影响"配置发现"，不影响 QML 自己的目录导入：`shell.qml` 里一句
`import "osd"` 就能把里面的组件按文件名当类型用，`required property` 照常传。

## 本机配置

机器相关的值(通知钉在哪块屏、校准的基准屏)不写死在 QML 里,放 `local/Local.qml`,和 hypr 的
`local/init.lua` 一个思路:除模板 `local/Local.example.qml` 外整个目录 gitignore。入口用
`Loader` 按路径加载而不是 `import "local"` —— import 缺文件会让整个 shell 起不来,Loader
只报一条 warning、`item` 为 null,各项回落到默认值。热重载只盯 import 链,Loader 加载的文件
不在其中,所以 shell.qml 里另有一个 `FileView` 盯着它,改了就 `Quickshell.reload`。

## 对外接口

```bash
qs ipc call osd brightness <0-100>   # 亮度 OSD,由 hypr/scripts/brightness.sh 调用
qs ipc call notif dndToggle          # 切免打扰,返回 on/off
qs ipc call notif dndStatus
qs ipc call notif history            # 历史 JSON
qs ipc call notif invoke             # 触发最新一条的 default action(对应 makoctl invoke)
qs ipc call notif dismissAll         # 清空(对应 makoctl dismiss --all)
qs ipc call power toggle             # 电源菜单,绑在 SUPER + ALT + M
qs ipc call power open / hide
qs ipc call saver preview            # 下雨,绑在 SUPER + ALT + S
qs ipc call saver dismiss            # 收起
qs ipc call calib begin              # 校准多屏坐标,绑在 SUPER + ALT + D
qs ipc call calib cancel             # 放弃
qs ipc call calib state              # 待应用的坐标 JSON
qs ipc call calib drag DP-2 10 0     # 等价于鼠标把 DP-2 的十字右拖 10
```

waybar 的 `custom/notifications` 模块经 `waybar/scripts/notifications.sh` 调用后三个。

音量和麦克风不需要接口：直接监听 PipeWire。音量听 `defaultAudioSink` 的 volume/muted，
任何途径改音量都会弹；麦克风听 `defaultAudioSource` 的 **muted 而已** —— 音量变化可能来自
应用自动增益之类的后台行为，跟着弹会很吵，而 `XF86AudioMicMute` 绑的本来就是 set-mute。

亮度没有便宜的读取方式（DDC 的 `getvcp` 一次 ~200ms），所以由 `brightness.sh` 维护缓存后推过来。

## 多屏坐标校准

每块屏画一个贯穿全屏的十字，相邻两屏共用一条同色线；把线拖到跨屏连成一条直线，逻辑坐标就和
物理摆放对上了。确认后由 `hypr/scripts/monitor-position.py` 立即生效并写回 `hypr/local/init.lua`。

- **线和屏幕反向移动**：线往下拖 10，屏幕的 y 减 10。
- **可拖方向由当前坐标现算**：左右相邻只能上下拖，上下相邻只能左右拖，夹角里二选一。挪开后
  另一侧不再相邻，自然只剩一个方向；挪回夹角又恢复。不允许拖出重叠，也不允许拖到整体断开。
- **基准屏**（`Local.qml` 的 `anchorMonitor`）的十字用来选对齐点。像素密度不同的两块屏只能对准
  一个点，离它越远偏差越大；某块屏被邻屏挡住、拖不到位时，也可以换个对齐点。
- **应用前整体平移回原点**：对齐是相对的，外框左上角最后总落在 (0, 0)，所以基准屏的坐标也会变。

## 电源菜单

5 个动作：锁屏 / 注销 / 挂起 / 重启 / 关机，字母快捷键 `l e u r s` 沿用 wlogout 默认，
方向键 + Enter 也可以，Esc 取消。相对 wlogout 的默认布局改了两处：

- **去掉 Hibernate**。本机有 64G swap 但没配 resume（`/sys/power/resume = 0:0`，
  内核参数里也没有 `resume=`），按下去会写盘关机却无法恢复，等于丢会话。
  以后要恢复这个按钮，得先在 refind 里补 `resume=` 再验证。
- **Logout 用 `hyprctl dispatch exit`**，不是 wlogout 默认的 `loginctl terminate-user`。
  会话由 `start-hyprland` 拉起、不归 uwsm 管（`wayland-wm@hyprland.service` 是 inactive），
  让合成器自己退出比杀掉整个 user 干净。

Lock 保持 `loginctl lock-session`：走标准会话锁语义，由 hypridle 的 `lock_cmd` 拉起 hyprlock。

## 屏保

铺满每块屏的 matrix 雨，**只能手动开启**（`SUPER + ALT + S`），不随空闲自动触发。**纯装饰**：
不做认证、不替代锁屏，任意输入即退。

开着不管时的时间轴横跨两份配置，`hypr/hypridle.conf` 改了这边也要跟着改：

| 时刻 | 事件 | 配置在哪 |
| --- | --- | --- |
| 900s | 停画并收起，整棵对象树卸掉 | `Screensaver.stopTimeout` |
| 900s | `dpms off` | hypridle |
| 1800s | `loginctl lock-session` → hyprlock | hypridle |

停画和关屏对齐在 900s：hypridle 900s 直接关屏，再往黑屏上渲染纯属白烧 GPU，跟着一起收工。收工时顺带清掉 `forced`，否则唤醒屏幕的那次输入会让雨重新冒出来。

### 雨怎么画的

**整屏一个 `ShaderEffect`**（`matrix.frag`）。每个像素自己算落在哪个格子、那一格该多亮、
显示哪个字形；每列的速度 / 亮尾长度 / 明暗 / 相位由**列号 hash 出来**，不从 CPU 传任何
per-column 数据，CPU 每帧只更新一个 `time`。字形来自一张运行时生成的图集——半角片假名加数字排成一横条，`ShaderEffectSource` 烤成纹理，
再由 shader 以 nearest 放大成像素块（见坑 25）。

两条设计上的要点：

- **字符是钉在网格上不动的，动的只有亮度。** 这是 matrix 雨的本质，也是最容易做反的地方。
  直觉写法是"一条字符流整体向下平移"，但那样拖尾里的字符会跟着一起走，看着是一整块在滑动；
  对照 cmatrix——格子里的字符不动，是**亮点逐个把它们点亮、再让它们暗下去**。
- **相邻两列可以一起下雨，但亮尾要在垂直方向错开**（`headGap`）——并排没问题，一个在上
  一个在下就不难看。实现上有三个点，每一个都是踩出来的：
  - **判断锚在"这一趟开始的那一刻"，不是"此刻"。** 用此刻的话决定会在半途翻转：一列正
    下到一半、邻居一冲突它当场消失，冲突过去又当场出现在半屏中间——表现就是"闪一下就
    没了"和"凭空急速下滑"。锚住之后整趟共用一个决定。
  - **必须预判整趟，而不是只看开跑那一刻。** 两列速度不同，下落途中相对位置一路漂移；
    一趟好几秒、速度差能有十几格/秒，开跑时错开二十格的两条雨半途照样追平。所以沿整趟
    采样若干时刻，任何一刻会撞上就整趟不出。
  - 判断用邻居的**名义**位置（不管邻居自己是否也在让位），所以是纯函数、不会递归。
    代价是偶尔保守：邻居其实因为它自己的邻居没下雨，这一列也白让了一趟。
- **`overlapBelow` 是密度旋钮。** 尾梢暗到一定程度后压在一起根本看不出来，放它过去能换回
  成倍的密度。4K 横屏实测（"亮部"指绿色分量 >110 的那截）：

  | `overlapBelow` | 有雨的列 | 任意重叠 | **亮部**重叠 |
  | --- | --- | --- | --- |
  | 0（整条都不许重叠） | 11% | 0 | 0 |
  | **0.35**（当前） | **24%** | 6 对 | **0 对** |
  | 0.55 | 31% | 38 对 | 26 对 |

  0.35 是甜点：密度翻倍而亮的部分一次都没撞上；再松就开始出现真正难看的并排了。
- **点亮是硬边，熄灭是渐变。** 磷光体被电子束扫到才亮，所以亮点前方不发光；余晖只在后面，
  按幂次衰减。（试过让亮点前方"预热"渐亮，不像 CRT，已否掉。）
- **一格的字符在一整趟雨里是固定的**，亮着时绝不变；等这趟走完、亮尾归零、格子早看不见了，
  下一趟才换新的。别图省事按固定频率闪——那样亮着的字符会当着眼前变掉。种子取
  `hash(格子, 第几趟)`，"第几趟"是 `floor(t / cycle)`，天然满足这个约束。

改完 `matrix.frag` **必须重新编译**，QML 加载的是 `.qsb` 不是 `.frag`：

```bash
/usr/lib/qt6/bin/qsb --qt6 -o matrix.frag.qsb matrix.frag
```

`.qsb` 是编译产物但**必须入库**：`~/.config` 是软链过去的，没有安装步骤，运行时得能直接读到；
也不该要求每台机器都装 `qt6-shadertools`。

### 调参

全部在 `MatrixRain.qml` 顶部，按用途分了组。**改这些只要存盘**——QML 热重载，
不需要重新编译 shader（只有改 `matrix.frag` 才要，见上）。

| 想调什么 | 改哪个 | 说明 |
| --- | --- | --- |
| **密度（空间）** | `cellW` / `cellH` | 格子间距，调小 = 更多行列 = 更密。**不影响性能**（shader 逐像素，与格子多少无关），也不再牵连字号 |
| **列避让** | `headGap` | 相邻列的亮尾至少错开几行。0 = 不管 |
| **避让松紧** | `overlapBelow` | 亮度低于它的尾梢允许和邻居重叠。**这是密度旋钮**，见下表 |
| **荧光** | `glow` / `glowRadius` | 字形周围洇出来的一圈柔光。`glow: 0` 关掉 |
| **扫描线** | `scanline` | 老显示器的横向条纹。0 关，0.15~0.3 比较像，再大就闪 |
| **密度（时间）** | `gapMin` / `gapMax` | 一趟雨走完后空几格再开下一趟。`0` = 一趟接一趟（当前值），调大则列上出现空窗，整屏更稀 |
| **字号** | `fontScale` | 字占格子的比例，常用 0.8~0.95。**想让字更大又不想变稀，调这个而不是 `cellH`** |
| **字体** | `fontFamily` | 必须覆盖半角片假名，见下 |
| **像素感** | `glyphPixels` | 字形烤进图集的高度。调小 = 像素块更大更颗粒。**必须整除 `cellH`** |
| **日文比重** | `digitWeight` | 数字整组重复几次。45 个假名配 3 组数字 ≈ 6:4，嫌日文多就调大 |
| **硬边** | `sharpen` | 字形 alpha 的二值化阈值，消抗锯齿灰边。设 `0` 关掉（矢量字体想要平滑时） |
| **速度** | `minSpeed` / `maxSpeed` | 单位是**格/秒**，不是像素/秒 |
| **亮尾长度** | `minLen` / `maxLen` | 单位是格 |
| **亮度** | `dimMin` / `dimMax` | 每条流的整体明暗，层次靠它 |
| **颜色** | `color` / `headColor` | 雨的颜色 / 亮点的颜色 |

几点提醒：

- **"密度"有三个方向**，别混。`cellW`/`cellH` 决定屏幕上塞多少行列；`gapMin`/`gapMax` 决定
  同一列多久来一趟；`avoidAdjacent` 则会挤掉一部分（相邻冲突时奇数列让位）。
  开着避让时实测每帧有雨的列在 31%~40% 之间浮动——**想让整屏更满就加大 `gap`**：
  偶数列的空窗期变长，奇数列才有更多机会补进去。
- `cellW` 只改列间距，**不改字号**——字号只由 `cellH`/`glyphPixels` 那条链决定，
  `cellW` 变大只是把同样大的字形放进更宽的格子里居中。用偶数，否则图集单元宽会被四舍五入。
- **`minLen`/`maxLen` 的跨度要大。** 等长会让所有尾巴末端连成一条整齐的横线，一眼假。
  速度、明暗同理——随机性的任何一维退化成定值，出来的就是一层一层的横纹而不是雨。
- **`dimMin` 别调低。** 太低整屏发灰，观感上的"密度不够"多半是亮度问题不是列数问题。
- **换字体前先确认它覆盖你用到的字符**，否则整屏豆腐块——而且 fontconfig 会悄悄 fallback，
  不报任何错：

  ```bash
  fc-list ':charset=ff71' family | grep -i <字体名>    # 有输出才行
  ```

  注意 `:charset=` 要作为**查询条件**放在 pattern 位置。写成 `fc-list "某字体" :charset=ff71`
  是把它当成了要输出的字段，那样永远有输出，等于没查——这里踩过。
- 当前用的 `Maple Mono NF CN` **其实不覆盖片假名**，假名会 fallback 到 Noto Sans Mono CJK，
  也就是数字是 Maple、假名是 Noto 混着。这是挑字形观感时选定的，不是漏网之鱼；
  想让整套统一就换 `Noto Sans Mono CJK SC`。
- 字符集用**半角**片假名 U+FF71..FF9D。半角区天然只有清音——浊音在半角里要靠组合符号
  ﾞﾟ 拼，所以不像全角区 U+30A1..30F6 那样一取一整段就把 ゾ ヅ ボ ジ 和小写假名全带进来，
  点又多又碎、整屏看着脏。
- 改了 `cellW`/`cellH` 的**比例**不用管字形拉伸，图集单元格会自动跟着算。但 `cellH` 必须是
  `glyphPixels` 的**整数倍**，见坑 25。

### 其他

- **停画计时用 `IdleMonitor`（ext-idle-notify-v1），和 hypridle 同一个协议**，不用自己数时间。
- **层级选 `Overlay` 是为了盖住 waybar**。waybar 是 Top 层的 layer surface，kitty + cmatrix
  那种普通 toplevel 窗口压根盖不住它。要反过来让 waybar 露在雨上面，把 `WlrLayershell.layer`
  改成 `WlrLayer.Bottom`。
- 另一个 kitty + cmatrix 给不了的好处：**layer surface 不参与 dwindle 平铺**，屏保弹出来
  也不会把布局搅乱（普通窗口会，见长期记忆 `hyprland-dwindle-silent-focus`）。
- **通知会浮在雨上面**（已实测）。同为 overlay 层时合成器按 surface 创建先后叠，而通知的
  surface 是收到通知那一刻才建的，永远比常驻的屏保晚。调 `shell.qml` 里的声明顺序没用。
- 排查屏保状态用 `qs ipc call saver state`：forced / stopIdle / loaded 肉眼看不出来。**自动化截图尤其要注意**——
  屏保会被任何输入收起，脚本跑到一半人动一下鼠标，拍到的就是桌面。

## 通知卡片的布局

照 macOS 横幅改的，三个槽 + 定高：

```
┌────────────────────────────────────────────┐
│ [应用图标]  标题（1 行）        [缩略图 或  │  高度跟内容
│  40x40     正文（最多 4 行）     竖排按钮]  │
└────────────────────────────────────────────┘
```

- **高度跟着内容长，不固定**，正文最多 4 行、下限 64。这是对着 macOS 实机截图定的——
  单行正文的横幅很扁、多行的明显长，并不定高，正文在第 4 行处省略号截断。
- **省略号有个边界**：Qt 的 `ElideRight` 只做**横向**省略，所以只有当第 4 行本身写满了
  才会出现 `…`。每行都很短（比如 `a<br/>b<br/>c<br/>d<br/>e`）时内容被静默切掉，
  没有省略号。真实的长句不受影响（实测飞书那种告警正常出现 `…`）。
- **右槽二选一**：有非 `default` 的 action 就放按钮（竖排，最多 2 个），否则放附件缩略图。
- 缩略图 56x56、**`PreserveAspectFit` 不能用 Crop** —— 截图是 16:9 的 4K 图，
  裁成正方形只会显示中心一小块，看不出截了什么。Fit 之后是一条横带，
  四角本来就透明，所以也不需要圆角遮罩。

### 应用图标是圆角裁剪的

左槽套了个 `MultiEffect` 圆角遮罩（`QtQuick.Effects`，半径 9）。但**对不同图标效果差别很大**，
实测三种：

| 图标 | 结果 |
| --- | --- |
| kitty（猫头，四周全透明） | 无变化——没有角可裁 |
| **飞书告警** | **四角被裁圆**——它发的不是 app logo 而是发信人头像，240x240 不透明 jpg |
| 直角不透明方图 | 同上，这才是遮罩真正生效的场合 |

遮罩**必须开抗锯齿**，`MultiEffect` 默认按 alpha 硬切，边缘只有一个像素过渡，圆角会是
肉眼可见的阶梯（12 倍放大对比过）。三处缺一不可：遮罩 Item 的 `layer.samples: 4`、
遮罩 Rectangle 的 `antialiasing: true`、以及 `maskThresholdMin: 0.5` + `maskSpreadAtMin: 1.0`
让它吃满遮罩自带的渐变。

顺带一个和布局有关的事实：**飞书通知的左槽是头像不是应用图标**（路径在
`LarkShell/sdk_storage/.../avatars/*_hd.jpg`），相当于 macOS 的 communication notification。

一开始试过"垫一块圆角底板 + 图标缩小居中"，能让透明图标也显出方形轮廓，但飞书那种
自带白底的会变成双层底板，所以否掉了。

### 悬停浮现的控件 + Options 弹出菜单

对着 macOS 实机截图做的：

- **静置时卡片是干净的** —— 没有 Options。
- **悬停**才浮现右下角的 `Options ⌄`。它是**覆盖层，不占布局**，会压在正文上
  （macOS 就是这样）。因为不占布局，附件缩略图和 action **可以同时存在**，
  不像早期版本那样二选一。
- 按钮周围的内容要**淡出**给它让位，否则按钮压在深色文字/缩略图上基本没法读。
  做法是给**整个内容层 `row`** 套一层透明度遮罩（`MultiEffect` + `maskSource`，
  白=保留、透明=擦掉），只在 `layer.enabled: optBtn.visible` 时生效。
  挂在 `row` 上而不是正文上 —— 右槽的附件缩略图同样会压在按钮底下，只遮正文的话有图时照旧。

  遮罩要的是"以按钮为中心向外 alpha 0→1"，但用不着 `QtQuick.Shapes` 的 `RadialGradient`：
  叠两道线性渐变就行（横向左白右透 + 纵向上白下透）。普通叠加是 over 合成，
  alpha 取的是**并集** `a2+a1(1-a2)`，所以只有"既靠右又靠下"的那个角两道都透明 ——
  正好是个软边角洞。

  **`MultiEffect` 的遮罩必须显式给 `maskThresholdMin: 0.5` + `maskSpreadAtMin: 1.0`**，
  否则渐变根本不成立。这两个参数是"围绕阈值的**半宽**"语义，`smoothstep(min-spread, min+spread, m)`：

  | 参数 | 实际映射 | 结果 |
  | --- | --- | --- |
  | 默认 `0.0 / 0.0` | 在 0 处硬阶跃 | alpha 被**二值化**，渐变压成一条直边，看着就是拿矩形切掉 |
  | `0.0 / 1.0` | `smoothstep(-1, 1, m)` | alpha 0 映射成 **0.5**，遮罩几乎失效，整行都擦不掉 |
  | `0.5 / 1.0` | `smoothstep(0, 1, m)` | 原样平滑透传 ✓（左边图标的圆角遮罩用的也是这一组） |

  排查手法：正文用 `y` 这种稀疏字形量不准（`minima` 只要窗口里有一个暗像素就报暗，
  会把渐变读成阶跃）。**用 `█` 实心方块当正文**，均值直接就是 alpha 剖面，一眼看穿。

  **渐变行程**当前横向 60px、纵向 26px。
  行程短了不像渐变，像直接盖了一块 —— 一开始给 44px / 22px 就是这个毛病。

  止点按 `optBtn` 的实际位置算，**不要硬编比例**：卡片高度随正文行数变（56 ~ 4 行），
  写死比例在单行卡片上会把右半边整片擦掉。`row` 的边距和按钮是对齐的
  （`row` 左右 margin 12 = 按钮 `rightMargin`，上下 8 = `bottomMargin`），
  所以按钮在 `row` 坐标里就是右下角那块 `optBtn.width × optBtn.height`。
- 按钮底色是 `#1a1d1d1f`（10% 的正文色 `#1d1d1f`），实测卡片 213 / 按钮 194 —— 轻微凹陷。
  背后的内容已经被遮罩擦干净，按钮不需要靠不透明度去挣可读性。
  **别反过来用"比卡片更实的浅色"**（试过 `#d9e9e9ed`）：卡片是半透明的，
  浅色叠上去合成结果**比卡片还亮**，按钮直接糊没（实测两边都是 213）。
- **弹出菜单要跟卡片同一种材质：同底色、同透明度**（`#d9f5f5f7` + `#d2d2d7` 描边）。
  原来是 `#f2f5f5f7`（95% 不透明）配黑色描边，比胶囊又亮又实，看着像另一块面板贴上来。
  菜单画在卡片外面、直接压桌面，所以照抄卡片的颜色合成出来就跟胶囊一模一样。

  **不能靠"在按钮底下垫一层卡片底色"** —— 试过，效果是错的：卡片本身是半透明的
  （`#d9f5f5f7`），再叠一层同色只会让那块比周围更亮，看着是个**高亮补丁**而不是擦除；
  想盖住文字就得比卡片更实（`#f2`），于是更亮、更显眼。加法永远减不掉不透明度，
  只有把文字本身遮掉才是真的擦。

  遮罩源 `Item` 用 `visible: false` + `layer.enabled: true`，直接绑 `width/height` 到被遮的项，
  别用 `anchors.fill` 指过去——跨父级会报 `Cannot anchor to an item that isn't a parent or sibling`。
- **点 Options 在卡片下方弹出独立菜单**，不是把卡片撑开。菜单项悬停高亮用 macOS 的蓝
  (`#0a84ff`) 配白字。
- 菜单画在卡片**外面**（下方），所以 `menu` 内部那个 `z: 100` **压不住下一条通知** ——
  卡片之间是 `stack`（Column）的兄弟节点，后面的卡片整体盖在前面的上面，菜单会被吃掉。
  要抬就得抬**整张卡片**：`z: card.menuOpen ? 1 : 0`。同一时刻只有一张卡片能开菜单
  （`notif.openMenuCard`），不会互相打架。
- **悬停或菜单打开时都停表**，离开后重新计时 —— 否则展开到一半通知就没了。

**hover 判定要用 `HoverHandler`，不要用 `MouseArea.containsMouse`。** 子 MouseArea 会从父的
手里抢走 hover，而且两者的状态更新**有先后**——光标离开 Options 那一帧 `opt` 已经变 false、
`card` 还没变 true，中间那一帧按钮就被判定为不该显示，于是在指针底下闪。

试过写成两者的并集（`cardMouse.containsMouse || optMouse.containsMouse`），**并集救不了时序缝隙**，
插桩日志里能直接看到：

```
HOVER opt=false card=false   ← 缝隙
HOVER card=true
```

`HoverHandler` 报告的是"指针在本 item 或任意子项之上"，不参与这场抢夺，也就没有缝隙。
以后再加悬停控件不用改判定。

**菜单打开时整块面板收输入**（`mask: notif.openMenuCard ? null : stackRegion`）。菜单画在
卡片外面，落在 `stack` 区域之外就点不到；顺带得到"点击别处关闭菜单"。

### 曾经的做法（都否掉了）

- 按钮常驻在右槽竖排：卡片矮时两个按钮挤在几十像素里很难看。
- 按钮切在卡片底部整宽分段：占掉固定高度，没有 action 的通知也得让出位置。

## 与 mako 的关系

已完全替代，**mako 的包和配置都已删除**，没有回退路径了。

配色、位置、超时、免打扰规则当初是逐项照 `config/mako/config` 对齐的。那个文件已经不在，所以
`osd/Notifications.qml` 里那些 `// mako border-radius=12`、`// mako text-color` 之类的行尾注释
是这些数值的唯一出处记录 —— 改样式时它们就是基准，别顺手删掉。

---

## 坑

### 1. 别让第二个通知守护装进来

通知守护通常会装一个 D-Bus 激活文件（mako 当初是 `/usr/share/dbus-1/services/fr.emersion.mako.service`），
把自己注册成 `org.freedesktop.Notifications` 的可激活提供者。只要这个名字空出来
（quickshell 崩溃或重启的间隙），**任何一条通知都会把它拉起来**，之后 quickshell 再也注册不上：

```
Could not register notification server at org.freedesktop.Notifications,
presumably because one is already registered.
```

当时是靠 `systemctl --user mask` 压住的，现在 mako 已卸载所以没有这个问题。
但**如果以后又装了别的通知守护**（dunst / swaync / fnott …），同样的抢名会再来一次，
届时要么卸掉它、要么 mask 它的 service。

quickshell 自己**没有**激活文件，只能靠 autostart 抢先占名 —— 所以它挂掉时不会有人接管，
`notify-send` 会直接失败而不是静默换人。

### 2. Qt 的八位色是 AARRGGBB，不是 RRGGBBAA

mako 写 `#f5f5f7d9`（RGB + alpha），照抄到 QML 会被读成 `alpha=0xf5, rgb=(245,247,217)` —— 一个 96% 不透明的**米黄色**。正确写法是 `#d9f5f5f7`。

### 3. QT_SCALE_FACTOR 会和显示器 scale 叠乘

quickshell 是原生 Wayland 的 Qt6 应用。`QT_SCALE_FACTOR` 不分后端、无脑相乘，320x64 的面板会变成 480x96。本仓库已把它从 `env.lua` 全局移除、只给 fcitx5 单独设，详见长期记忆 `qt-app-scaling-hyprland`。

### 4. OSD 用 `ExclusionMode.Ignore`，通知必须用 `Normal`

OSD 悬浮在底部中间，不该参与独占区计算。通知在右上角，用 Ignore 会**无视 waybar 的独占区**压到状态栏上（实测 y=495 落在 waybar 的 479..510 内，mako 是 530）。

### 5. 不要动画 layer surface 的尺寸

把 `implicitHeight` 绑定内容高度再加 `Behavior`，等于**每帧 resize Wayland surface**，缓冲区尺寸与内容重绘不同步，动画时会看到旧位置内容的残影。

做法是把面板**固定成整屏高**、内容在里面自由动，再用 `mask: Region { item: stack }` 把透明区域的输入放行 —— 否则这块看不见的覆盖层会吃掉下面窗口的点击（指针穿透已实测通过）。

### 6. JS 数组直接喂 Repeater 会整列重建

数组一重新赋值，`Repeater` 销毁并重建**所有** delegate，表现为其余卡片的图片闪一下重新解码。用 `ScriptModel { values: ... }` 做增量 diff，存活的 delegate 不动。

### 7. `Variants` 对所有屏建面板 = 每条 delegate 创建两次

靠 `visible` 控制显示的话，隐藏的那块屏照样实例化整列 delegate 并解码一遍图片（插桩实测）。改成只给活动屏建：

```qml
Variants { model: Quickshell.screens.filter(s => s.name === notif.activeMonitor) }
```

### 8. 退场动画必须延后真正的移除

从 model 里摘掉的瞬间 delegate 就销毁了，根本没机会播动画。所以 delegate 只负责播动画，真正的 `drop()` 放在 `onFinished` 里；而且收尾函数要写在 **Scope 上而不是 delegate 里** —— 让一个对象在自己的方法执行到一半时把自己销毁掉不安全。

`IpcHandler` 够不到 delegate，所以用 Scope 上的 `closeRequested(target, act)` 信号让卡片自己认领，这样 IPC 和鼠标走同一条动画路径。

### 9. 新卡片的进场不能靠 Column 的 `add:` 过渡

新通知插在 index 0，它的 y 本来就是 0，`add:` 是空转 —— 结果是它满不透明地立刻出现在顶部，而旧卡片还在 220ms 的下移过程中，两者重叠。参考 macOS，进场由 delegate 自己从屏外右侧滑入，与 `move:` 的下移并行。

### 10. 退场滑出会被面板边界裁剪

面板若在屏幕右侧留了 margin，卡片向右滑出时会在**屏幕内部**被裁出一条竖线。让面板贴屏幕边缘、把间距挪进面板内部由内容宽度承担，裁剪线就与屏幕边缘重合，看起来是正常滑出屏外。

### 11. 必须处理 `Notification.closed`

只处理自己的 expire/dismiss 是不够的。发送方主动 `CloseNotification` 或用 `replaces_id` 顶掉旧通知时对象会失效，而失效引用留在数组里会渲染成一张**永不消失的空白卡片**（它的 Timer 也绑在已失效的对象上，不再触发）。飞书的告警反复发，能堆出好几张。

```qml
n.closed.connect(function () { notif.drop(n); });
```

### 12. `Text.StyledText` 会把换行折叠成空格

通知 body 里是真换行符（`0a`，xxd 实测），但 StyledText 是 HTML 语义。要转成 `<br/>`。

排查时**别用 `jq @json` 判断**：它把真换行也显示成 `\n`，看不出是字面反斜杠还是真换行。用 `xxd`。

### 13. 通知图片要限制解码尺寸

截图通知传的是整张 4K PNG，不加 `sourceSize` 就按原分辨率解进内存，而每次截图都会发一条。

### 14. `Hyprland.focusedMonitor` 启动时是 null

它只在收到 `focusedmon` 事件时才赋值，实测启动 3 秒后仍是 undefined。启动时用 `hyprctl monitors -j` 播种一次，之后交给事件流。这段在 `shell.qml` 里，三个组件共用。

### 15. IPC 函数不能叫 `show`

`qs ipc` 自己有 `show` 子命令，所以 `qs ipc call <target> show` 会被解析成 introspection、
打印函数列表，**函数本身根本调不到**，而且不报错。电源菜单那个改名成了 `open`。
`hide` / `toggle` 之类没有冲突。

### 16. 要吃键盘的面板得设 `keyboardFocus`

OSD 和通知都是 `WlrKeyboardFocus.None`（默认），电源菜单需要 Esc / 方向键 / 字母快捷键，
所以设成 `Exclusive`。**它会独占键盘** —— 万一 Esc 分支写错，人就被锁在菜单里了，
所以 Esc 一定要放在 `Keys.onPressed` 的第一个分支。

验证键盘可以用 `wtype`（它注入的按键不触发 Hyprland keybind，但能进有焦点的 layer surface）。
测字母快捷键时别直接按 `r` / `s` —— 把 `execDetached` 临时换成 `console.log` 打索引再逐个试，
顺带能验证字母到动作的映射没串位。注意 `strings` 会过滤掉中文，日志里只打 ASCII。

### 17. 内存代价

单实例约 **200MB** 起步，重度用图后收敛在 ~370MB（增长有界，不是泄漏）。对照 mako ~10MB。这是 Qt runtime + QML + GPU scene graph 的固定成本，评估要不要把更多组件迁过来时要算进去。

### 18. `Keys` 挂不上 `PanelWindow`

`PanelWindow` 不是 `Item`，直接在它里面写 `Keys.onPressed` 只会得到一句

```
Could not attach Keys property to: ...WaylandPanelInterface... is not an Item
```

**是 WARN 不是 ERROR**，面板照样独占键盘，只是没人处理按键——兜底静默失效。要在里面放个
`FocusScope { focus: true }` 再挂 `Keys`（`Power.qml` 和 `Screensaver.qml` 都是这么写的）。

### 19. 别在 `SequentialAnimation` 的 `ScriptAction` 里改这个动画组自己的属性

想让一条流循环"随机参数 → 下落 → 再随机"，很自然会写成
`SequentialAnimation { loops: Infinite; ScriptAction { script: 改 from/to/duration } ... }`。
结果是 `RangeError: Maximum call stack size exceeded`：改正在运行的动画组的子动画属性会让
Qt 把动画组重启，于是又回到 `ScriptAction`，同步递归到爆栈。

改成由 `NumberAnimation.onFinished` 驱动下一轮（改属性时动画一定是停的）。顺带一个独立的雷：
动画 `duration` 取整成 0 会让整条流一闪而过，算出来的时长要设下限。

### 20. 面板尺寸是**分步**就位的，`> 0` 的门控挡不住

`anchors.fill: parent` 异步生效，面板刚创建那一刻是 0x0，delegate 里任何"按屏幕高度算"的
初始化都会拿到 0。所以门控写在 model 上：

```qml
model: (rain.width > 0 && rain.height > 0) ? rain.cols : 0
```

**但这只挡得住第一步。**`height` 会先变成一个很小的非零值再跳到全屏，门控那一刻就放行了，
而 `rows = max(1, ceil(height / cellH))` 此时还是 1。屏保的表现是：首轮把流的终点算成
第 `1 + len` 行，于是流下到不到半屏就"走完"消失，且**只在刚亮的头几秒出现**。
更阴的是 `rows` 被 `max(1, …)` 兜着，从 0 到小值根本不触发 `rowsChanged`，加日志都看不见中间态。

可靠的做法是不信任"创建那一刻"的尺寸，而是尺寸一变就重置：

```qml
Connections {
    target: rain
    function onRowsChanged(): void { fall.stop(); col.first = true; col.cycle(); }
}
```

（`stop()` 不会发 `finished`，不用担心递归。）

现在的 shader 版天然免疫这个——`rows`/`cols` 只是 uniform，变了下一帧就生效，没有
"创建那一刻算好的 per-column 状态"。但凡是在 `Component.onCompleted` 里读尺寸的代码都要当心。

### 21. 空闲组件的"已取消"标志要挂在 idle **开始**，不能挂 resume

屏保被按键收起时，同一次按键既让合成器发 idle resume、又走面板的 `Keys` 兜底，两者顺序不定。
把"清除已取消标志"挂在 `isIdle` 转 false（resume）上，resume 先到就会被随后的 `dismiss()`
重新置位——标志从此卡死，屏保再也不出现，而且不报任何错。挂在 `isIdle` 转 **true**
（新一轮空闲开始）上就没有竞态。

### 22. QML 逐格更新画不动整屏动画——这是上 shader 的理由

屏保最初用 QML 实现"每个格子一个 `Text`，亮点扫过时改 `opacity`"，4K 双屏踩了三个坑，
每个都值一条经验，但合起来说明这条路本身有天花板：

1. **别把逐格属性绑定在"一直在动的量"上。** 把 `opacity` 绑定到亮点位置 `head`，
   亮点每跨一格就要重算整列 `rows` 个格子的绑定，全屏约 1.7M 次求值/秒，实测 8fps。
   绑定按"依赖变了就重算"工作，而你知道绝大多数格子的结果根本没变——改成主动更新窗口内
   那十几个格子，一步到 25fps+。
2. **增量更新必须扛得住"一次跳多步"。** 只熄灭 `head - len` 那一格是不够的：掉帧时
   `head` 一次跳好几格，中间被点亮过的格子就再没人熄灭。而且它**自我强化**——亮格子越积
   越多 → 渲染越慢 → 跳得更多，帧率从 27 一路衰减到 4 并伴随 400ms 尖峰。凡是"每次事件
   推进一步"的增量逻辑，都要先问：事件漏了或合并了会怎样。
3. **格子尺寸变成了帧率旋钮。** `Text` 总数 = `cols x rows`，压倒性地决定帧率：
   `14x19` 23fps、`18x24` 44~62fps、`20x27` 稳 62fps。想更密就得牺牲流畅。

即便三个都修好，稳态也只有 48~62fps 且**肉眼可见地忽快忽慢**——JS 执行、GC、Timer 调度的
抖动全看得见。换成 shader 后稳定 62.5fps，密度还免费。

测帧率用 `FrameAnimation`（Qt 6.4+），`PanelWindow` 没有 `frameSwapped` 可用：

```qml
FrameAnimation { id: fa; running: true }   // 1 / fa.smoothFrameTime 就是 FPS
```

这次三个性能问题全靠它定位——"观感卡"不变成数字，就只能瞎猜。

### 23. `ShaderEffect` 的 uniform 按名字匹配，对齐不用自己操心

QML 里声明的属性按**名字**对应 `matrix.frag` 里 uniform block 的成员——改名要两边一起改，
少写一个属性也不报错（那个 uniform 就是 0）。

布局虽然是 std140，但每个成员的 offset 由编译器算好写进 `.qsb` 的 reflection，Qt 照着绑，
所以**增删成员是安全的，不用手动数对齐**。想确认实际布局：

```bash
/usr/lib/qt6/bin/qsb --dump matrix.frag.qsb   # Reflection info 里有每个成员的 offset
```

另外 `fragColor` 要输出 premultiplied alpha（`vec4(rgb * a, a)`），Qt 期望的是这个。

### 24. 逐格的时间过渡，区间必须跨过一格以上

给格子做"渐亮"这类时间过渡时，过渡区间窄于一格是无效的：相邻格子到亮点的距离正好差 1，
区间窄于一格时同一时刻永远只有一格处在过渡中间，空间上看就是硬切；时间上也只持续
（区间宽 / 速度）秒——0.9 格配 18~58 格/秒只有 15~50ms，等于没有。

验证这种"只在时间维度可见"的效果，别靠肉眼看截图：用 PIL 沿亮尾取一条**垂直亮度剖面**，
逐格打印数值，是阶跃还是渐变一目了然。

### 25. 「像素化但清晰」，三个条件缺一不可

屏保的像素感不依赖点阵字体——机制是**低分辨率烘焙 + nearest 放大 + 二值化**，任何字体都能
人工点阵化（`glyphPixels` 控制烘焙到多少行，`sharpen` 控制二值化阈值）。但要清晰，三件事缺一不可：

1. **`cellH` 必须是 `glyphPixels` 的整数倍。** 图集单元被 nearest 放大到格子大小，非整数倍时
   有的源像素占 2 个屏幕像素、有的占 3 个，像素块宽窄不匀——这就是"糊"的主因。
2. **`ShaderEffectSource { smooth: false }`。** 不关线性过滤，放大出来只是一张糊图。
3. **shader 里二值化**（`sharpen`）。字形烘焙时带抗锯齿灰边，放大后就是一圈毛边，
   `a = step(sharpen, a)` 一行解决。

另外 `Text` 要加 `renderType: Text.NativeRendering`——默认的 distance field 渲染会给字形
加抗锯齿，一糊就白用了。

想要**真**点阵字体：换 `Unifont`（`otf-unifont`，已在包清单里）并把 `glyphPixels` 设成 16
（它的原生点阵高度）。注意它半角只有 8x16——宽度只有 8 个点，笔画稍多的假名会挤成一团；
全角是 16x16，但那要求格子也是正方形，同样宽度只能塞一半的列。

判断像素化到底行不行，别靠肉眼看全屏截图：裁一小块用 **NEAREST 放大**看，
像素块是不是方的、边是不是硬的，一眼就知道。

```python
Image.open("shot.png").crop((1500,400,1800,740)).resize((900,1020), Image.NEAREST).save("zoom.png")
```

### 26. 整数索引 ÷ 步长再取整，先挪到格子中心

早先的列稀疏实现要把列号 `c` 分槽：`slot = floor(c / stride)`。这行在 `stride` 取 2 或 4 时
完全正常，取 3 就有大片本该有雨的列全空——因为 `c` 是整数、**正好落在槽边界上**，而 `c/3`
在浮点里有舍入误差，往下掉一点点 `c=3` 就被算进了 slot 0，那个槽于是没有任何列匹配。
2 和 4 是 2 的幂、除法精确，所以看不出问题。

```glsl
float slot = floor((c + 0.5) / stride);   // +0.5 挪到格子中心，对任何步长都稳
```

那版实现后来被 `avoidAdjacent` 换掉了（语义不同，见上），但这个坑本身是通用的：凡是
"整数索引 ÷ 步长再取整"都会撞上，而且**只在特定步长下暴露**，很容易漏测。
验证要覆盖非 2 的幂。

顺带一个排查手法：这类"分组/判定"的 bug，光看渲染结果分不清"判定错了"还是"判定对了但
恰好不可见"。往 shader 里塞一行 `fragColor = vec4(0,0.25,0,0.25); return;` 让判定通过的
列整列涂色，直接数出来，一次就定位了。

### 27. Hyprland 的 `hasfullscreen` 字段不能用来判断全屏

`hyprctl activeworkspace -j` 里的 `hasfullscreen` 在 Hyprland 0.56.2 上**压根不反映全屏**：
把窗口切到全屏后 `activewindow.fullscreen` 已经是 `2`，`activeworkspace.hasfullscreen` 却还是
`false`。quickshell 的 `HyprlandWorkspace.hasFullscreen` 直接来自这个字段，同样不可用。

用 Wayland 协议层的（wlr-foreign-toplevel-management），实测 false→true→false 准确：

```qml
import Quickshell.Wayland
readonly property bool fullscreen: ToplevelManager.activeToplevel?.fullscreen ?? false
```

顺带两个测试时会撞上的坑：

- **这台机器的 Hyprland 走 Lua 配置，`hyprctl dispatch` 要用 lua 表达式**，而且 dispatcher
  是分层的。`hyprctl dispatch fullscreen 0` 不是"没效果"，是**报 lua 语法错误后静默失败**——
  一开始就是这么测的，得出一堆假结论。正确写法：

  ```bash
  hyprctl dispatch 'hl.dsp.window.fullscreen(0)'   # 切换真全屏
  ```

  错误信息 `hl.dispatch: expected a dispatcher (e.g. hl.dsp.window.close())` 会提示层级。
- 拿不准某个状态字段可不可信时，**先用外部命令验证这个字段本身**（这里是先确认 `hyprctl` 自己
  报的 `hasfullscreen` 就是错的），再去怀疑上层的 QML 绑定。否则会一直在错的层里找原因。

---

改配置的工作流（热重载、不要重启进程、怎么验证）见仓库根目录 `CLAUDE.md`。
