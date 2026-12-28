# Shelf

macOS 本地图书管理应用：记录藏书、从 NeoDB 抓取书目信息与封面（查不到时回退豆瓣）、按标签和状态筛选，数据全部保存在本机。

## 功能

- 藏书列表 / 网格双视图，支持按书名、作者、出版社、出版日期等字段排序（空值始终沉底）
- 必填字段仅书名 + 出版社，其余字段可选；支持工具书 / 教材标记、阅读状态、标签
- 按 ISBN 抓取书目信息与封面（支持 10/13 位 ISBN，限速请求）：优先使用 [NeoDB](https://neodb.social) 公开 API，查不到时回退豆瓣网页抓取
- 筛选与搜索：全部图书、阅读状态、标签、语言等
- 导出数据，以及 `.shelfbackup` 整库备份 / 恢复（合并或覆盖），自动备份滚动保留 10 份
- 借阅 / 到期提醒

## 系统要求

- macOS 14 及以上
- Swift 5.9 及以上（命令行工具链即可，无需 Xcode 工程）

## 构建

```bash
bash build.sh
```

脚本会读取 `Sources/Shelf/Version.swift` 中的版本号，编译 release 版本，组装 `dist/Shelf.app`，进行 ad-hoc 签名并生成 `dist/Shelf-<版本>.dmg`。

## 数据位置

数据保存在 `~/Library/Application Support/Shelf/`：

- `library.json`：书目数据
- `covers/`：封面缓存
- `backups/`：自动备份

应用不联网同步数据，也不收集任何遥测信息；仅在使用 ISBN 抓取功能时访问 NeoDB 的公开 API，NeoDB 查不到时访问豆瓣图书页面。书目数据主要来自 NeoDB（https://neodb.social），抓取后界面会给出对应条目的来源链接。

## 目录结构

```
Sources/Shelf/
  App/        应用状态与模型
  Models/     数据模型、排序、存储
  Services/   NeoDB / 豆瓣抓取、封面、备份、导出、提醒
  Utils/      HTML 解析（豆瓣备用源）
  Views/      SwiftUI 界面
Resources/    图标与 Info.plist
build.sh      构建与打包
make-dmg.sh   生成 DMG
```

## 许可证

[MIT](LICENSE)

