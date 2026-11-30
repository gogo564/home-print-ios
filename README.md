# 家悦打印 iOS

自用的 iOS 打印客户端，直接对接 NAS 上的 **CUPS Web（1180 端口）**，复用网页端的全部打印参数。

## 功能

- 分享扩展：微信「用其他应用打开」→ 家悦打印，或系统分享面板
- App 内直接选文件（PDF / 图片 / Office 文档）
- 参数与 1180 网页端一致：份数、彩色、单双面、全部/奇数/偶数页、奇偶页倒序、页码范围、纸张、方向、缩放、镜像
- Office/图片自动调用服务端 `/api/convert` 转 PDF
- 打印记录（`/api/print-records`）
- 服务器地址 + 用户名密码，局域网与外网均可

## 构建

推送到 `main` 后，GitHub Actions 用 `macos-latest` 构建**未签名**的 `HomePrint.ipa`（Artifact 下载）。

## 安装（免费 Apple ID）

1. Windows 安装 [Sideloadly](https://sideloadly.io/) 或 [AltServer](https://altstore.io/)
2. 手机开启「开发者模式」（设置 → 隐私与安全性）
3. 用 Apple ID 签名安装 `HomePrint.ipa`
4. 免费账号签名 **7 天过期**，AltStore 可在同一 Wi-Fi 下自动续签

## 首次配置

- 地址：`192.168.1.85:1180`（外网 `gogo564.x3322.net:1180`）
- 用户名 / 密码：1180 网页端登录账号
- 打印机：点「测试连接」会自动拉取打印机列表

分享扩展有独立设置，第一次分享时填一次即可（免费签名无法共享 App Group）。

## 接口（cups-web v0.1.9）

- `POST /api/login`（JSON，Cookie 会话）
- `GET  /api/session`
- `GET  /api/printers`
- `POST /api/convert`（multipart，file/orientation/paper_size → PDF）
- `POST /api/print`（multipart，file/printer/copies/color/duplex/orientation/paper_size/paper_type/print_scaling/page_range/page_set/mirror）
- `GET  /api/print-records`

`page_set` 取值：`all`、`odd`、`even`、`odd-reverse`、`even-reverse`。

## 双面说明

打印机自身不支持自动双面时，可在页面选项里选「奇数页 + 偶数页倒序」两趟打印，翻面后打偶数页。
