# 架构与开发

## 代码结构

应用代码位于 `macos/`，使用 SwiftPM 构建：

```
macos/
├── Package.swift
├── Resources/                 # Info.plist 和中英文 Localizable.strings
├── Sources/
│   ├── OpenBill/              # SwiftUI 应用、视图和 AppState
│   └── OpenBillCore/          # 数据库、模型、仓储、服务和 AI 管线
└── Tests/OpenBillCoreTests/   # Swift Testing 测试
```

`OpenBillCore` 是库目标，包含：

- `AppPaths`：数据目录布局和 `OPENBILL_DATA_DIR` 覆盖。
- `Database/`：PostgresNIO 连接、嵌入式 PostgreSQL 生命周期、迁移和 SQL 脚本拆分。
- `Models/`：账户、流水、预算、借贷、周期账、货币目录和本地化。
- `Repositories/LedgerStore`：所有账本读写操作。
- `Services/`：CSV、备份和凭证图片。
- `AI/`：文档提取、AI Agent、OpenAI 兼容客户端和 XLSX 读取。
- `Security/AICredentialStore`：AI API Key 的本机存储。

`OpenBill` 是可执行目标，包含 SwiftUI 界面和 `AppState` 生命周期。

## 数据库生命周期

1. `AppPaths.applicationSupport()` 解析数据目录并创建子目录。
2. `PostgresManager` 查找内置 `initdb`、`pg_ctl` 和 `postgres`。
3. 首次启动时执行 `initdb`，生成随机账号密码并写入 `credentials.json`。
4. 在 `127.0.0.1` 上选择随机端口启动 PostgreSQL，只监听本机。
5. `Database` 通过 PostgresNIO 建立连接。
6. `Migrations` 按文件名顺序执行尚未记录的迁移，每个迁移和它的 `schema_migrations` 记录在同一个事务中。
7. `AppState` 加载账本数据，生成到期的周期账流水，并按需自动备份。

## 迁移

迁移文件位于 `macos/Sources/OpenBillCore/Resources/migrations/`，通过 SwiftPM 资源复制进应用包。新增迁移时：

1. 添加按顺序命名的 `.sql` 文件，例如 `003_xxx.sql`。
2. 在 `Migrations` 中不需要额外注册；应用会读取目录并按文件名排序执行。
3. 每个迁移应可独立执行，并避免修改已发布的迁移文件。

## SQL 执行

内置 PostgreSQL 发行包不包含 `psql`，迁移和备份都通过 PostgresNIO 的扩展查询协议执行。由于该协议一次只接受一条语句，`SQLScript.split` 负责拆分 SQL 脚本，并保留字符串、标识符、注释和 dollar-quoted 块中的分号。

## 备份

内置发行包不包含 `pg_dump`，因此 `BackupService` 从活动表生成纯 SQL 逻辑备份。所有值写成带引号的文本字面量，恢复时由 PostgreSQL 转回原类型。恢复会在单个事务中清空并重放，失败不会留下半恢复状态。

## AI 管线

1. `DocumentExtractor` 读取 CSV、TXT、PDF、图片和 XLSX，提取文字或页面图片。
2. `AIAgent` 组织提示词和工具调用，处理提问、查询流水和提交流水。
3. `OpenAICompatibleClient` 调用用户配置的 OpenAI 兼容端点。
4. 端点不支持 tools 时，客户端降级为 JSON 模式。
5. 结果进入待审核状态，人工确认后才写入账本。

AI Key 保存在数据目录的 `ai-credentials.json`，权限 `0600`，不使用钥匙串。

## 本地化

- 代码中的中文字符串作为本地化 key。
- `macos/Resources/zh-Hans.lproj/Localizable.strings` 只包含说明，不覆盖源字符串。
- `macos/Resources/en.lproj/Localizable.strings` 提供英文翻译。
- 新增界面文案时，同步添加英文翻译；缺失时回退到中文源字符串。

## 测试

```bash
make native-test
# 或
cd macos && swift test
```

测试使用 Swift Testing，`TestFixture` 会为每个测试启动临时的内置 PostgreSQL 实例。覆盖范围包括账本操作、CSV 导入导出、备份恢复、货币目录和 AI 客户端逻辑。

## 常用命令

| 命令 | 作用 |
| --- | --- |
| `make native-app` | 构建 `.app` |
| `make native-dmg` | 构建 DMG |
| `make native-test` | 运行测试 |
| `swift build --package-path macos` | 只构建 Swift 包 |
| `swift test --package-path macos` | 只运行 Swift 测试 |

构建和分发细节见[构建与分发](build-and-distribution.md)。
