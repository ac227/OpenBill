# OpenBill 文档

本目录收录 OpenBill 原生 macOS 应用的详细文档。README 只保留项目简介、核心功能、快速开始和文档入口；具体用法、配置和设计说明按主题拆分如下。

| 文档 | 内容 |
| --- | --- |
| [快速开始](getting-started.md) | 系统要求、构建、首次启动、测试与数据目录 |
| [功能与使用](features.md) | 总览、流水、记账、账户、分类、预算、借贷、周期账和设置 |
| [AI 记账](ai-bookkeeping.md) | 支持的文件、端点配置、工具调用、隐私与限制 |
| [多币种与汇率](multi-currency.md) | 基准币种、账户币种、汇率记录和折算规则 |
| [数据、备份与 CSV](data-and-backup.md) | 数据文件、数据库安全、备份恢复、CSV 格式 |
| [构建与分发](build-and-distribution.md) | 构建脚本、通用包、签名、公证和 Gatekeeper |
| [配置项](configuration.md) | 应用设置、环境变量和本机凭据文件 |
| [架构与开发](architecture.md) | 代码结构、数据库生命周期、迁移、AI 管线和测试 |
| [FAQ](faq.md) | 常见问题与排查 |

## 文档约定

- 文档描述当前 `main` 分支上的原生 macOS 应用；实现细节以 `macos/` 下的源码为准。
- 命令默认在仓库根目录执行。
- 路径中的 `~` 指当前用户的主目录。
- 如果文档与代码不一致，请以代码为准并更新文档。

返回 [项目 README](../README.md)。
