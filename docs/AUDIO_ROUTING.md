# 镜像连接时的系统音频重定向

在 macOS 27.2、Xcode 27.3、iOS 27.2.1 的 USB iPhone 12 上，开启 IDAM 可以让手机停止外放，Mac 继续通过原镜像音频流播放。临时版基于 3.12.1，关掉了自动音量联动和设备音量快捷键。正式版未集成此功能。

## USB 真机对照测试

2026 年 12 月 20 日，使用同一台手机和同一临时版。全程只查看设备状态、媒体计数与画面尺寸，没有保存音视频。

| 阶段 | 系统与镜像状态 | 实际听感与操作 |
| --- | --- | --- |
| 开启前 | IDAM 关闭，原镜像正常接收非静音信号。 | 最初只有 Mac 出声。用户在手机上按一次音量加，确认两端都有声音后才开始对照。 |
| 开启后 | IDAM 回读为开启，Mac 新增 44.1 kHz 双声道 USB 输入。原镜像协商到 60 fps、60 Mbps 上限，收到横屏及竖屏画面。 | 用户确认只有 Mac 出声，镜像可暂停和继续播放。 |
| 关闭后 | 回读为关闭，新增的 USB 输入消失，同一临时版重新连上并收到非静音音频。 | 用户确认未再调音量，手机扬声器自动恢复，两个设备都出声。 |

开启期间约 30 秒的统计中，镜像解码了 3,000 个音频包，丢弃、缺包、解码错误和播放队列耗尽均为 0。新增 USB 输入在抽查时处于空闲状态。应用没有打开这个输入或请求麦克风权限，声音来自原有的 CoreDevice 播放通道。Mac 的默认输入、输出均保持内置设备，输出音量保持 6%。

两次设置请求都在读取回复时返回 `-256`，随后设备查询和 Mac 音频设备列表均印证了对应的切换。集成时应在切换后重新识别设备、读取实际配置，不能仅凭请求错误决定是否重发。Mac 的音频设备数字 ID 在切换后变化，不能跨切换缓存这个值。

测试结束后重新打开了正式版 3.12.1，确认 USB 画面和非静音音频正常，IDAM 保持关闭。正式版仍按原设置执行了一次自动静音。三轮测试都在切换路由前关闭对应镜像会话，未测试不断流热切换。

## 现有连接为何会短暂出声

[MediaNegotiation.inc](../Engine/Media/MediaNegotiation.inc) 请求系统音频流。[DeviceSound.inc](../Engine/Media/DeviceSound.inc) 等 Mac 能播放、设备已解锁且连续检测到声音后，才通过 [ButtonController.swift](../Sources/Input/ButtonController.swift) 发出音量和静音按键。此时设备已经开始播放。缩短检测时间只能缩短这段间隔。即使采用系统路由，若连接前手机已经在播放，切换完成前仍可能听到手机声音。应分别验收「先连接再播放」和「播放中连接」。

| 路径 | 已验证的结果 | 限制 |
| --- | --- | --- |
| CoreDevice 选择输出 | 设备声明 `com.apple.coredevice.feature.startaudiooutput`。只读 `devicectl device info audio` 返回错误 1001，明确不支持 `com.apple.coredevice.feature.audiooutput`。 | 这台设备可以发送音频流，无法通过该命令选择扬声器或读取系统音量。 |
| AVConference 协商 | 在 Mac 用两个本地实例模拟两端。模式 6、8、10 共 21 组协商，接收端修改静音参数后，发送端配置均保持默认值。 | 不证明真机的发送端行为，也没有排除其他协议。 |
| USB 音频与 MIDI（IDAM） | 用 libimobiledevice 切换已配对手机的 `com.apple.idamd`，通过系统自带的 MobileDevice 另行验证开关状态。 | 还需测试先连接再播放、直接拔线、异常退出、多设备和 iPad。 |
| 无线隔空播放 | iPhone 12 经 Wi-Fi 镜像时，Mac 出现隔空播放音频接收会话，但用户选中 Mac 后没有听到声音。 | 同期镜像发生一次控制错误并重连，未验证自动切换或多设备并发。 |

## 集成与回归测试建议

Apple 的[音频 MIDI 设置](https://support.apple.com/zh-cn/guide/audio-midi-setup/ams59f301fda/mac)支持接收 iOS 和 iPadOS 音频。[Ableton 的 USB 操作说明](https://help.ableton.com/hc/en-us/articles/209073129-Enabling-Audio-over-USB-in-iOS-devices)也要求应用选择对应的输入设备。自动开关可参考 [pymobiledevice3 的 IDAM 服务](https://github.com/doronz88/pymobiledevice3/blob/master/pymobiledevice3/services/idam.py)。这些资料只能证明存在音频输入通道。系统是否停止手机外放，需要单独确认。

1. 确认手机在内置扬声器播放普通媒体，保持较低但可听的音量。禁用镜像的全部音量联动。记录原 IDAM 状态、Mac 默认输入输出和目标设备标识。
2. 在媒体协商前启用 IDAM。允许 USB 设备重新枚举，重新核对同一台设备。先检查手机外放和原镜像音频流。如果手机已停声且镜像仍有声音，沿用原播放器，避免双重播放。
3. 若原音频流消失，单独验证指定的 USB 音频输入。只允许绑定到对应设备，不能退回系统默认麦克风或接力互通麦克风。若需要音频输入权限，先征得授权。检查采样率、声道、延迟和长时间同步。
4. 分别检查先连接再播放、播放中连接、关闭外放、退出、拔线切换无线。每项同时检查手机实际出声、Mac 出声、画面和触控。数字电平无法证明手机扬声器已经安静。
5. 只恢复本次由镜像更改的状态。如果用户原本启用了 IDAM，不能替用户关闭。异常退出、拔线和多个窗口都需按原设备标识核对归属。切换失败时避免叠加模拟按键。

## 无线方向

[Apple 自带的 iPhone 镜像](https://support.apple.com/zh-cn/120421)支持由 Mac 播放音频。本机该程序链接 ScreenContinuityServices，并带有系统专用的媒体权限。仅凭依赖关系无法确定其内部实现，也无法推断 CoreDevice 有相同能力。

### 2026 年 12 月 20 日纯无线测试

拔线后确认 iPhone 12 的连接为 `localNetwork`。设备仍仅声明 `startaudiooutput` 这一项音频能力，输出选择查询返回 1001。通过 CoreDevice 尝试只读访问 `com.apple.idamd` 和 `com.apple.idamd.shim.remote` 分别返回 1001 和 4000。libimobiledevice 仅按网络查找时未取得匹配的设备。首轮仅做查询，后续改用配对隧道实测了 IDAM 开关。

临时版只建立模式 5 的无线画面与控制连接，跳过原有的音频协商并禁用音量键联动。[工具栏](../Engine/UI/Toolbar.inc)在镜像播放器未启动时会显示带感叹号的扬声器，不能通过这个图标判断隔空播放的状态。按 [Apple 的隔空播放说明](https://support.apple.com/zh-cn/guide/mac-help/mchld7e543a0/mac)从设备端选择 Mac 后，系统记录到音频接收会话，但用户确认 Mac 没有出声。

19:39:12.419 镜像发生一次 [MirrorControlFailed](../Engine/Session/SessionResult.h)，19:39:20.218 重新收到画面，两者间隔 7.8 秒。这是重连耗时，无法用它推算音画延迟。错误详情被系统隐藏，无法确定具体触发原因。Mac 输出音量从 6% 变为 56%，测试程序未设置系统音量，变化原因未确认。

复查接收端日志。隔空播放的音频输出在 19:38:52 至 19:39:52 期间启动，配置为双声道 ALAC、44.1 kHz。120 条 `BufferedMSecs` 记录都是 0，未观察到缓冲的音频时长。仅凭这些记录无法定位无声的根因。

用户将输出切回 iPhone 后，已恢复正式版 3.12.1。无线首帧和镜像音频播放队列均恢复，首批 100 个音频包没有丢包或解码错误。用户随后确认在手机控制中心把媒体音量调到零时，Mac 仍能通过原镜像通道出声。

### 纯 Wi-Fi 下的 IDAM 开关实测

2026 年 12 月 20 日，在同一台已配对的 iPhone 12 上拔掉 USB，确认连接为 `localNetwork`。本次只测试能否让手机进入 IDAM，声音仍计划走现有无线镜像通道。苹果在 [WWDC 2015](https://nonstrict.eu/wwdcindex/wwdc2015/507/) 和 [WWDC 2017](https://nonstrict.eu/wwdcindex/wwdc2017/501/) 说明了 IDAM 的 USB 音频传输机制。

| 检查项 | 实测结果 |
| --- | --- |
| Mac 自带的 IDAM 选择器 | 在测试前和第二次请求等待期间均显示零台设备。 |
| 通过配对隧道查询 | 暂停镜像，使用 [pymobiledevice3](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/pymobiledevice3/services/idam.py#L13-L36) 11.78.1 的 `NativeRemotedTunnel` 核对目标。通过 `com.apple.idamd.shim.remote` 成功读到 `IDAM Configuration Active = false`。 |
| 请求开启 | 第一次调用在 16 秒的进程时限内未返回。第二次分开发送和接收，确认 Mac 完成了 `Set IDAM Configuration = true` 的写入，等待 36 秒未收到答复。没有收到明确的拒绝原因。 |
| 验证是否生效 | 第二次请求仍在等待时，另一个会话读到关闭。两轮请求结束后多次回读也都是关闭。Mac 的 Core Audio 设备数保持为 5，未观察到有线测试时新增的双声道输入。 |

这台手机可无线查询 IDAM，但本次未能无线启用。无法据此依靠 IDAM 在播放前让手机静音。本次没有在手机上安装应用，也没有测量手机扬声器是否短暂变化。该结论限于上述设备、系统版本和连接方式。

结束时再次确认 IDAM 处于原来的关闭状态。正式版 3.12.1 已通过 Wi-Fi 重新收到画面和非静音音频，首批 100 个音频包没有丢包或解码错误。重连后正式版按原设置发出一次自动静音请求。

### 无线控制接口

在同一台无线 iPhone 12 上直接请求了两种 CoreDevice 接口。只查询能力，未发送按键或写入音量。

- `HIDButton` 获取成功。[ButtonController.swift](../Sources/Input/ButtonController.swift) 使用 `sendCustomButton` 发送音量加、减、静音。静音键会反转状态，命令本身没有提供当前音量或静音状态。
- 获取 `AudioOutputCapability` 的实现时返回 `CoreDeviceError 1001`，错误明确指向 `com.apple.coredevice.feature.audiooutput`。框架中的 `currentVolume()` 和 `setVolume(to:)` 都依赖该接口。本次查询在获取接口时就被拒绝，没有调用写入方法。
- 在 Mac 本地模拟了 [HID 的 Volume 控件](https://usb.org/sites/default/files/hut1_2.pdf#page=139)。默认的消费者控制报告传递按键代码，自定义按钮报告传递按键与按下状态。把自定义音量滑块经 `HIDServiceDescriptor` 转回系统服务属性时，滑块报告定义没有保留。该实验未把虚拟设备注册到手机上，结论仅适用于测试的转换路径。

无线保留现有音频通道。直接调用设备端绝对音量接口仍不可用。控制中心音量条可作为后续研究对象，尚未验证自动识别、精确恢复和对画面操作的影响。

### 设备服务与开源实现复查

**结论**　这台无线 iPhone 12 能接收按键、向 Mac 发送音频。尚未找到在现有配对连接内直接读取、指定或恢复手机内置扬声器媒体音量的可用服务。不能由此推断所有系统版本或其他设备都不支持。

**设备端验证**　2026 年 12 月 20 日，iOS 27.2.1，Xcode 27.3，正式版 3.12.1 正在无线镜像。仅查询接口和服务状态，没有发送按键、设置音量、建立新配对或启动快捷指令。

1. 复查设备声明和 Swift 接口。手机声明了 `startaudiooutput`，没有声明 `audiooutput`。同一设备上成功获取 `HIDButton`，而获取 `AudioOutputCapability` 返回 1001。命令行帮助存在 `--volume`，不代表该设备实现了它。
2. 重新核对了已配对手机发布给 Mac 的远程服务目录。目录**确实包含** `com.apple.idamd.shim.remote`。此前 CoreDevice 返回失败，不能据此判断服务名不存在。这次通过系统的远程服务工具也没能建立该服务的只读会话，未发配置变更。[pymobiledevice3 的 IDAM 客户端](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/pymobiledevice3/services/idam.py#L6-L37)实现的是查询和切换 IDAM 配置，未提供媒体音量参数。
3. 目录中未看到名称明确标示 MediaRemote、音量或音频输出选择的服务。服务名不能穷尽某服务内部的全部功能。Mac 的 CoreAudio 当时只列出了移动设备的接力互通音频输入，没有对应的手机输出。Mac MediaRemote 框架中存在设置音量和静音的方法，测试进程未取得可用的共享输出上下文。未把 Mac 本身当成 iPhone 调用这些方法。

| 路径与代码证据 | 指令最终作用在哪里 | 对当前目标的意义 |
| --- | --- | --- |
| [pymobiledevice3](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/pymobiledevice3/cli/developer/core_device.py#L749-L769)、[ipb](https://github.com/ipbtools/ipb/blob/8c227a10710dad479852aa0203de729fed57471b/docs/protocol.md#L705-L714)、[Appium XCUITest](https://github.com/appium/appium-xcuitest-driver/blob/c1d75bc09edf2a2540a8f61e741cdba864e9dac3/lib/commands/iohid.ts#L20-L32)、[devicehub_rs](https://github.com/jkcoxson/devicehub_rs/blob/5bcd100281bd0afa56a139735f3bf1fa78caf3dd/src/mcp.rs#L428-L436) | 设备按钮或 HID 用法码。音量加、减分别为 0xE9、0xEA。 | 可沿用已有按钮实现。静音键是切换，无法指定最终状态。 |
| [go-ios SetMuteSwitch](https://github.com/danielpaulus/go-ios/blob/abba4dfcc5a0d8235ada81a720b586ede981cc70/ios/hid/button.go#L126-L155) | 模拟响铃与静音拨杆位置。 | 与媒体音量分开。未操作手机铃声。 |
| [pyatv 的 MRP 指令](https://github.com/postlund/pyatv/blob/b277a4c8222ecdcbaab8a24e3e713ca44765adb4/pyatv/protocols/mrp/messages.py#L206-L212)、[音量能力字段](https://github.com/postlund/pyatv/blob/b277a4c8222ecdcbaab8a24e3e713ca44765adb4/pyatv/protocols/mrp/protobuf/VolumeControlAvailabilityMessage.proto#L9-L23)、[Companion](https://github.com/postlund/pyatv/blob/b277a4c8222ecdcbaab8a24e3e713ca44765adb4/pyatv/protocols/companion/__init__.py#L461-L474) | MRP 需要可控输出设备的 UID 和音量能力。Companion 使用单独的已配对会话。 | 项目可向兼容接收端发指定音量。没有证据表明当前 CoreDevice 设备标识能代替播放设备 UID，或开发者配对能代替对应会话。[协议适用范围](https://pyatv.dev/documentation/protocols/) |
| [OwnTone 的 DACP](https://github.com/owntone/owntone-server/blob/dd958d2bff4bdc08dcae55bb6d46728e1b100327/src/httpd_dacp.c#L963-L984)、[libimobiledevice 通知代理](https://github.com/libimobiledevice/libimobiledevice/blob/d575e482df84eab43d84cbd8670e63892992bd20/src/notification_proxy.c#L206-L231) | DACP 调整对应播放会话的扬声器。通知代理的发通知操作只传递名称。 | 发现带有 `devicevolume` 的通知名不能证明可以携带一个目标音量值。 |
| [STM32 AMS](https://github.com/stm32-hotspot/STM32WBA-BLE-ANCS-AMS/blob/96710f1ef5973e72611d0f7031c6b567c9e8ef07/Projects/STM32WBA55G-DK1/Applications/BLE/BLE_ANCS_AMS_HeartRate/STM32_WPAN/App/ams_app.c#L245-L254)、[Espruino](https://github.com/espruino/Espruino/blob/1bc4ba13848e45c010261e36b713dac5d20d0b9c/targets/nrf5x/ble_ams_c/nrf_ble_ams_c.h#L147-L181) | [Apple Media Service](https://developer.apple.com/library/archive/documentation/CoreBluetooth/Reference/AppleMediaService_Reference/Appendix/Appendix.html) 有播放器音量属性，取值 0 到 1。公开遥控命令含音量加减。 | 需要独立的低功耗蓝牙连接。播放器音量不等于已验证的手机扬声器静音标志。未试蓝牙配对。 |
| [BlueZ AVRCP](https://github.com/bluez/bluez/blob/fc302ab6774cbf2ad20bd7a020bb0eff353863de/profiles/audio/avrcp.c#L4877-L4905)、[蓝牙 VCS](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/77401-VCS-html5/out/en/index-en.html) | 兼容的蓝牙音频端点能接收绝对音量，VCS 还定义了显式静音。 | 未确认 iPhone 内置扬声器会作为这类受控端点提供给 Mac。 |
| [Theos AVSystemController](https://github.com/theos/headers/blob/f714f5cdd37dd11af2597d3b60c7e9fa1d09faf0/Celestial/AVSystemController.h#L74-L83)、[react-native-volume-manager](https://github.com/hirbod/react-native-volume-manager/blob/c825487e9699dc2cced89240a7e36295d5d87206/ios/VolumeManager.m#L211-L236) | 前者是设备本地私有接口声明，后者在 iOS 进程里操作系统音量滑块。 | 可作为设备端辅助程序的研究方向。私有声明没有证明当前系统授权访问，也未验证后台可靠性。Apple 的 [outputVolume](https://developer.apple.com/documentation/avfaudio/avaudiosession/outputvolume) 是只读属性。 |
| [Apple Media Device 扩展](https://developer.apple.com/documentation/MediaDevice/creating-a-media-device-extension) | 让用户通过系统选择器选择外部播放设备，扩展负责接收设备的控制。 | 真正重定向的候选，需要 iOS 端扩展、对应授权和 Mac 接收端。不能直接在现有 Mac 程序里调用它来改手机音量。 |

**实现判断**　保留已有无线音频流。目标是首次播放前手机已经安静，因此等待首个有声包后再按键一定存在时间差。若坚持纯 Mac、后台操作、无快捷指令，本次没有证据支持同时实现零漏音和精确恢复。不要把收到控制请求或读取音频流当作静音成功的反馈。

**复测**　在 IMirror 工程目录执行 `python3 Tools/WirelessAudioCheck.py iPhone`，测试 iPad 时将参数改为 `iPad`。工具要求对应类型中恰好有一台已连接的无线配对设备，在临时目录编译只读查询，不输出设备标识。即使未来某系统支持读取，也不会自动写入。

## 3.12.2 播放队列耗尽后的恢复

在 3.12.1 的一次无线会话中，最长两包解码间隔约 815 毫秒。随后从第 2,000 到第 6,000 包，缺包计数保持 21，解码错误为零，入队时发现队列为空的次数从 614 增至 2,277。旧代码会对这些包重复执行 3 毫秒的淡入，单包本身只有 10 毫秒。该计数反映队列深度，不能直接当作听到的爆音次数。

本机用全零 PCM 每 10 毫秒送入一包，分三段共 510 包，段间各暂停约 815 毫秒。无线参数下旧版记录了 385 次空队列，新版为 2 次。USB 参数下从 381 次降至 2 次。新版两种配置均完成两次重新缓冲。随后在 iPhone 12 的无线会话中观察到约 221 毫秒间隔后的自动恢复，用户确认持续爆音消失。

## 复现只读检查

在 IMirror 工程目录运行。这两个工具使用本机私有框架，系统升级后需重新验证。它们均独立于正式应用，不录音也不启动镜像。

```sh
work=$(mktemp -d)
xcrun clang -Wall -Wextra -Werror -fobjc-arc -framework Foundation Tools/AudioRouteProbe.m -o "$work/probe"
"$work/probe"
```

输出左右分别为设置值和协商后的配置，RX 表示接收端，TX 表示发送端。`-` 是未主动设置，`!` 是框架判为无效。模式 6 使用当前镜像的原始选项。模式 8 为 RemoteDesktopSystemAudio，模式 10 为 NearbySystemAudio，后者显式指定发起方为接收端。三种模式各测默认一组，两端分别设置 `systemAudioCaptureMuteBehavior` 为 1、2、3 各三组。模式 10 的值 1 被标记为无效。数值本身不代表已确认的静音语义。

下列命令仅在恰好有一台已配对的 USB iPhone 或 iPad 时查询。标识仅用管道传递，工具不输出设备标识。

```sh
xcrun clang -Wall -Wextra -Werror -fobjc-arc -framework Foundation Tools/USBRouteStatus.m -o "$work/status"
xcrun devicectl list devices --quiet --timeout 6 --json-output - | python3 -c '
import json, sys
targets = []
for device in json.load(sys.stdin)["result"]["devices"]:
    c, h = device["connectionProperties"], device["hardwareProperties"]
    if c.get("transportType") == "wired" and c.get("pairingState") == "paired" and h.get("deviceType") in ("iPhone", "iPad"):
        targets.append(h["udid"])
if len(targets) != 1:
    sys.exit("需要且仅能有一台已配对的 USB 设备")
print(targets[0])
' | "$work/status"
```
