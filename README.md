# IMirror

**简体中文** · [English](README.en.md) · [源码许可 MITNC-1.0](#许可与致谢)

在 Mac 上用鼠标、触控板和键盘操作 iPhone 与 iPad。可以用 USB 或同一局域网连接同一台设备，也可以给不同设备各开一个窗口。移动设备上无需安装配套 App。

**IMirror 4.9.0** 支持宏组、虚拟宏编辑和无线自适应缓冲。两个版本使用同一应用名称和设置，任选一个安装即可。

| 下载 Apple 芯片版 | 连接方式 | SHA-256 |
| --- | --- | --- |
| [标准版](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0.zip) | USB、标准 Wi-Fi | [校验值](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/SHA256SUMS) |
| [AWDL 直连版](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL.zip) | USB、标准 Wi-Fi、隔空播放直连 | [校验值](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/SHA256SUMS-AWDL) |

[最新正式版](https://github.com/xianrenzhou/IMirror/releases/latest) · [所有版本](https://github.com/xianrenzhou/IMirror/releases) · [更新记录](CHANGELOG.md) · [本地构建](#本地构建)

[![IMirror 中文演示，连接 iPad、同时控制两台设备、从 USB 切到 Wi-Fi、调整码率并在备忘录中输入](docs/media/IMirror-zh.webp)](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-zh.mp4)

[中文宣传片](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-zh.mp4) · [English video](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-en.mp4) · 33 秒，1080p，60 帧，含配乐

两台设备的实机画面经过合成。拔线后的等待时间已缩短，弱网卡顿和码率选择为操作示意。

[使用指南与快捷键](docs/USAGE.md) · [架构与测试](docs/ARCHITECTURE.md) · [自动构建与发布](docs/RELEASING.md) · [音频实验记录](docs/AUDIO_ROUTING.md) · [第三方声明](THIRD_PARTY_NOTICES.md)

## 使用条件

- Apple 芯片 Mac，macOS 27 或更高版本。需要完整的 Xcode 及其设备开发组件。
- iPhone 或 iPad 需要完成开发者配对、开启开发者模式，并支持 CoreDevice 镜像和输入服务。
- 实测环境为 macOS 27.2、Xcode 27.3、iOS 27.2.1 和 iPadOS 27.3。其他版本的兼容性取决于系统提供的私有接口。

## 安装和语言

可在终端输入 `shasum -a 256`，加一个空格，再把下载的 ZIP 拖入终端并按回车。将结果与上表校验文件中同名文件的值对照。解压后将 IMirror 拖入「应用程序」。更新前请关闭所有镜像窗口。应用使用本机临时签名，未经 Apple 公证。

IMirror 启动时按 macOS 的语言偏好显示简体中文、繁体中文或英文。要单独指定语言，请在「系统设置 → 通用 → 语言与地区 → 应用程序」中添加 IMirror 并选择语言，再退出并重新打开所有镜像窗口。移动设备的语言保持不变。

## 第一次连接

1. 解锁设备，用 USB 接到 Mac，在设备上确认信任并完成[开发者配对](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub/)。
2. 打开 IMirror。只有一台设备就绪时会自动连接，按住 Option 启动可打开设备列表。按 ⇧⌘D 切换设备，按 ⌘N 新开窗口。
3. 要切到无线，请先开启无线调试，让设备与 Mac 连接同一局域网。等镜像出现几秒，再拔掉 USB 线。原隧道可用时沿用当前流，否则会重连。
4. 在「控制 → 视频码率」选择 2 至 60 Mbps 的档位。按 ⇧⌘P 查看实时帧率和码率。切换档位会短暂重连。
5. 「控制 → 无线自适应缓冲」默认开启。无线画面到达不均匀时，最多预留 50 毫秒缓冲，稳定后逐步撤掉。可随时关闭以优先响应速度，开关按设备记忆，切回 USB 自动停用缓冲。

设备地址和窗口偏好保存在 Mac 上。主动复制、粘贴及部分 iPhone 输入会使用剪贴板。敏感信息请直接在设备上输入。锁定设备后需由本人解锁。

## 隔空播放直连（AWDL）

直连版已内置独立接收器，默认仍使用标准 Wi-Fi。标准版不含接收器。

[接收器对应源码与重建脚本](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL-Receiver-Source.tar.gz) · [构建说明](Extras/DirectReceiver/README.md) · [上游声明](https://github.com/FDH2/UxPlay/blob/026f9ba0a59d41002958e32f594c50d4be12c687/README.md#disclaimer)

接收器采用 GPL-3.0-only，主程序的 MITNC-1.0 条款不适用于接收器及其依赖。UxPlay 上游提示，其使用的第三方 FairPlay 库法律地位尚不明确。

1. 保持两端在同一局域网，按上面的步骤完成配对。在「控制 → 无线模式」选择「隔空播放直连 (AWDL)」。IMirror 按设备记住选择，切换无线模式会重新连接。
2. 在设备上打开「控制中心 → 屏幕镜像」，选择窗口中显示的 IMirror 和四位编号。首次连接需要配对。确认设备上的验证码输入框已打开且为空后，在 Mac 上点「自动填入验证码」，或用下方数字键手动输入。
3. 标为 AWDL 表示已验证直连视频通道。AirPlay 协商画质，键盘和触控仍走原有配对通道。等待超时、设备名称不匹配或接收器退出时，IMirror 会尝试返回标准 Wi-Fi。

IMirror 按设备保留接收器名称，将接收器身份和已验证的设备公钥保存在此 Mac 的 `~/Library/Application Support/IMirror/AirPlay/`。不保存四位验证码。若双方仍认可这次配对，重连时可省去输码。在「控制 → 无线模式 → 忘记隔空播放配对…」可移除当前设备的记录，不影响开发者配对。

直连会向设备请求 16:9 的外接屏幕，窗口按收到的画面比例显示。视频和主屏幕的比例可能不同。

部分 App 只向 Mac 投放视频，控件仍在 iPhone 或 iPad 上。检测到画面比例切到独立视频时，IMirror 会显示一次「APP 未适配完整镜像」提示，不打断播放。两边画面不同步时，请在设备上控制播放，或通过「控制 → 无线模式 → 标准 Wi-Fi」恢复完整界面。避免在视频上盲点或回放宏。

## 操作宏

在 Mac 菜单栏打开 **操作宏**。每台设备分别保存宏和开关。取消勾选「启用操作宏」会停止录制或回放，仍可整理和编辑。选择「新建宏组…」后，在已有宏下选择「移至宏组」。组和单个宏都有独立开关，关闭整组会保留各成员的原设置。解散组会把成员移到「未分组」。

**新建虚拟宏…** 可以直接在虚拟屏幕上点选位置、画滑动路线，或添加长按和按键。拖动标记可微调位置，按住 ⌥ 可在同一位置叠加操作。勾选「用当前画面做背景」可对照一帧静止画面，关闭编辑器后清除。编辑过程不会向设备发送操作。

**随机偏移** 按宏设置，默认关闭。滑块控制每次触摸的最大偏移半径，单位为设备上的点。同一次拖动的整条路径使用相同偏移。

在镜像窗口按 **⇧⌘R** 录制点击、长按、拖动和滚动，再按一次保存。点「设置快捷键」，直接按想用的单键或组合键，再设置重复次数或一直循环。点击快捷键旁的 × 可以清除绑定。按 **Esc** 停止回放。取消勾选「操作宏 → 快捷键触发时显示回放提示」，即可隐藏快捷键回放时的浮动提示。

在 Mac 菜单栏选择 **操作宏 → 宏名称 → 编辑操作…**，或点悬浮栏的圆形播放按钮。可以调整每一步的等待时间、时长和位置，修改拖动起终点、滚动幅度或按键，也能插入、复制、删除和调整顺序。选择「编辑宏…」可修改名称、触发键和循环设置。

回放前请在同一台设备上打开原来的 App 界面，保持相同屏幕方向。宏按坐标操作，无法判断前台 App 或页面是否正确。按键录制需要单独开启，请避开敏感输入。详见[使用指南](docs/USAGE.md#操作宏)。

## 常用快捷键

| 操作 | 快捷键 |
| --- | --- |
| 另开窗口 | ⌘N |
| 切换当前设备 | ⇧⌘D |
| 返回主屏幕 | ⇧⌘H |
| 开关 Mac 外放 | ⇧⌘M |
| 显示帧率和码率 | ⇧⌘P |
| 切换 iPad 输入法 | ⇧⌘I |

## 本地构建

脚本默认使用 `/Applications/Xcode.app/Contents/Developer`，其他路径可通过 `DEVELOPER_DIR` 指定。

```sh
git clone https://github.com/xianrenzhou/IMirror.git
cd IMirror
./test.sh
./build.sh
open build/IMirror.app
```

普通构建和测试默认只向工程中的 `build/` 输出。可用 `IMIRROR_BUILD_DIR` 指定其他目录。默认测试无需连接真机。可选的 `./test.sh --connected` 检查已配对设备和隧道，`./test.sh --audio-output` 在 Mac 上播放全零采样验证音频队列。

要安装到 `/Applications/IMirror.app`，请关闭所有镜像窗口后运行 `./build.sh --install`。更新时脚本会检查原应用的标识和签名，保留现有设置，并打印旧版临时备份位置。

## 代码结构

| 目录 | 内容 |
| --- | --- |
| [Sources](Sources) | Swift 应用入口、设备列表、连接监控、会话调度和输入服务 |
| [Engine](Engine) | Objective-C 与 C 实现的音视频、窗口、输入队列及设备控制 |
| [Interfaces](Interfaces) | 编译时使用的 Swift 接口声明，具体实现由本机框架提供 |
| [Tools](Tools) | 编译选项、图标绘制和独立诊断工具 |
| [Tests](Tests) | 连接、输入、布局、传输和媒体回归测试 |

## 许可与致谢

**xianrenzhou** 的 IMirror 原创部分采用 [MIT + NO CLAUDE（MITNC-1.0）](LICENSE)。源码公开可查。由于第 2 条排除了特定主体，该许可不符合 [OSI 开源定义第 5 条](https://opensource.org/osd)。

- **使用与分发**　未被排除的用户可按许可使用、修改、分发和商用。分发时须保留版权和许可声明，并让再分发、再许可及衍生作品继续受第 2 条约束。
- **Anthropic 相关限制**　Anthropic、其关联方及第 2 条列明的其他主体未获授权，不能依据本许可抓取本项目、训练模型或进行评测。用户不得向这些主体转授许可，或在明知对方身份的情况下向其提供本作品。独立用户为与 Anthropic 无关的自身目的使用本作品时，仍可自行选择工具。
- **历史版本**　截至 [提交 9562c3e](https://github.com/xianrenzhou/IMirror/blob/9562c3e/LICENSE) 已按 MIT 发布的内容（含 4.2.0 发行包）仍适用当时的 MIT 许可。

镜像引擎的部分代码改写自 [ipb 0.6.0](https://github.com/ipbtools/ipb/tree/8c227a10710dad479852aa0203de729fed57471b)。感谢 Borealin 和 ipbtools 贡献者。ipb 原有代码继续适用 [原始 MIT 许可](Engine/LICENSE-ipb)，分发时请一并保留。详见[第三方声明](THIRD_PARTY_NOTICES.md)。

IMirror 是独立项目，与 Apple Inc. 无隶属关系。应用依赖 CoreDevice、UniversalHID、RemoteXPC 等私有接口，系统升级可能导致功能失效。工程不附带 Apple 框架、Device Hub 或 Xcode。项目许可不涵盖这些组件或第三方商标。
