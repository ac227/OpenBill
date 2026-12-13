# 构建与分发

## 构建入口

在仓库根目录执行：

```bash
make native-app   # 构建 build/OpenBill.app
make native-dmg   # 构建 build/OpenBill.dmg
make native-test  # 运行 OpenBillCore 测试
```

`make native-app` 会调用 `scripts/build-app.sh`；该脚本会构建 Swift 包、复制内置 PostgreSQL、生成图标并签名。

## 脚本

| 脚本 | 作用 |
| --- | --- |
| `scripts/fetch-postgres.sh` | 从 Maven Central 下载 zonky 的 `embedded-postgres-binaries-darwin-arm64v8`（16.14.0），解压到 `vendor/postgres` |
| `scripts/build-app.sh` | 构建并组装 `build/OpenBill.app`，生成图标并做 ad-hoc 签名 |
| `scripts/build-dmg.sh` | 把 `.app` 和 Applications 快捷方式打包成 DMG |
| `scripts/make-icon.sh` | 调用 `make-icon.swift` 渲染图标并转换为 `.icns` |
| `scripts/make-icon.swift` | 绘制应用图标 |
| `scripts/notarize.sh` | Developer ID 签名、公证和 stapler 流程 |

`fetch-postgres.sh` 下载的发行包只包含服务端（`initdb`、`pg_ctl`、`postgres`），不包含 `psql`、`pg_dump` 等客户端工具。因此迁移、备份和恢复全部由 Swift 通过 PostgresNIO 完成。

## 通用包

默认构建当前 Mac 的架构。构建 arm64 + x86_64 通用包：

```bash
UNIVERSAL=1 ./scripts/build-app.sh
```

Command Line Tools 不包含 x86_64 的 Swift back-deploy 运行库；通用包需要安装完整 Xcode 才能成功链接。

## 签名

默认使用 ad-hoc 签名：

```bash
./scripts/build-app.sh
```

使用 Developer ID 证书签名：

```bash
CODESIGN_IDENTITY="Developer ID Application: …" ./scripts/build-app.sh
```

## 公证

`scripts/notarize.sh` 预留了签名、公证与 stapler 流程，需要 Apple Developer 账号。运行前设置：

```bash
export CODESIGN_IDENTITY="Developer ID Application: …"
export APPLE_ID="you@example.com"
export APPLE_TEAM_ID="TEAMID"
export APPLE_APP_PASSWORD="app-specific-password"
./scripts/notarize.sh
```

脚本会重新构建应用、用 hardened runtime 签名、生成 DMG、提交公证并 stapler。

## 分发给其他人

当前构建默认使用 ad-hoc 签名。把 DMG 发给别人后，如果 macOS 提示「无法验证开发者」：

- 右键点击 App →「打开」→ 再次确认；或
- 执行：

```bash
xattr -d com.apple.quarantine /Applications/OpenBill.app
```

拿到 Apple Developer 证书后，用 `scripts/notarize.sh` 完成 Developer ID 签名与公证，即可消除该提示。

## 构建产物

| 路径 | 内容 |
| --- | --- |
| `build/OpenBill.app` | 可运行的 macOS 应用 |
| `build/OpenBill.dmg` | 可分发的磁盘映像 |
| `build/dmg/` | DMG 暂存目录 |
| `vendor/postgres/` | 下载的内置 PostgreSQL |

`build/`、`vendor/` 和 `*.dmg` 已在 `.gitignore` 中忽略。
