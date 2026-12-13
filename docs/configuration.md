# 配置项

OpenBill 的配置分为应用内设置、环境变量和本机凭据文件三部分。

## 应用内设置

打开「设置」可以修改：

- **界面语言**：简体中文或 English，立即生效。
- **基准币种**：用于总览和报表汇总。
- **汇率**：任意两种货币之间的手工汇率。
- **AI 记账**：Base URL、模型、API Key、是否发送原始图片/PDF 页面。
- **数据与备份**：导出/导入 CSV、立即备份、恢复备份、打开备份目录。

这些设置保存在账本数据库的 `settings` 表中，随数据目录一起备份和恢复。

## 环境变量

| 变量 | 作用 | 默认值 |
| --- | --- | --- |
| `OPENBILL_DATA_DIR` | 覆盖应用数据目录 | `~/Library/Application Support/OpenBill` |
| `OPENBILL_PG_BIN` | 指定 PostgreSQL 二进制目录，主要用于开发排查 | 应用内置目录，其次检查 Homebrew 的 PostgreSQL 16–18 |

`OPENBILL_DATA_DIR` 和 `OPENBILL_PG_BIN` 在应用启动时读取。直接运行应用二进制时环境变量最可靠：

```bash
OPENBILL_DATA_DIR=/tmp/openbill-test ./build/OpenBill.app/Contents/MacOS/OpenBill
```

## 构建相关变量

| 变量 | 脚本 | 作用 |
| --- | --- | --- |
| `CONFIG` | `build-app.sh` | Swift 构建配置，默认 `release` |
| `UNIVERSAL` | `build-app.sh` | 设为 `1` 时构建 arm64 + x86_64 通用包 |
| `CODESIGN_IDENTITY` | `build-app.sh` | 签名证书；默认 ad-hoc（`-`） |
| `PG_VERSION` | `fetch-postgres.sh` | 下载的 PostgreSQL 版本，默认 `16.14.0` |
| `APPLE_ID` | `notarize.sh` | 公证使用的 Apple ID |
| `APPLE_TEAM_ID` | `notarize.sh` | Apple Developer Team ID |
| `APPLE_APP_PASSWORD` | `notarize.sh` | Apple ID 的 app-specific password |

## 本机凭据文件

| 文件 | 权限 | 内容 |
| --- | --- | --- |
| `credentials.json` | `0600` | 随机生成的数据库账号和密码 |
| `ai-credentials.json` | `0600` | AI API Key，仅在配置后存在 |

两个文件都位于数据目录根目录。AI Key 不使用钥匙串，因此 ad-hoc 签名的应用重建后不会触发钥匙串授权窗口。

## 数据目录

数据目录结构和备份说明见[数据、备份与 CSV](data-and-backup.md)。
