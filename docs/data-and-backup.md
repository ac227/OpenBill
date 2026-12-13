# 数据、备份与 CSV

## 数据目录

应用数据默认位于：

```
~/Library/Application Support/OpenBill/
├── pgdata/              # 内置 PostgreSQL 数据目录
├── receipts/            # 凭证图片
├── backups/             # 逻辑备份（自动备份保留最近 7 份）
├── logs/                # 数据库与应用日志
├── ai-credentials.json  # AI API Key（0600，仅在配置后存在）
└── credentials.json     # 随机数据库账号与密码（0600）
```

可以用 `OPENBILL_DATA_DIR` 覆盖数据目录，详见[配置项](configuration.md)。

## 数据库安全

- 数据库只监听 `127.0.0.1`。
- 使用随机端口和随机生成的账号密码。
- 凭据文件权限为 `0600`。
- 应用不提供远程访问，也不会把账本数据上传到 OpenBill 的服务器。

## 备份

- 备份是纯 SQL 文本，文件名形如 `openbill-YYYYMMDD-HHmmss.sql`，可以直接查看。
- 启动时如果距上次备份超过 24 小时，会自动创建备份并保留最近 7 份。
- 「设置 → 数据与备份 → 立即备份」可以手动创建备份。
- 「恢复备份」会先为当前账本创建一份安全备份，再在单个事务中清空并重放备份内容；恢复失败不会留下半恢复状态。
- 备份由应用自己生成，不依赖 `pg_dump`。

## CSV 导出

CSV 使用固定的 11 列格式：

| 列 | 含义 |
| --- | --- |
| `kind` | `income`、`expense` 或 `transfer` |
| `status` | `pending` 或 `confirmed` |
| `account` | 账户名称 |
| `destination_account` | 转入账户名称（仅转账） |
| `category` | 分类名称 |
| `amount` | 金额 |
| `destination_amount` | 实际到账金额（仅转账） |
| `currency` | 账户币种 |
| `destination_currency` | 转入账户币种（仅转账） |
| `occurred_at` | 发生时间（ISO 8601） |
| `note` | 备注 |

导出文件带 UTF-8 BOM，使用 CRLF 换行，可被常见表格软件直接打开。

## CSV 导入

- 导入文件必须是 UTF-8。
- 支持带引号字段、逗号转义和常见的换行符。
- 账户和分类按名称匹配现有数据。
- 找不到账户的行会被跳过，并在导入结果中列出原因；找不到分类时，该行仍会导入，但不关联分类。
- 转账的转入账户找不到时，该行会被跳过。
- 导入的流水在一个数据库事务中完成，整批成功或整批失败。
- 日期支持 ISO 8601 和 `yyyy-MM-dd`。

已有导出文件可以重新导入，列格式保持稳定。
