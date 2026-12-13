# OpenBill

OpenBill 是一个面向多账户、多币种和卡间损耗场景的单用户记账应用。界面使用 SwiftUI，数据库使用内置 PostgreSQL；所有数据保存在本机，双击即可使用，无需预装数据库或其他运行时。

## 核心功能

- **总览**：收入、支出、结余、分类支出图表、账户余额分布和缺失汇率提示。
- **流水**：筛选、搜索、查看详情、确认入账和删除；转账会自动生成关联的「手续费与损耗」支出。
- **记一笔**：支出、收入、转账，支持多币种、实际到账额、手续费/损耗和凭证图片。
- **账户与分类**：多账户余额管理、账户归档、内置分类与自定义分类。
- **预算、借贷与周期账**：月度总预算和分类预算、借入/借出与还款登记、周期规则自动生成待确认流水。
- **多币种**：内置常用货币与 ISO 4217 货币表，支持任意两种货币之间的手工汇率。
- **AI 记账**：拖入账单文件，由 AI 整理成待审核流水；不确定的地方会先提问。
- **本地数据与备份**：数据库只监听本机，支持 CSV 导入/导出、SQL 备份与恢复。

## 系统要求

- macOS 14 Sonoma 或更高版本。
- Apple Silicon 为默认构建目标；Intel 通用包需要完整 Xcode，详见[构建与分发](docs/build-and-distribution.md)。
- 构建只需要 Command Line Tools；运行时无需安装 PostgreSQL。

## 快速开始

从源码构建并运行：

```bash
make native-app
open build/OpenBill.app
```

首次构建会自动下载内置 PostgreSQL 16 到 `vendor/postgres`。其他常用命令：

```bash
make native-test   # 运行 OpenBillCore 测试（会临时启动内置 PostgreSQL）
make native-dmg    # 生成 build/OpenBill.dmg
```

也可以直接调用 `scripts/` 下的脚本，详见[快速开始](docs/getting-started.md)和[构建与分发](docs/build-and-distribution.md)。

## 文档

| 文档 | 内容 |
| --- | --- |
| [快速开始](docs/getting-started.md) | 系统要求、构建、首次启动与数据目录 |
| [功能与使用](docs/features.md) | 各功能模块的详细说明 |
| [AI 记账](docs/ai-bookkeeping.md) | 支持的文件、端点配置、工具调用与隐私限制 |
| [多币种与汇率](docs/multi-currency.md) | 基准币种、账户币种、汇率折算规则 |
| [数据、备份与 CSV](docs/data-and-backup.md) | 数据文件、数据库安全、备份恢复与 CSV 格式 |
| [构建与分发](docs/build-and-distribution.md) | 构建脚本、通用包、签名、公证与 Gatekeeper |
| [配置项](docs/configuration.md) | 应用设置与环境变量 |
| [架构与开发](docs/architecture.md) | 代码结构、数据库生命周期、迁移与测试 |
| [FAQ](docs/faq.md) | 常见问题与排查 |

## 数据位置

应用数据默认位于 `~/Library/Application Support/OpenBill/`，包括数据库、凭证图片、备份、日志和本机凭据文件。数据库只监听 `127.0.0.1`，使用随机端口和随机密码。设置 →「数据与备份」可以立即备份、打开备份目录或从备份恢复。

完整的目录结构和恢复流程见[数据、备份与 CSV](docs/data-and-backup.md)。
