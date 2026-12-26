# IMirror 更新记录 · Changelog

[简体中文使用说明](README.md) · [English guide](README.en.md) · [GitHub Releases](https://github.com/xianrenzhou/IMirror/releases)

## v4.9.0 · Build 60 · 2026-12-27

[与 v4.2.0 比较 · Compare with v4.2.0](https://github.com/xianrenzhou/IMirror/compare/v4.2.0...v4.9.0)

### 简体中文

- 无线镜像遇到网络抖动时，自动增加最多 50 毫秒的画面缓冲。网络稳定后逐步减少缓冲。可按设备关闭，USB 连接不使用这项缓冲。
- 可录制和编辑操作宏，用单键或组合键触发，设置循环和随机偏移。支持宏组、分级开关和虚拟屏幕编辑，编辑时不会向设备发送操作。
- 将设备会话、输入、音视频和窗口管理拆分为独立模块，保留原有界面与操作方式。
- [直连版](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL.zip)附带独立的隔空播放直连（AWDL）接收器，支持记住配对、填入验证码和横屏视频比例适配。部分播放器只投放视频时，窗口会提示如何操作。标准安装包只包含 USB 和普通 Wi-Fi。另附[接收器对应源码与重建脚本](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL-Receiver-Source.tar.gz)。
- IMirror 原创代码采用 [MITNC-1.0](LICENSE)。历史 MIT 版本和第三方代码保留各自许可。详见[第三方声明](THIRD_PARTY_NOTICES.md)。

### English

- Adaptive Wi-Fi buffering absorbs up to 50 ms of video jitter and tapers off as the connection stabilizes. You can disable it per device. USB bypasses the buffer.
- Record and edit macros, assign a single key or a shortcut, and configure loops and random touch offsets. Organize macros into groups and enable them individually or by group. Edit on a virtual screen without sending input to the device.
- Device sessions, input, audio and video, and window management now have separate modules. The interface and controls are unchanged.
- The [AWDL download](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL.zip) includes the AirPlay Direct receiver. It supports saved pairing, code autofill and landscape video sizing. IMirror shows a notice when a player sends video without its controls. The standard download includes USB and regular Wi-Fi only. [Receiver source and relinking kit](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL-Receiver-Source.tar.gz).
- Original IMirror code uses [MITNC-1.0](LICENSE). Earlier MIT releases and third-party components retain their licenses. See [third-party notices](THIRD_PARTY_NOTICES.md).

## v4.2.0 · Build 48 · 2026-12-21

[中文及英文界面与双语使用说明 · Chinese and English interface and bilingual guides](https://github.com/xianrenzhou/IMirror/releases/tag/v4.2.0)

## v4.1.2 · Build 47 · 2026-12-21

[首次公开源码 · Initial public source release](https://github.com/xianrenzhou/IMirror/tree/v4.1.2)

## 版本规则 · Versioning

- 以 `Info.plist` 的版本号和递增的构建号为准。每次正式发布使用独立的 `vX.Y.Z` 附注标签，指向构建所用的提交。已发布的标签与安装包保留原样，修复另发新版本。
- Each release uses the version and increasing build number in `Info.plist`. An annotated `vX.Y.Z` tag identifies the source commit. Fixes ship under a new version so existing tags and downloads stay intact.
