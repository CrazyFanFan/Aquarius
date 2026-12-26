# 项目结构与命名

Aquarius 按功能组织 UI 和状态，将可复用组件、锁文件模型及系统能力单独放置。

| 目录 | 职责 |
| --- | --- |
| `Aquarius/App` | 应用入口、窗口状态、会话和用户偏好 |
| `Aquarius/Models` | Pod、Podfile.lock 数据结构与解析 |
| `Aquarius/Features/DependencyTree` | 依赖树状态、行快照、导航、列表和模块详情 |
| `Aquarius/Features/DependencyPaths` | 依赖路径分析及页面 |
| `Aquarius/Features/Podspec` | Podspec 加载、数据类型、预览和搜索 |
| `Aquarius/Features/FileLibrary` | 已打开文件列表、文件拖入和旧数据迁移 |
| `Aquarius/Features/Settings` | 设置页面和默认浏览选项 |
| `Aquarius/Infrastructure` | 剪贴板、文件授权、导出缓存和偏好编码 |
| `Aquarius/Shared` | 跨页面 View、文本匹配和语法高亮 |
| `Aquarius/Persistence` | SwiftData 书签及兼容旧 CoreData 数据的实现 |
| `Aquarius/Resources` | 本地化、图片和示例锁文件 |

## 命名约定

- 页面以 `View` 结尾，如 `DependencyTreeView`、`DependencyPathsView`；组件名称体现作用，如 `DependencyTreeToolbar`、`ModuleNameView`。
- 页面状态以 `Model` 结尾，缓存容器以 `Store` 结尾。`AppSettings` 保存用户偏好，`AppSession` 保存本次会话状态。
- 依赖方向使用 `dependencies` 和 `dependents`，方向选项为 `DependencyDirection`；内部判断使用 `isShowingDependents`。
- CocoaPods 子模块使用 `subspec`；显示开关为 `showsSubspecs`。树层级使用 `depth`。
- 排序使用 `TreeSortOrder / sortOrder`；版本信息为 `Pod.VersionInfo / versionInfo`。
- 行数据为 `DependencyTreeRow`，可见列表为 `visibleNodes`，用于 SwiftUI 比较的快照为 `DependencyTreeSnapshot`。
- 操作方法用动词明确目的，如 `toggleExpansion(node:)`、`startCopy(of:strategy:)`、`loadLockfile()`、`revealDirectory()`。
- 文件名与主要类型一致；扩展文件使用 `Type+Responsibility.swift`。跨页面代码不放入某个功能的目录。

## 兼容性边界

Swift 属性名与持久化名称分开处理。`@AppStorage` 中的旧 key、方向和排序的 `rawValue`、书签模型的类型和字段、CoreData schema、资源名称及导出文本格式保持兼容。未来需要修改这些存储名称时，应单独设计迁移。

`Aquarius/Aquarius.xcdatamodeld` 是 Xcode 当前引用的 CoreData 模型；`Persistence/Aquarius.xcdatamodeld` 保留历史模型文件，不加入编译。工程为代码目录使用文件系统同步分组，持久化与资源引用单独维护。

## 辅助窗口

Podspec 与依赖路径各使用一个独立的 SwiftUI `Window`，由 `ToolWindowStore` 保存明确打开的模块及来源。主列表的选中、搜索和显示方向不驱动窗口内容；再次点击查看操作时更新对应窗口。依赖路径持有打开时的 Pod 图数据，Podspec 保留缓存预览并异步刷新。

搜索和复制操作位于原生工具栏。窗口可移动、缩放，尺寸分别通过 `WindowLifecycleObserver` 保存；支持系统关闭按钮、`⌘W` 和 Escape。关闭时取消对应任务并释放请求，过期的 Podspec 加载结果不会更新已关闭或已切换的窗口。

辅助窗口只保留用户本次发起的模块请求，原生窗口禁用内容恢复，尺寸与位置仍独立保存。旧状态或窗口菜单打开了没有模块请求的辅助窗口时，页面会自动关闭它，避免重启后出现空的 Podspec 或依赖路径窗口；该处理兼容最低支持的 macOS 14。

依赖路径的模块搜索使用 SwiftUI `.searchable`，路径过滤和 Podspec 文内查找使用共享 `NativeSearchField`，保持两个搜索范围独立。原生搜索框负责外观、清除与输入；Podspec 额外处理 Return／Shift-Return 的匹配跳转。搜索框中已有内容时 Escape 先清除搜索，输入法组合文字时交由系统处理。

依赖关系页面默认展示完整关系网络，最短路径列表作为辅助视图。`DependencyGraphSnapshot` 保存关系子图的稳定模块名、原始边顺序、去重的直接邻接关系和循环组；`DependencyGraphLayout` 在可取消后台任务中计算固定布局，并通过不重叠的网格位置保证模块标签的间距。选中、Hover 与搜索定位不重新计算布局。图的构建和存储围绕节点与边，不枚举全量路径。

`DependencyGraphCanvas` 使用原生 `NSScrollView` 和单个绘图 View，支持双指滚动、捏合缩放、鼠标拖动、节点点击、完整名称提示与右键复制。默认保持可读尺度并聚焦引用最集中的模块；适应窗口用于总览，缩小时简化次要标签。画布在小于视口的方向居中，较大方向继续使用原生滚动范围；缩放和窗口调整共用这一边界规则。直接关联高亮，循环组以橙色显示。宽窗口提供右侧邻接模块详情，窄窗口通过信息按钮查看相同内容。图中选择独立于左侧目标模块，不改变正在分析的两端。

页面顶部将分层图、网络图、矩阵与最短路径作为四个并列选项；矩阵排序放在同一行。前三种展示共用图快照、搜索、选中模块和详情。图与矩阵间切换不改变正在分析的两端；最短路径继续按需加载。

“仅关联”筛选位于左侧候选模块列表顶部，固定在列表滚动区域外；窗口标题栏保留标题、复制和系统搜索，减少筛选按钮对长模块标题的空间挤占。筛选绑定与候选分组逻辑不变。

保存文件的书签解析与刷新分开：读取URL只解析，显式刷新在security scope内创建新书签，随后保存到原文件记录。刷新失败保留旧书签，读取URL不会继续重试刷新。再次打开同一文件会更新现有授权；树模型缓存同时核对书签数据，授权变化后重新加载。无法解析或读取保存文件时，页面提供“重新选择Podfile.lock”，由用户主动选择原路径或移动后的文件；不自动弹出授权窗口。新书签保存失败保留原记录并显示错误。

`DependencyLayeredLayout` 使用迭代 BFS 按起点最短距离分层，每个模块只出现一次，目标单独放在最后。每列最多28行，同层过多的节点分列排放；少量稳定的邻接重排减少连线交叉。原生画布绘制分层带、曲线和循环关系，层标题保持在可见区域上方。分层图与网络图各自缓存布局，通过布局ID更新原生几何与连线缓存，选择和hover不重新计算布局；两种图切换仍使用同一个原生文档。

矩阵行表示引用方，列表示被依赖方，两个轴始终使用相同顺序；可按唯一直接引用数量降序或模块名称排序。`DependencyMatrixLayout` 只保存实际依赖单元格和节点位置，重复边占一个格；排序和选中不改变原图及复制内容，不重新计算网络布局。

矩阵使用原生画布，按可见行绘制实际依赖。总览采用紧凑的编号刻度，放大到行列文字可读时显示模块名；固定标题区展示选中模块或 hover 的双方完整名称。行列标题置于缩放区域外，随滚动映射位置但保持文字尺寸，高亮宽度与实际单元格一致；点击标题选中该模块，点击单元格选中列模块，hover 展示双方及直接依赖关系。循环内部依赖使用橙色，空白对角格不额外描边。矩阵复用网络的原生缩放、拖动、定位与小画布居中规则。

矩阵的原生容器、行列标题与文档各自限制绘制范围，避免 SwiftUI 承载时标题背景覆盖画布或工具栏。适应窗口与定位等待子视图布局完成；标题密度改变视口尺寸时，按最终尺寸重新计算。原生验证包含真实 `NSHostingView` 承载及窗口调整的边界检查。

关系图复制按钮按“关系”和“模块”区分，分别复制完整子图中的有向边与排序模块名。最短路径视图保留原路径文本格式，只复制已加载的路径；其筛选仍在后台执行并校验路径修订号与搜索词。

最短路径仅在打开对应视图后计算前 20 条，保留 BFS 的路径长度与邻接顺序；通过父索引队列减少路径前缀数组。队列最多保存 50,000 个工作帧，超过后保留已发现的有序结果并明确提示计算上限，完整关系仍可在图中查看。切换目标或关闭窗口取消对应任务，旧请求不能覆盖新选择。页面已移除“加载全部路径”的无界计算与全量结果缓存。

辅助窗口的复制操作使用平铺的独立工具栏按钮，共用 `CopyToolbarButton` 的复制图标、短标签、hover 说明和无障碍名称。Podspec 按内容、路径和仓库区分；图视图按关系和模块区分，最短路径按路径和模块区分。路径按钮的 hover 明确只复制已加载的最短路径，模块按钮的 hover 明确复制已加载路径中的去重模块名。

Podspec 授权以实际文件目录为目标。`FileReadAccess` 校验目录覆盖范围和真实读取错误；锁文件所在目录仅在覆盖目标时使用。缺少权限时显示实际目录和授权按钮，系统文件选择窗口接受目标目录或其上级目录，拒绝无关目录。读取成功后保存目录书签，再次打开时优先复用覆盖目标的最具体授权；普通文件错误与权限不足分别处理。

`PodspecLookup` 按 `Podfile.lock` 的模块、版本和来源查找本地文件。默认查找 CocoaPods 标准 spec 仓库 `~/.cocoapods/repos`；lock 中的本地来源按锁文件所在目录解析。远程 spec 仓库按 Git remote 或目录名称匹配，支持普通版本目录与 CocoaPods 的 MD5 分层目录；不执行 Ruby、不下载远程文件、不递归扫描整个磁盘，也不内置某个项目或插件的缓存路径。

找不到 Podspec 时，页面展示 lock 记录的来源及实际检查的位置，分别标记位置不存在、未匹配、需要权限或读取失败。用户可以选择本地 Podspec，或添加当前项目的查找目录；支持平铺、`模块/版本`、`模块/来源/版本` 及标准 CocoaPods spec 目录结构。JSON 验证模块和版本，Ruby 仅验证可识别的字面量字段，不执行计算表达式。目录与文件授权书签按项目保存，文件选择另外按根模块和版本隔离；重复添加目录使用同一条记录，重新查找保持固定顺序，并在文件消失后清除过期预览。以上设置只影响 Aquarius 的 Podspec 预览。

查找失败页采用从顶部展开的页面布局：模块与版本、状态说明、来源与查找位置、处理操作依次排列。来源和位置共用信息面板，权限与读取失败以状态图标标识；重试位于模块标题右侧，添加目录作为主要操作。版本与位置数量复用主列表的标签样式，不使用整块居中的空状态布局。

`InformationPanelModifier` 统一预览、查找信息和依赖路径摘要的表面样式；`StatusBanner` 共用状态说明、完整详情、操作与关闭按钮。Podspec 读取失败和权限不足采用与查找失败一致的顶部状态布局，授权与查找流程仍由各自功能处理。

`DependencyCopyFeedback` 统一树列表与模块详情的复制结果展示。成功和取消仍使用 3 秒后消失的 Toast；文件导出与失败保留独立 banner，展示完整路径或错误原因以及打开、Finder 和关闭操作，不自动消失。详情栏的 banner 位于滚动内容顶部，模块概览保持固定，较长信息可随内容滚动；自动消失只清除对应来源和请求的简短反馈。复制策略、导出文本和剪贴板写入保持原有实现。

## 文件移动与历史

目录重组先用 `git mv` 单独暂存原始文件，再修改新路径中的内容。提交时将目录及工程引用调整、命名及组件拆分分为两笔提交，使第一笔能够保留完整的文件重命名关系。Git 根据内容相似度识别重命名；同一笔提交同时搬移和大幅拆分文件，可能显示为删除与新增。

## 验证

应用仍由 Xcode 构建。根目录 `Package.swift` 只为生产代码的树快照、剪贴板序列化与依赖路径算法提供测试入口。

```sh
xcodebuild -project Aquarius.xcodeproj -scheme Aquarius -configuration Debug \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
swift test --filter AquariusPerformanceTests
```

路径模型的无界面验证复用已构建的 Debug 模块，不启动应用窗口。完成上述构建后运行 `python3 Tests/run-dependency-path-checks.py <DerivedData路径>`，执行路径顺序、图的循环识别与布局、分层折列、矩阵排序与稀疏存储 XCTest，以及模型的按需路径、取消、反向关系、原生图与矩阵交互和内存检查。SwiftUI承载验证覆盖网络/分层切换时的原生缓存、点击命中与绘制边界。可在命令末尾追加图 JSON 路径，以实际节点和边验证；原生绘制只在内存中进行，不截屏或保存图片。

书签验证复用同一Debug模块：`python3 Tests/run-bookmark-checks.py <DerivedData路径>`。系统操作注入用于验证过期、授权失效和scope释放顺序；原生探针使用独立的内存SwiftData存储验证刷新保存和记录身份，不读取用户授权数据、不弹出权限面板。真实失效授权的恢复仍需通过App中的文件选择面板确认。

发布说明保存在 `Docs/Releases/`，对应 Git tag 命名。App 的 `MARKETING_VERSION` 保留产品版本，`CURRENT_PROJECT_VERSION` 在每轮 RC 递增。GitHub CI 在 main 和 develop 上使用 macOS 26 的稳定 Xcode，检查版本不低于 26.3，执行生产源码 XCTest 并构建 arm64/x86_64 Release 应用；CI 不创建 tag 或发布安装包。
