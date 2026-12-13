# FAQ

## 打开应用时提示「无法验证开发者」怎么办？

当前构建默认使用 ad-hoc 签名。可以右键点击 App →「打开」→ 再次确认；或执行：

```bash
xattr -d com.apple.quarantine /Applications/OpenBill.app
```

拿到 Apple Developer 证书后，可以用 `scripts/notarize.sh` 完成 Developer ID 签名与公证。详见[构建与分发](build-and-distribution.md)。

## 首次构建为什么要下载 PostgreSQL？

应用使用内置 PostgreSQL，不依赖用户预装数据库。`scripts/fetch-postgres.sh` 会从 Maven Central 下载 zonky 的嵌入式发行包并解压到 `vendor/postgres`。下载完成后，后续构建会直接复用。

## 构建通用包失败怎么办？

`UNIVERSAL=1` 需要 x86_64 的 Swift back-deploy 运行库，Command Line Tools 不包含这些库。安装完整 Xcode 后再构建。

## 数据保存在哪里？

默认在 `~/Library/Application Support/OpenBill/`。可以用 `OPENBILL_DATA_DIR` 覆盖。目录结构和文件说明见[数据、备份与 CSV](data-and-backup.md)。

## 如何用临时数据测试？

直接运行应用二进制并传入环境变量：

```bash
OPENBILL_DATA_DIR=/tmp/openbill-test ./build/OpenBill.app/Contents/MacOS/OpenBill
```

这样不会改动真实账本。

## 总览里为什么有金额没有汇总？

可能是缺少外币到基准币种的汇率。应用不会把缺少汇率的币种错误相加，而是在总览中提示。到「设置 → 显示与货币 → 汇率」补录汇率即可，反向汇率也可以。详见[多币种与汇率](multi-currency.md)。

## AI 记账的 Key 存在哪里？

保存在数据目录的 `ai-credentials.json`，权限 `0600`。应用不使用钥匙串，因此重建 ad-hoc 签名的应用不会触发钥匙串授权窗口。

## AI 端点不支持 tools 怎么办？

客户端会自动降级为 JSON 模式，仍然可以整理账单。部分网关会返回 tools 不支持的错误，这属于预期降级路径。

## 为什么设置页警告 HTTP 端点？

远程 HTTP 会明文传输 API Key 和账单内容。建议使用 HTTPS，或使用本机/局域网地址。详见[AI 记账](ai-bookkeeping.md)。

## CSV 导入后少了行怎么办？

导入会按账户名称匹配现有账户。找不到账户的行会被跳过，并在导入结果中列出原因；转账的转入账户找不到时也会跳过。先创建对应账户，再重新导入。CSV 格式见[数据、备份与 CSV](data-and-backup.md)。

## 恢复备份会覆盖当前数据吗？

会。恢复前应用会先为当前账本创建一份安全备份，然后在单个事务中清空并重放备份内容。恢复失败不会留下半恢复状态。

## 数据库会暴露到网络吗？

不会。数据库只监听 `127.0.0.1`，使用随机端口和随机密码。

## 项目使用什么许可？

仓库当前未包含 `LICENSE` 文件。在补充明确的许可声明之前，请勿假定本项目可以再分发或用于衍生作品。
