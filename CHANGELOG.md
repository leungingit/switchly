# Changelog

All notable changes to Switchly are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- 修复飞书视频播放器在预览里多出两个窗口的问题。播放器把画面和控制条画在独立图层里，现在只显示播放器本身，缩略图和窗口截图包含视频画面，点击卡片也不再被误判为切换失败。
- 修复原生应用的窗口，以及应用辅助进程的窗口（例如飞书视频播放器）最小化后从预览中消失的问题。

## [1.4.3] - 2026-12-24

### Fixed

- 降低快速滑过 Dock 时的 CPU 占用。滑过的每个图标都会立刻显示图标、名称、已有截图和窗口标题，停留约 0.25 秒后再加载窗口按钮、插件并刷新截图；指针移入预览时立即加载。查找应用和图标时不再每次重新读取全部进程信息。
- 修复某个窗口始终截不出内容时，Switchly 空闲也会反复占用约 20% CPU 的问题。屏幕上的窗口不再枚举系统全部窗口，连续失败的后台截图逐次拉长间隔；主动打开预览时仍会立即重试。系统残留大量空窗口时，Dock 预览的窗口扫描也更省。
- 修复工作区编辑或修改统计效率基准可能覆盖最近的偏好设置、恢复已关闭的记录开关或导致浮窗玻璃与设置不一致的问题。
- 修复启动时重复加载、漏存使用次数以及清除后旧计数重新出现的问题。首次读取失败时保留原文件，恢复后再合并新增计数。
- 隔离单元测试宿主和 Dock 面板测试的使用统计，避免测试写入个人使用次数文件。
- 修复统计图表把不同次数画成同一高度、节省柱状图悬空以及分钟刻度与实际高度不符的问题。统计窗口跨过零点后自动更新当天数据，从菜单栏打开的预览计入鼠标操作。
- 菜单栏新增“打开工作区”，没有快捷键的工作区也能用鼠标打开。添加应用不再自动占用工作区的快捷键，手动设置冲突的快捷键会提示原因，已失效的工作区快捷键会在工作区窗口标明。
- 修复切换窗口后重新打开的工作区栏被上一次切换误关的问题。
- 桌面网格关闭时，菜单项正确显示为不可用。缺少辅助功能权限时，按钮打开对应的设置页。点击格子或按 ⌃1–9 切换失败时显示原因。
- 修复 Dock 预览在侧边 Dock、大卡片或较小的副屏上超出屏幕、遮住 Dock 的问题。侧边 Dock 的预览现在跟随鼠标所在图标。
- 修复多屏时切换桌面途中移动鼠标导致的到达误判。没有真正到达目标桌面时，桌面网格会提示切换失败，不再当作成功。
- 全新安装的默认外观由淡蓝磨砂改为中性灰磨砂。已保存的外观设置不受影响。
- 菜单栏移除重复的“插件面板…”，各插件面板仍直接列在菜单中。活动记录设置里的按钮改为直接打开对应面板。
- 修复活动时间线等插件面板的标题栏与圆角内容之间露出缝隙、标题重复显示的问题。
- 修复在 Dock 预览、主预览和工作区栏中关闭窗口反应迟钝的问题。点击后卡片立即消失，不再等待约 1 秒；应用拒绝关闭（例如提示保存）时卡片会恢复。关闭、最小化和缩放不再因目标应用繁忙而卡住 Switchly。
- 修复从菜单栏打开“关于 Switchly”时，弹窗被前台应用遮住的问题。
- 修复点击窗口按钮之间的空隙会误切换窗口的问题。
- 改进 Dock 预览卡片：截图增加细边框，比例接近的截图铺满卡片，过宽或过高的窗口以圆角小窗完整显示，窗口按钮增加衬底。修复 Dock 预览和主预览在浅色外观下，“预览不可用”和加载占位显示为黑块的问题。
- 修复飞书等应用的透明覆盖窗在首次打开或后台复核期间短暂进入 Dock 预览、造成双卡片闪现和周期性滑动的问题。
- 主预览和 Dock 预览添加随主题变化的细轮廓与原生窗口阴影，改善浅色背景上的边界辨识。无面板布局移除轮廓和阴影。 / Preview and Dock Preview now use a theme-aware outline and native window shadow for separation on light backgrounds. The no-panel layout omits both.

## [1.4.2] - 2026-12-02

### Fixed

- 修复同一应用包的多个运行实例在 Dock 预览中混用窗口的问题。启动期间可识别的新实例会自动绑定到各自的 Dock 图标。
- 改进窗口切换失败时的本地诊断，可区分辅助功能枚举失败、目标窗口未找到和聚焦验证失败。

## [1.4.1] - 2026-11-17

### Fixed

- 独立插件预览 App 的版本号与构建号现在跟随主应用；CI 与发布流程检查两个 App 的最终版本，拒绝缺失或不一致的下载包。

## [1.4.0] - 2026-11-17

### Added

- README 与官网新增活动时间线原生合成样例、窗口截图与独立插件预览流程图，精简重复功能文字并说明图像来源。

- 修正亮色／暗色主题覆盖系统菜单栏窗口外观的问题；菜单栏模板图标始终跟随菜单栏背景着色，应用内容仍使用所选主题。

- 修正活动时间线会话翻页时截图仍停留在独立全范围截图页的问题；截图现在跟随当前会话页的时间跨度并重置子分页；新增活动不再使未变化的历史页反复回到第一页。

- 新增默认关闭的本地应用活动记录、独立插件面板和按时间范围查询；活动截图采用独立开关、允许应用名单与插件授权，支持保留期及清除。实现与系统验收边界见活动时间线合同；AI摘要不在本次范围。
- 修复活动采样混用 AppKit 与内核进程启动时间导致有效窗口无法截图的问题；活动面板及插件 Runtime 跟随应用语言，切换语言时更新缓存。
- 活动截图的 10 分钟冷却从成功落盘完成起计，避免慢抓取抵扣间隔；新增仅操作自身窗口的连续实机验收辅助工具。
- 插件选择器和活动面板统一使用偏好设置窗口材质，修正背景过度透明；活动记录设置移至「插件」，菜单栏按插件声明直接列出可打开的面板。
- 活动趋势按应用分别绘制固定色线条，并保留汇总线和图例；应用排行和会话时间线按显示顺序轮换系统多色，适配浅色和深色。
- 活动面板明确区分采集与插件读取权限，新增检查权限及定位插件设置的入口；活动选项归入插件自身卡片，增加总时长概览和按日历时间桶展示的趋势折线／面积图。无可见窗口时再次打开应用可显示偏好设置。
- 会话与截图合并为带日期、秒级时间及连续轴线的纵向时间线；截图按不透明会话 ID 归入对应会话，未载入所属会话时按拍摄时间独立排列。
- 修复活动记录更新后分页游标过期使面板持续加载失败的问题：明确提示并有界地重新载入第一页；总览与会话时长保留非零秒数。
- 独立插件面板改为标准窗口，支持系统“窗口”菜单选择，统一主窗口与无障碍导航行为。
- 活动确认改为单一状态并校验呈现标识；清除需准确输入 `CLEAR`，旧“允许”回调及未输入确认词的动作均不能执行清除。

### Fixed

- 修复窗口截图设置展开为空，以及部分应用缺少 AppKit 启动日期时相机入口消失；框选图像保持原窗口位置和尺寸，操作栏独立显示；相机及展开按钮靠右对齐，结果图可原尺寸滚动／适应窗口查看，裁剪后可返回同一原位冻结图像重新框选。

- 修复音乐预览在重试期间丢失切歌刷新通知；3D 表面未变化时跳过材质重复合成，静态表面不再因封面变化重绘；产品进程查找命中后立即停止遍历。

- 优化 Dock 预览响应：音乐插件模型与媒体读取并行准备，后台发现插件包；普通预览仅处理目标产品窗口，Dock 图标查询移出主线程，修复同图标微动重置悬停延时、重复定位动画及关闭后迟到展示。

- 插件预览的 `run --background` 接入隐藏原生表面：支持标签点击、真实 3D 视图坐标点击与拖动，输入和截图共用持续更新的共享 Renderer；有效图像或隔离自检失败直接报错，不回退前台。修正预览 App 失败报告与实际进程退出码不一致的问题。当前后台路线的实测范围为 arm64／macOS 27.2。

### Added

- 窗口截图插件的本地开发接入：按卡片绑定目标、原始图片截图、冻结图片选区、复制／保存／系统分享，以及「预览」编辑后的显式重读；截图权限需用户单独确认，插件不接收像素或路径。新增仅操作自身样例窗口的原生验收工具。

- 音乐插件默认使用本地 MediaRemote／AppleScript 组合桥，支持流媒体封面配对、共享读取兴趣及有界近期封面缓存，保留定向控制、喜欢与资料库能力；主 App 离线编译并打包固定 Adapter。

- 插件独立预览与开发工具（本地候选）：本体未运行时用同一份 Runtime/解码器/渲染代码预览插件，`switchly-plugin dev|run` 导出截图、声明式树、动作清单与报告；场景支持固定虚拟时钟（`Date`/`Math.random`/定时器/Scene）、步骤（推进时间、业务动作、文本断言、经可访问树的原生点击）、逐像素视觉基线与差异图。提供离线工具包（`make plugin-preview-package`）与兼容握手；CLI 与预览 App 版本、协议或契约不配套时在启动前拒绝。详见 `docs/plugins/preview/plugin-preview-guide.md`。

- 插件源码与算法测试迁往独立 `switchly-plugins` 仓库，预装包通过文件哈希和来源提交锁定；新增本地 SDK/CLI、完整 API 参考与机器能力清单（尚未发布 npm）。
- 插件管理新增搜索、状态筛选、选中展开、本地目录安装、用户包替换/卸载与加载失败展示；更新用户包后重新授权并保留业务设置。
- 插件 API 增加私有 Promise JSON 存储，普通插件图片复用通用资产预算；修复同名动作跨插件冲突，隐藏预览时暂停受控定时器。

- 天气抽卡（Music 的 Dock 预览）：设置天气后倒计时抽三张卡，选一张揭晓并播放资料库里的一首歌。它是内置 JS 插件 `com.switchly.weather-gacha`，不是宿主里的原生功能：五线谱音符倒计时、卡片流光与碎裂、跳动音符、背景涟漪全部由插件声明、宿主本地播放。
- 插件 API 2：新增 `scene` 组件（图层、关键帧轨道、振荡器、粒子发射器、拨弦线、碎裂退场、命中区域，带层数 / 粒子 / 命中预算，减少动态效果时静帧）、`media.library` 权限（`ctx.media.library.pickRandom / play / pause`）、`ctx.reduceMotion`，以及设置项的 `select` / `number` 类型（保存于 `AppSettings.pluginValues`，旧设置读取为空）。

- 官网与插件 API 文档（`Website/`）：功能介绍、四张功能截图的悬停展示区、插件 API 参考；新增 `mise.toml` 的 `pages:*` 任务与 `.github/workflows/pages.yml`，用于构建并发布到 GitHub Pages。中英文 README 同步新增「Dock 预览插件」一节与官网链接。
- 偏好设置 → 常规新增「写入本地日志文件」开关，默认关闭；开启后恢复原有的文件日志与轮转。旧设置读取为关闭。

### Changed

- 音乐控制插件默认使用 3D 点按转盘（插件设置「3D 点按转盘」，默认开启）：转盘四个扇区是 glb 中独立的命中节点，对应 喜欢 / 上一首 / 下一首 / 播放暂停；宿主不支持 `scene3d` 或关闭该开关时回退 2D 点按转盘。`scene3d` 的 hit 允许复用其自身 `fallback` 子树中的 action ID，其余跨节点重复仍被拒绝。
- 插件卡片里的 `scene` 由宿主裁到卡片圆角（`DesignTokens.Radius.control`）：`cover` 背景颜色不再在卡片四角露出直角。
- 在线天气：城市查不到或服务不可用时，城市输入框变红并在下方给出原因；刷新成功会把取到的天气写回插件手动天气选项（天气 / 温度 / 风速），设置页显示的就是当下抽卡依据。
- 新增可选的在线天气（默认关闭，使用 Open-Meteo，免费且无需 API 密钥）：在「偏好设置 → 插件 → 天气抽卡」打开并填写城市后，抽卡改用在线天气，失败或未填写时回落手动天气；每 15 分钟最多请求一次、结果缓存 30 分钟。这是应用唯一的联网功能，插件侧只读 `ctx.weather`（权限 `weather.current`），请求细节与原始响应不交给插件。`PRIVACY_POLICY.md` 已同步。
- 「插件」页只保留一个插件目录入口：内置插件随应用打包、在卡片上标「内置」，用户插件目录在自行安装前为空，页面下方用一行说明两类插件的位置；不再另开一个指向应用包内的目录。
- 偏好设置 → 统计：效率基准改为与同组其他行一致的「左标签 / 右控件」行，预设选择器按自身宽度靠右对齐（不再挤压或贴左），两条链接另起一行排在标签下方，英文长文案不再溢出。
- Dock 预览里同一槽位现在可以叠放多个插件卡片（每个槽位最多 3 个），音乐控制与天气抽卡不再互相挤占。
- 偏好设置 → 插件重做：每张插件卡只保留名称、版本、开关与插件自己的选项；插件说明与权限收进名称后的「?」（悬停看摘要，点开看完整权限），选项行统一为左标签右控件；`manifest.json` 新增可选 `summary`。
- Dock 预览隐藏时保留插件运行时，抽卡等插件的中途状态在重新打开面板后继续，不会重开一轮；换目标应用、重载插件或退出应用时才释放。
- 窗口聚焦失败时不再弹出模态提示，保持无反应，并写入一条醒目的 `WINDOW FOCUS FAILED` 错误日志（需开启文件日志才会落盘）。

## [1.3.0] - 2026-10-26

### Added

- 九宫格拖放重排：在总览中把一个桌面拖到另一个桌面上即可互换位置（支持三指拖移与鼠标拖动），拖动时源卡片变淡、目标卡片显示虚线框。排布按显示器分别保存（设置字段 `gridLayouts`，旧设置读取为默认顺序），重启后保持。格子上的 ⌃N 标签和点击切换仍对应真实桌面编号，方向键与 Tab 按屏幕位置移动。
- 四指滑动与手势 HUD 跟随新排布：按格子位置取相邻桌面，HUD 小九宫格按同一排布显示；排布不是默认顺序时，切换完成后 HUD 多停留约 0.9 秒显示「桌面 X → Y」。设置页在排布被调整后提示：系统滑动动画按真实桌面顺序播放，开启系统「减少动态效果」可变为淡入淡出。
- 四指静置约 1 秒显示桌面小图并高亮当前桌面，不切换桌面，抬起手指即消失；单桌面的显示器保持安静。可在「偏好设置 → 九宫格」中通过「四指静置时显示桌面小图」关闭（默认开启）。
- 九宫格桌面：偏好设置新增「九宫格」标签页（启用开关、总览样式 C/B 与小预览、米白/纯白背景、前置条件状态），并新增独立的「前置条件引导」窗口。前置条件（辅助功能、屏幕录制、至少两个桌面、⌃1–9 系统快捷键、触控板手势采集）只读检测，每项可直接打开对应的系统设置面板，应用不写入任何系统偏好。总览与 HUD 支持 VoiceOver 朗读、Tab/方向键焦点路径、按目标屏幕 `visibleFrame` 定位，并在隐藏时停止截图与刷新。九宫格默认关闭，关闭时菜单入口置灰。
- 九宫格手势：四指滑动切换相邻桌面（默认自然滑动方向，可在设置中反向）；五指下滑打开总览，三指保留给拖动窗口。九宫格开启时默认接管系统四指手势，系统不再同时响应，五指上滑改为打开调度中心以便新建桌面；该能力依赖未公开的系统行为，可在设置中关闭「接管系统四指手势」恢复系统手势。
- 预览网格、Dock 预览和工作区栏的单个窗口卡片底色可在「外观 → 窗口卡片」中选择。默认继续跟随系统表面色，升级后观感不变；内容本身是白色的窗口可以另选一层底色，与卡片分开。自定义底色会按亮度自动切换卡片文字的深浅配色。
- 全局窗口预览新增全部桌面／当前桌面范围，默认全部桌面；应用专属及 Dock 预览保持全量。异步补充 AX 用户窗口及有明确跨桌面归属的 CG 窗口，区分最小化、隐藏和其他桌面状态。
- 跨桌面目标采用精确窗口 ID 聚焦，不再失败后探测同应用其他窗口；通过枚举其他 Space 的 AX 元素并前置后切换，已修复点击其他桌面窗口提示无法聚焦的问题。实机视觉与切换验收尚未完成，详见 `docs/reviews/all-spaces-window-preview.md`。
- Dock 预览的窗口卡片布局可在「Dock 预览 → 卡片布局」中选择横向（默认，升级后不变）、纵向或网格。面板尺寸由统一的布局参数计算并按目标屏幕 `visibleFrame` 限制，窗口过多时滚动。

- Dock 预览插件系统（内嵌 JavaScriptCore + 声明式界面）与内置 Music 插件：悬停 Apple Music 时显示封面、曲名、播放 / 暂停、上一首、下一首和喜欢按钮，Music 窗口关闭时也可使用。首次使用需允许 Switchly 控制「音乐」（自动化权限）；插件权限可在「设置 → 权限 → 插件」中查看和关闭。流媒体（URL）曲目 Music 不提供封面，此时显示音符占位图。

### Fixed

- 打开九宫格总览时关闭 apps 预览面板，点击总览时关闭 apps 面板并将总览置顶，避免两者同时出现、apps 面板始终压在上层。
- 九宫格切换桌面：点击其他桌面时跳过在当前桌面也有窗口的应用（激活它们不会换桌面），无可用应用时改用「切换到桌面 N」系统快捷键；未配置的快捷键不再当作默认启用，而是提示未配置。接管系统四指手势时只拦截横滑和竖滑，四指捏合（Sources/App/启动台）和张开（显示桌面）恢复为系统响应。
- 消除 Release / `make dist` 构建中桌面空间枚举桥接的 Sendable 警告。桌面枚举仍只在同一条串行队列上运行，行为不变。
- 窗口监控的缩略图预热只补缺失的缓存：窗口已有内存或磁盘缓存截图时不再预热，避免未打开预览时仍反复抓取前台及受监控窗口；没有缓存的窗口仍会预热，首次打开预览不必等待现拍。保留打开面板时的按需截图与可见面板的定时刷新。
- 预览面板切换窗口更稳：「正在查找其他桌面的窗口」提示与窗口计数同行显示，不再把窗口列表顶下去再弹回；悬停切换大图不再触发整个面板重绘，键盘选择只做最小滚动，大图切换改为旧图淡出、新图直接垫底的交叉过渡。

## [1.2.1] - 2026-10-21

### Added

- 外观独立标签页：透明 / 磨砂 / 关闭玻璃，共享密度、染色与高级卡片细节；macOS 26+ 使用 AppKit 原生透明玻璃内容容器，旧系统保留系统材质降级。

### Fixed

- Dock 预览由 ViewModel 持续同步共享外观设置，并在每次显示前刷新；透明 / 磨砂、密度与主题不再依赖临时 SwiftUI 视图的通知订阅。
- 恢复设置选项组的常驻细边框，独立于透明 / 磨砂及高光开关；玻璃附加叠层延伸至完整标题栏，修复标题栏与内容面板底色断层。macOS 26+ 新增「清除玻璃叠层」，保留所选材质并恢复其原生效果。
- 磨砂边缘改为完整白色反光，修复亮色主题的半圈黑线与浮动面板重复描边。扩大密度、卡片分隔和柔光的有效调节范围；衬底取消关闭玻璃后的隐藏倍率，新增留边样例与滑块端点说明。
- 统一预览、Dock、Workspace 和普通窗口的材质系数，去除密度隐藏下限及固定灰色叠层；次要文字跟随主题，撤回独立明暗底色开关。保留旧分表面强度，用户调整共享滑块后才统一。

## [1.2.0] - 2026-10-20

### Added

- 小尺寸窗口缩略图支持跨次启动 Switchly 复用：仅在本地保存 24 小时内的压缩小图，磁盘上限 64 MB、最多 200 个文件。按系统启动会话、目标进程启动时间及窗口身份校验，先显示旧图再后台刷新，刷新失败保留有效旧图。放大预览原图不落盘，图片不上传；同步更新隐私说明。
- 窗口缩略图下方的衬底色调可以在设置中调整：选择色彩与强度，三处预览面板（预览网格、Dock 预览、工作区栏）使用同一设置。默认值与以前的固定黑色衬底完全一致，升级后像素不变。

### Changed

- Refined the shared crystal appearance with adjustable material parameters and distinct preview layouts, while preserving each surface's own structure and legacy settings compatibility.
- Rebuilt the English README and added a Simplified Chinese README with illustrated workflows and first-run guidance.
- Consolidated the design system and native UI engineering constraints into maintained documentation; local temporary work is excluded from version control.

### Fixed

- The question-mark hints in Preferences (and every other regular window)
  never appeared on hover. Switchly is a menu bar (accessory) app: opening a
  window does not make the application active — the preferences window logged
  an isKeyWindow=false state even after makeKeyAndOrderFront plus
  NSApp.activate — and AppKit suppresses tooltips for inactive applications.
  The Preferences, Workspaces and Statistics windows now set
  allowsToolTipsWhenApplicationIsInactive, so the .help() hints show
  regardless of the app's activation state.
- Hovering a Dock icon sometimes did nothing, and the preview only came back
  after switching windows a few times. The "obscured by a full-screen app"
  gate treated *any* frontmost app with no on-screen window as a full-screen
  app: closing the frontmost app's last window, ⌘-tabbing to an app whose
  windows are all minimized, or clicking the desktop (Finder frontmost, no
  windows) all silently disabled the Dock hover while the Dock itself stayed
  fully usable, and the preview returned only once a windowed app was
  frontmost again. A full-screen app never actually hit that gate — its
  full-screen window does appear in the on-screen window list — so the
  check's only real-world effect was the false positive. The gate is removed:
  whether the preview can trigger is now decided purely by the Dock's real
  geometry, the same conditions under which macOS shows the Dock (the
  visible-frame reservation for a pinned Dock, the edge-reveal band for an
  auto-hidden one).

## [1.1.2] - 2026-10-12

### Fixed

- Hovering one icon on a left/right Dock previewed another. Icon matching
  trusted only the x axis, which every icon in a vertical column shares — and
  the near-identical x distances made the pick effectively arbitrary. Matching
  now uses the axis the Dock actually lays icons out along (x for a bottom
  Dock, y for a side Dock), requires the pointer to sit inside the icon's
  span on that axis, and picks the closest centre otherwise.
- The per-app shortcut could raise a fully transparent panel: the app-scoped
  entry point drove the body's opacity and scale through the view model's
  `isPanelVisible` but never set it, so the panel appeared invisible until
  another trigger came along. Every entry path now shows the panel.
- Clicking a card in the per-app panel left an invisible `NSPanel` floating
  above the Dock: the switch only flipped the SwiftUI visibility flag, which
  fades the content but not the window, and the hover monitor happened to be
  the only thing that eventually dismissed it. The click path now hides the
  panel itself, like the keyboard path always did.
- A hidden panel kept refreshing on every monitor tick (1–5 s, plus every app
  activation), and each refresh walks the full window list through Core
  Graphics and Accessibility on the main thread. Both show paths refresh
  synchronously before the panel appears, so hidden panels now skip the tick
  entirely.
- Changing the monitoring frequency in Preferences did nothing until the app
  was relaunched: the monitor timer was built once at launch and kept that
  interval forever. The cadence is now re-applied when the setting changes —
  and only when it actually changed.
- Two visible panels erased each other's thumbnail auto-refresh interest. The
  service kept one window-ID set per tier, so the second panel's publish
  overwrote the first's, and the Dock preview's thumbnails stopped refreshing
  until its next publish a second later. Interest is now owner-scoped and
  merged across panels (`setRefreshInterest(_:owner:tier:)` /
  `clearRefreshInterest(owner:)`), so dismissing one panel never drops
  another's.
- A window whose thumbnail capture just failed kept a spinner on screen and
  re-hit the window server on every card rebuild. The failure is now reported
  instead (`.failed` with the app icon), and the background tick retries once
  the failure cooldown has lifted.
- Thumbnail capture could push the process toward the GCD thread ceiling: an
  unbounded cold-start burst (a grid of cards whose `.task`s all fire at
  once) parks one thread per waiting capture, and every timed-out
  `CGWindowListCreateImage` dispatch leaks its global-queue thread, which
  cannot be cancelled. Capture pipelines are now admitted up to six at a time
  (waiters are suspended continuations, never blocked threads), on-demand
  captures join an in-flight preheat of the same window instead of running a
  duplicate pipeline, consecutive timeouts back off exponentially (8 s → up to
  10 min per key), and a window inside its failure cooldown short-circuits new
  captures at the service level as well as in the views.
- Log formatting raced. `DateFormatter` is not thread-safe, but the
  `verbose` level formatted timestamps outside the logger's lock while
  capture queues, preheat operations and ScreenCaptureKit tasks logged
  concurrently. All formatter use now goes through the lock.
- Hot-path waste that added up while panels were open: `loadSettings` decoded
  the settings JSON on the main thread several times a second (it now hands
  out a cached `AppSettings` that only `saveSettings` invalidates); the
  pointer loop re-walked the Dock layout at mouse-move frequency, at 5+
  Accessibility IPC calls per icon (the layout and the obscured-by-full-screen
  check are now cached for 120 ms / 250 ms); window sorting called
  `NSRunningApplication(processIdentifier:)` inside the sort comparator —
  O(n log n) IPC round-trips per tick (one LaunchServices lookup per window up
  front, plus an on-screen-only enumeration where the full one was not
  needed); and the synchronous Accessibility focus pipeline — up to ~1.2 s of
  deliberate `Thread.sleep` and AX timeouts — ran on a Swift-concurrency
  cooperative thread (it now runs on a dedicated serial queue, awaited as one
  unit).

## [1.1.1] - 2026-10-10

### Fixed

- CI could not build the project. Three separate causes, all fixed. The runner
  had Xcode 15.4, which cannot read the project format XcodeGen 2.46 emits by
  default (`objectVersion = 77`); `PreviewTriggerMonitor` declared an implicit
  memberwise initializer that is private — every stored property it does not
  take is private — and built the classifier from another type in the same
  file, which Swift 5.10 rejects; and `GlassEffect.swift` needs the macOS 26
  SDK for `View.glassEffect`, which Xcode 15.4 does not ship. The workflows
  now run on `macos-26`, and the documented requirement is Xcode 26.0 or
  later — which is what the Liquid Glass code has needed all along.
- Documentation corrected against the shipped build. `README.md` and
  `docs/engineering/RELEASING.md` both claimed published builds were Apple Silicon
  (arm64) only; a `Release` build is in fact **universal** (`ARCHS = arm64
  x86_64`, `ONLY_ACTIVE_ARCH = NO`) and runs on Intel Macs too. The README
  feature list also conflated the workspace bar with the Dock preview, and was
  missing pointer triggers, workspaces, Dock preview, preview interaction modes,
  window controls, appearance options, launch at login and localization.

## [1.1.0] - 2026-10-10

### Added

- Usage statistics. The menu bar gains a **Statistics…** item (and the popover a
  matching button) that opens a local-only panel: it charts how often the preview
  panel and the panel-less quick switch are used, split into keyboard and mouse,
  and estimates the time saved versus doing the same actions with the mouse. The
  counters are written off the main thread (coalesced, atomic whole-file replace),
  the efficiency baseline is editable in place, and nothing is uploaded — the
  "no third-party analytics" promise is unchanged, see `PRIVACY_POLICY.md`.
- Window controls — close / minimize / zoom, the real macOS buttons, backed by the
  Accessibility API — are now available on every preview surface: the enlarged
  preview's info bar (always visible, for the window you are about to switch to),
  the window list rows and the grid cards (on hover or selection), and the Dock
  preview cards, which now share the same component instead of their own copy.
- The full-screen preview mode now puts the highlighted window across the whole
  screen behind the panel. The panel keeps its image + list layout and stays in
  front (a separate, click-through window at a lower level draws the image), so
  the parts of the window the panel covers are still visible while the panel
  keeps the keyboard and the pointer.
- Enlarged preview panel. Preferences → General → Preview → "Preview interaction"
  now offers **Large preview** (85% of the screen's visible frame) and **Full screen
  preview** (fills it, with a 24 pt margin): the highlighted window is shown as one
  large image beside the vertical window list, and minimized windows are labelled
  instead of showing a stale screenshot as if it were live. Hovering a row swaps the
  large image after a configurable delay (0.1–1.0 s, default 0.4 s); arrow keys and
  Tab swap it immediately. The default stays **Highlight only**, so an upgrade changes
  nothing until it is enabled.
- Tiered window-thumbnail cache. Thumbnails are now genuinely downsampled per use
  (grid, enlarged preview, full screen) instead of keeping a full-resolution window
  bitmap behind a small logical size, and each tier has its own byte and entry budget
  so a large preview can no longer evict the whole grid cache. A busy workspace's
  thumbnail memory drops from hundreds of megabytes to tens. The tier is part of the
  cache key, which is what let the enlarged preview be added without touching the
  other two preview surfaces.
- Local development signing support that survives rebuilds: `Config/Base.xcconfig`
  (ad-hoc by default) includes an optional git-ignored `Config/Local.xcconfig`
  where a stable identity — a local self-signed certificate via the new
  `Scripts/create-dev-cert.sh`, or your own Apple Developer Team ID — can be
  configured without ever committing it. Ends the per-rebuild loss of the
  Accessibility / Screen Recording grants on developer machines. CI and fresh
  clones are unaffected.
- Motion language for the whole app, centralized in `Sources/Utilities/MotionTokens.swift`:
  panels fade + rise in and zoom toward the activated card on dismiss; the dock
  preview grows out of the hovered Dock icon and springs between icons; window
  cards stagger in, lift on hover and keyboard selection; thumbnails cross-fade
  in with a pulsing loading skeleton; search filtering animates the grid with a
  numeric count roll; workspace switches slide the strip in the direction of
  travel; the onboarding permission checkmark draws itself with a progress bar.
  Every animation honors the system "Reduce motion" preference.
- Single-window auto-switch and the current-app window shortcut now pulse the
  menu-bar icon (with a brief checkmark) so an LSUIElement app still confirms
  that a background switch happened.
- `SECURITY.md` with the threat model, reporting process, and release
  verification steps.
- `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, issue forms, and a pull request
  template.
- Release workflow: pushing a `vX.Y.Z` tag now builds, packages, checksums, and
  publishes a GitHub Release. Optional Developer ID signing and notarization
  activate when the corresponding repository secrets are configured.
- Dependabot configuration for GitHub Actions and the `HotKey` dependency.
- `make test-unit`, `make zip`, and `make github-release` targets.
- `docs/engineering/RELEASING.md` — the complete versioning and release guide: SemVer rules
  for an app, every `make version` / `bump-*` / `release-*` target and what each
  one touches, what the release workflow does with a tag, the optional signing
  and notarization secrets, how to withdraw a release, and a copy-paste release
  checklist.

### Changed

- Cutting a release now treats **untracked files** as a dirty tree.
  `Scripts/version.sh` only looked at `git diff`, which sees tracked
  modifications alone, so a release cut after a partial `git add` could tag a
  commit that was missing files the working tree still had — publishing a tree
  without them. The guard also checks `git ls-files --others`.
- Repository links, badges and the privacy-policy contact now point at the
  project's public home, `github.com/leungingit/switchly`.
- Release tooling. `make release-patch|minor|major` is now atomic: it validates
  the tree, promotes this file's `[Unreleased]` section into a dated version
  section, bumps `Resources/Info.plist`, commits, and tags `vX.Y.Z` in one step
  (it still never pushes — `git push origin main --tags` hands the tag to CI).
  `make bump-*` keeps its old meaning, edit the numbers and commit nothing, but
  now rejects a version that is not plain `X.Y.Z` instead of silently dropping a
  pre-release suffix. `./verify.sh --release`, which the release workflow runs,
  fails rather than warns when there is no CHANGELOG section for the version
  being shipped, so a release can no longer publish with empty release notes.
  `make package` is now an alias for the deterministic `make zip`, so local and
  CI artifacts share one name: `Switchly-<version>.zip`. `Resources/Info.plist`
  is stored in the key order Apple's plist tools write, so a bump is a one-line
  diff rather than an unrelated reshuffle of every key.
- Workspace bar redesign. The panel now carries a header (workspace glyph, name,
  live window count, and an "n / N" position pill), a card strip, and a footer
  with one indicator pill per workspace plus the keyboard vocabulary
  (up/down switch workspace, left/right select window, return switch). Cards
  gained the same affordances as the other preview surfaces: traffic-light window
  controls and a selection checkmark on hover/selection, an accent glow under the
  selected card, an app-icon chip in the title row, and a dashed rim that marks a
  placeholder card as "app not running" rather than a failed preview. Switching
  workspaces now animates as one motion at a shared duration: the strip slides
  with a directional move + fade + slight scale, the header cross-fades, the
  position pill rolls its digits, the indicator pill travels, and the panel width
  morphs — all under the new MotionTokens.workspaceSwitchDuration. The indicator
  pills are also a control: tapping one jumps to that workspace with the same
  slide. The panel refreshes its cards when a window is closed from a card while
  it is open.
- The selected workspace card’s accent ring is no longer clipped. Scrolling the
  selected card into view used to align it to the strip edge, which pushed the
  card — and the 1.03 selection scale that grows it past its frame — into the
  ScrollView clip; it now centers (which clamps to the natural position for the
  first and last card), and the strip carries 12 pt of side padding so a resting
  card always has room for its scaled ring. The overflow edge fade is a fixed
  16 pt band instead of 4% of the panel, which used to swallow half of the first
  card and read as a cut-off border.
- The workspace bar’s placeholder and loading thumbnails no longer render as a
  solid block: a bare RoundedRectangle used as a view paints itself with the
  foreground style, which covered the intended translucent skeleton fill. They
  are filled explicitly now. (The Dock preview and the preview grid still carry
  the same pattern and need the same one-line fix.)
- The full-screen preview mode's panel is now 72% of the visible frame instead of
  filling it: with a full-screen image behind the panel, a panel that covered the
  screen would hide the very thing the mode exists for.
- Thumbnail capture no longer runs on the caller's thread. The CoreGraphics call
  can block for its 1.5 s timeout, which used to freeze the UI while a card asked
  for an image; captures now run on a dedicated work queue.
- The preview panel's size is derived from the target screen's visible frame instead
  of a fixed 800×500 pt, and the dismissal animation's zoom anchor is normalized
  against the panel's real size, so the panel collapses into the activated card at any
  panel size. The panel can no longer hang off a small display.
- Thumbnail captures are requested in display pixels per tier, with an
  aspect-preserving cap for the enlarged preview (2560×1600) so a 5K/6K display cannot
  push a single cached image past its tier's budget.
- Signing now defaults to ad-hoc across every target, so a fresh clone and CI
  build without an Apple Developer account. Pass
  `SIGN_IDENTITY="…"` to `make build` / `make dist` to sign for real.
- CI runs with least privilege (`contents: read`), cancels superseded runs,
  caches Swift Package Manager checkouts, and fails if build artifacts are
  tracked.
- Both workflows now run `./verify.sh` as a hard gate — CI before anything is
  generated, and the release job before the assets become public.
- The release job runs the unit test suite on the tagged commit before it
  builds, so a release can no longer ship an untested tree.
- The release tag filter is now the plain glob `v*`; the strict `vX.Y.Z`
  validation lives in the first step, where it produces a readable error.
- Homebrew bottles are cached in both workflows, so `brew install xcodegen` no
  longer re-downloads on every run.

### Fixed

- `CODE_OF_CONDUCT.md` pointed readers at "the contact address listed in
  SECURITY.md", but `SECURITY.md` carried no address at all. Both now name the
  maintainer address, so the enforcement path is reachable.
- `verify.sh` no longer flags that published contact address as a leak. Its
  personal-data heuristic matches consumer mail domains, which is exactly what
  the project now intends to publish; the one documented address is dropped by
  exact match, and every other address still fails the check.
- The Dock-hover preview could stay on screen until something else dismissed it
  (a card click, Escape) instead of disappearing when the pointer left the Dock.
  `DockPreviewPanel.show` refreshes the window list before it orders the panel
  on screen, and that Accessibility work can pump the run loop, so the monitor's
  50 ms poll tick could land while the panel was claimed but not yet visible. The
  tick read that in-flight presentation as a state desync and cleared
  `isShowing`/`currentIcon`, so the panel appeared with the monitor no longer
  tracking it and the "pointer left the Dock" path — gated on that flag — never
  scheduled a hide. The monitor now tracks the in-flight presentation explicitly
  and the panel reports when it has actually been ordered on screen, and
  dismissal follows the panel's real visibility instead of the flag, so a visible
  preview is always dismissed once the pointer leaves both the Dock and the
  panel. Both halves are covered by headless tests in `DockHoverMonitorTests`;
  the desync was caught twice in the 2026-10-09 logs.
- The workspace and preferences app pickers could not find most installed apps.
  Both lists were built from `NSWorkspace.shared.runningApplications` and dropped
  every `com.apple.*` bundle id, so an app that was installed but not running was
  simply absent, and no Apple app (Safari, Terminal, Xcode, Mail, …) could ever be
  added. A new `InstalledAppsService` enumerates the standard application
  directories (`/Applications`, `/System/Applications`, `~/Applications`, …), merges
  in anything running from elsewhere, and re-enumerates when apps launch or quit so
  the list cannot go stale behind an open window. On the development machine this
  goes from a couple of dozen running non-system apps to 427 installed apps, and
  both pickers now share one search predicate instead of carrying their own copy.
  Switchly itself is still never offered, and a `.app` with no bundle identifier —
  which cannot be launched by id — is still skipped. Display names that consist only
  of characters which render as nothing (Apple ships two such bundles,
  `com.apple.MediaRemoteUI` and its service, whose name is a single bidi mark) fall
  back to the next candidate instead of showing a blank row.
- A window whose CoreGraphics capture comes back blank — Electron apps such as
  Lark/Feishu do this — could never be previewed by the enlarged panel: the
  background preheat path had no ScreenCaptureKit fallback, so the cache never
  filled while the same window captured fine on demand, and the enlarged preview
  spun on its loading state forever. On-demand and background captures now share
  one pipeline (CoreGraphics with retries, then ScreenCaptureKit), and the
  enlarged preview reads the same cache the grid does. Verified against the
  running app: Feishu's window now captures through the fallback.
- A window that failed its first capture was never retried by the refresh timer.
  Window identity was recorded only when a capture succeeded, so the timer had
  nothing to rebuild it from and skipped that window indefinitely.
- An uncapturable window no longer reports "loading" forever. Views ask the
  service whether the entry is in its failure cooldown and show the app icon with
  "Preview unavailable" instead, then pick the window up again automatically once
  the cooldown expires.
- The exact same thumbnail interest was logged several times a second for every
  tier (about three lines per second of identical `count=0` entries). Only real
  changes are logged now.
- The thumbnail cache's byte limit now actually applies. Entries were stored without a
  cost, so `totalCostLimit` had no effect and only the entry count bounded memory —
  the documented 50 MB ceiling was inert.
- A failed thumbnail capture is reported to the UI, so a window that cannot be captured
  (no screen-recording grant, a blank/unrendered backing store, DRM content) falls back
  to the app icon instead of pulsing a loading skeleton forever.
- A partially configured signing setup (certificate without Apple ID
  credentials) now fails the release with an explicit message. Previously the
  notarization step was skipped silently, which produced a Developer ID signed
  but un-notarized build — blocked by Gatekeeper while no longer looking like
  an ordinary ad-hoc build.
- Window switching resolved the wrong window when several windows of an app
  share identical geometry. Resolution is now a closed loop: each candidate is
  raised and then verified against the CoreGraphics window order, falling back
  to the next candidate instead of silently failing.
- Z-order direction is now calibrated per application instead of assuming a
  single ordering. Chrome lists windows front-to-back while Feishu lists them
  back-to-front.
- Transparent same-size overlay surfaces (such as Electron apps' watermark
  widgets) are filtered out with a relative size threshold, so preview cards
  point at the real window.

## [1.0.0] - 2026-08-07

### Added

- Initial open-source release.
- Global shortcut that opens a preview panel with live thumbnails of open
  windows; click a card to switch to that window.
- Per-application shortcuts, with several apps allowed to share one shortcut.
- Dock-style workspace bar with hover preview and quick switching.
- Preview strategies: all windows, or configured apps only.
- Automatic switch when a targeted app exposes exactly one window.
- Background thumbnail pre-warming.
- Menu-bar-only app (`LSUIElement`); no Dock icon.
- Settings persisted to `UserDefaults` under `com.switchly.settings`, with
  backward-compatible reads of the legacy `com.windowsnap.settings` key.
- English and Simplified Chinese localizations.
- MIT license and privacy policy.

[Unreleased]: https://github.com/leungingit/switchly/compare/v1.4.3...HEAD
[1.4.3]: https://github.com/leungingit/switchly/releases/tag/v1.4.3
[1.4.2]: https://github.com/leungingit/switchly/releases/tag/v1.4.2
[1.4.1]: https://github.com/leungingit/switchly/releases/tag/v1.4.1
[1.4.0]: https://github.com/leungingit/switchly/releases/tag/v1.4.0
[1.3.0]: https://github.com/leungingit/switchly/releases/tag/v1.3.0
[1.2.1]: https://github.com/leungingit/switchly/releases/tag/v1.2.1
[1.2.0]: https://github.com/leungingit/switchly/releases/tag/v1.2.0
[1.1.2]: https://github.com/leungingit/switchly/releases/tag/v1.1.2
[1.1.1]: https://github.com/leungingit/switchly/releases/tag/v1.1.1
[1.1.0]: https://github.com/leungingit/switchly/releases/tag/v1.1.0
[1.0.0]: https://github.com/leungingit/switchly/releases/tag/v1.0.0
