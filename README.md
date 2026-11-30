# 家悦打印 iOS

自用的 iOS 打印客户端：从微信/文件 App 分享文件到本 App，直接提交到 NAS 上的打印服务（CUPS）。

## 功能

- 分享扩展：微信「用其他应用打开」→ 家悦打印，或系统分享面板
- App 内直接选文件（PDF / 图片 / Office 文档）
- 打印参数：份数、黑白/彩色、全部/奇数/偶数页、正序/倒序、页码范围、A4/Letter、纵向/横向
- 打印队列查看与取消
- 服务器地址 + 访问令牌，支持局域网与外网

## 构建

推送到 `main` 后，GitHub Actions 会自动用 macOS 构建**未签名**的 `HomePrint.ipa`（Artifact 里下载）。

## 安装（免费 Apple ID）

1. Windows 安装 [AltServer](https://altstore.io/)（需要 iTunes 和 iCloud）
2. 手机开启「开发者模式」（设置 → 隐私与安全性）
3. AltStore 里「My Apps → +」选择下载的 `HomePrint.ipa`，用你的 Apple ID 签名
4. 免费账号签名 **7 天过期**，AltStore 在同一 Wi-Fi 下会自动续签

或使用 [Sideloadly](https://sideloadly.io/) 直接拖入 ipa 签名安装。

## 首次配置

App「设置」里填：

- 服务器：`192.168.1.85:8090`（外网 `gogo564.x3322.net:8090`）
- 访问令牌：服务端 `config.php` 里的 `api_token`

分享扩展有独立设置，第一次使用时填一次即可。

## 双面打印

这台打印机不支持自动双面：

1. 先打「奇数页 + 倒序」
2. 整叠纸翻面放回
3. 再打「偶数页 + 正序」

## 服务端

依赖 NAS 上的 `print-api`（PHP），接口：

- `GET  /api.php?action=me`
- `POST /api.php?action=print`（multipart）
- `GET  /api.php?action=jobs`
- `POST /api.php?action=cancel`

所有请求需带 `X-Auth-Token`。
