# IMirror 第三方声明

## 随代码分发的部分

[**ipb 0.6.0**](https://github.com/ipbtools/ipb/tree/8c227a10710dad479852aa0203de729fed57471b) · MIT

Copyright (c) 2026 Borealin and ipbtools contributors

上游提交为 `8c227a10710dad479852aa0203de729fed57471b`。IMirror 在本地改写了以下模块，并保留[原始版权和许可全文](https://github.com/ipbtools/ipb/blob/8c227a10710dad479852aa0203de729fed57471b/LICENSE)。

| 上游文件（位于 Sources） | IMirror 中对应的部分 |
| --- | --- |
| `mirror.m`、`video_stream.m` | `Engine/Session`、`Engine/Media`、`Engine/UI`、`Engine/Input` 中的会话、媒体传输、窗口与事件处理 |
| `device_control.h` | `Engine/Device/DeviceCommand.m` 中的设备命令调用 |
| `bounded_sender.h`、`keyboard_input.h` | `Engine/Input/BoundedSender.h`、`Engine/Input/KeyboardInput.h` |
| `display_geometry.h` | `Engine/UI/DisplayGeometry.h` 中的显示信息解析与坐标变换 |

IMirror 的原创部分采用 MITNC-1.0（`LicenseRef-MITNC-1.0`），见根目录的 `LICENSE`。ipb 原有代码继续适用上游 MIT 许可，见 `Engine/LICENSE-ipb`。构建时会把两份许可和本文件一起复制到 `IMirror.app/Contents/Resources/`，许可文件名分别为 `LICENSE` 和 `LICENSE-ipb`。

Original IMirror work is covered by MITNC-1.0 (`LICENSE`). The original ipb code remains under the upstream MIT license (`LICENSE-ipb` in the app bundle).

## 可选的独立接收器

[Extras/DirectReceiver](Extras/DirectReceiver/README.md) 中的接收器和构建脚本使用 [GPL-3.0-only](Extras/DirectReceiver/COPYING)。仅指定 `IMIRROR_AIRPLAY=1` 时构建。脚本取用 [UxPlay 的固定版本](https://github.com/FDH2/UxPlay/tree/026f9ba0a59d41002958e32f594c50d4be12c687)，在临时目录中加入 AWDL 接口检查，并链接本机的 libplist 和 OpenSSL libcrypto。各上游文件保留其原许可。此构建在应用资源中附带 `UxPlay-LICENSE`。发布含接收器的二进制包之前，应单独核对所有静态依赖、许可、对应源码及构建材料。

The optional DirectReceiver process uses UxPlay at the revision linked above, libplist and OpenSSL libcrypto. Its sources and build glue under `Extras/DirectReceiver` are GPL-3.0-only. Upstream licenses remain in effect. The default build omits the receiver.

## 协议资料与测试工具

下列项目用于核对协议字段、理解会话顺序或单独测试。当前应用不编译、链接、调用或随包分发它们。

- [idevice](https://docs.rs/idevice/latest/src/idevice/services/core_device/display_stream/negotiation.rs.html) 和 [devicehub_rs](https://github.com/jkcoxson/devicehub_rs/blob/5bcd100281bd0afa56a139735f3bf1fa78caf3dd/src/session.rs) 提供了媒体协商格式与音频会话的参考。
- [pymobiledevice3](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/LICENSE) 使用 GPLv3。工程参考过 Instruments 服务的选择器及事件字段，另在独立实验中使用过它的 IDAM 客户端。应用的 USB 地址查询由 Objective-C 调用本机 DTXConnectionServices 实现。

## 本机组件

应用使用 macOS 提供的系统库和框架，包括系统的 zlib。设备服务依赖本机安装的 Apple 开发者组件。`Interfaces/` 中的 Swift 声明供编译器使用。应用包不包含 Apple 的框架实现、开发者磁盘映像或开发工具。相关组件和商标仍受各自的许可和使用条款约束。
