# 快速开始

## 系统要求

- macOS 14 Sonoma 或更高版本。
- 构建需要 Command Line Tools（无需完整 Xcode）。
- 默认构建 Apple Silicon（arm64）版本；Intel 或通用包需要完整 Xcode，见[构建与分发](build-and-distribution.md)。
- 运行时不需要预装 PostgreSQL 或其他运行时。

## 从源码构建

在仓库根目录执行：

```bash
make native-app
```

该命令会：

1. 调用 `scripts/fetch-postgres.sh`，在缺少 `vendor/postgres` 时下载内置 PostgreSQL 16。
2. 使用 SwiftPM 构建 `macos/` 下的包。
3. 调用 `scripts/build-app.sh` 组装 `build/OpenBill.app`，生成图标并做 ad-hoc 签名。

构建完成后启动应用：

```bash
open build/OpenBill.app
```

生成 DMG：

```bash
make native-dmg
```

产物位于 `build/OpenBill.dmg`。

## 首次启动

首次启动时，应用会：

1. 在数据目录下创建 `pgdata/`、`receipts/`、`backups/` 和 `logs/`。
2. 如果数据库尚未初始化，调用内置 `initdb` 创建数据目录，并生成随机数据库账号和密码。
3. 在 `127.0.0.1` 上选择一个随机端口启动内置 PostgreSQL。
4. 执行尚未应用的数据库迁移。
5. 生成到期的周期账待确认流水。
6. 如果距上次备份超过 24 小时，自动创建一次备份并保留最近 7 份。

数据库凭据写入数据目录的 `credentials.json`（权限 `0600`）。应用不会连接外部数据库，也不会把账本数据上传到 OpenBill 的服务器。

## 运行测试

```bash
make native-test
```

测试会临时启动内置 PostgreSQL，覆盖账本操作、CSV、备份、货币目录和 AI 相关逻辑。也可以直接运行：

```bash
cd macos && swift test
```

## 使用临时数据目录

测试或排查问题时，可以用 `OPENBILL_DATA_DIR` 指向一个临时目录。直接运行应用二进制，环境变量才能可靠传入：

```bash
OPENBILL_DATA_DIR=/tmp/openbill-test ./build/OpenBill.app/Contents/MacOS/OpenBill
```

不设置时，数据目录为：

```
~/Library/Application Support/OpenBill/
```

## 切换界面语言

打开「设置 → 显示与货币 → 界面语言」，可在简体中文和 English 之间切换。语言选择会立即生效。

## 下一步

- 了解各功能模块：[功能与使用](features.md)
- 配置 AI 记账：[AI 记账](ai-bookkeeping.md)
- 管理多币种和汇率：[多币种与汇率](multi-currency.md)
- 备份、恢复或导入 CSV：[数据、备份与 CSV](data-and-backup.md)
