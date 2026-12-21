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

依赖路径的模块搜索使用 SwiftUI `.searchable`，路径过滤和 Podspec 文内查找使用共享 `NativeSearchField`，保持两个搜索范围独立。原生搜索框负责外观、清除与输入；Podspec 额外处理 Return／Shift-Return 的匹配跳转。搜索框中已有内容时 Escape 先清除搜索，输入法组合文字时交由系统处理。

## 文件移动与历史

目录重组先用 `git mv` 单独暂存原始文件，再修改新路径中的内容。提交时将目录及工程引用调整、命名及组件拆分分为两笔提交，使第一笔能够保留完整的文件重命名关系。Git 根据内容相似度识别重命名；同一笔提交同时搬移和大幅拆分文件，可能显示为删除与新增。

## 验证

应用仍由 Xcode 构建。根目录 `Package.swift` 只为生产代码的树快照与剪贴板序列化提供测试入口。

```sh
xcodebuild -project Aquarius.xcodeproj -scheme Aquarius -configuration Debug \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
swift test --filter AquariusPerformanceTests
```
