# IMirror 4.1 架构

应用支持多个进程同时镜像，每个进程只运行一个原生会话。Swift 负责选设备和决定下次如何启动，Objective-C 负责单次镜像。两侧通过 [MirrorBridge.h](../Engine/MirrorBridge.h) 交接。

## iPhone 和 iPad 如何共用一套实现

[DeviceProfile.swift](../Sources/Device/DeviceProfile.swift) 描述设备标识、型号、系统、就绪状态和当前连接。两种设备共用发现、切换、重连、画面、音频、输入队列和窗口。新增设备差异时先修改 [DeviceCapabilities.h](../Engine/Device/DeviceCapabilities.h)，再让相关模块使用对应字段。硬件键盘和有线滚轮分别判断，修改一个策略不会改变另一个。设备图标与系统名称留在界面层使用的设备描述里。

| 行为 | iPhone | iPad |
| --- | --- | --- |
| 输入法 | Mac 端处理文字组合 | 设备端处理，连接时尝试挂接专用键盘 |
| 有线滚轮 | 兼容手势 | 带阶段的滚动事件 |
| 全屏旋转 | 识别播放器强制的界面方向 | 使用设备方向 |
| 外放联动 | 按设备保存 | 按设备保存，兼容旧版偏好 |

[MirrorSession.swift](../Sources/Session/MirrorSession.swift) 持有当前设备、隧道和输入服务，并管理监测、会话结束和重启决策。[MirrorSessionState.h](../Engine/Session/MirrorSessionState.h) 集中维护原生会话的设备、线路、输入、窗口、显示、帧缓冲、声音和性能计数。每个进程只创建一份状态，保留到进程结束，确保框架迟到的回调有稳定的存储。跨设备共享的是代码，各个窗口的发送队列、音频缓冲和计数器独立。

[DeviceCommand.m](../Engine/Device/DeviceCommand.m) 统一运行 CoreDevice 命令。设备发现每次单独查询，超时为 7 秒。当前会话的显示、锁屏状态与剪贴板共用串行命令队列，超时为 5 秒。两类调用均另设 1 秒的退出宽限。关闭镜像只取消当前控制客户端的请求。

[Transport.h](../Engine/Connection/Transport.h) 定义连接类型，界面文字只用于显示。[QualityPolicy.h](../Engine/Media/QualityPolicy.h) 定义 USB 和无线共用的七个码率档位。启动参数、协商和菜单都读取同一张表。新连接默认优先高清，持续卡顿时由用户决定是否切到流畅。

## 窗口和设备归属

- **切换设备**　默认在当前窗口检查新设备，成功后关闭原会话，通过 `execv` 重新载入程序。设备断线重连也只重启当前进程。旧的按键、手势和媒体数据不会传到新会话。
- **新窗口**　[MirrorWindows.swift](../Sources/UI/MirrorWindows.swift) 用 `NSWorkspace` 创建本应用的新实例，指定目标设备，并以原窗口的位置作为布局参考。原窗口不为新设备创建输入服务，也不等待新设备就绪。两个实例分别管理各自的媒体、键盘和重连流程。
- **窗口位置**　[WindowPlacement.h](../Engine/UI/WindowPlacement.h) 用设备 UUID 区分偏好键，记录窗口、显示器 UUID 和显示器边界。[MirrorWindow.inc](../Engine/UI/MirrorWindow.inc) 在布局稳定 300 毫秒后保存，进入全屏、最小化和关闭时立即保存普通窗口。恢复顺序为本次更新传递的窗口、设备记录、相邻窗口提示、屏幕居中。最终位置遵循悬浮栏留白和可见区域限制。
- **避免重复控制**　[DeviceReservations.swift](../Sources/Device/DeviceReservations.swift) 在当前用户的临时目录中为每个设备标识使用一个空文件。内核的记录锁决定占用方。列表用 `F_GETLK` 查询其他进程，实际连接前用非阻塞的 `F_SETLK` 确认独占。已有窗口时直接激活它。
- **重连与退出**　文件描述符默认在执行其他程序时关闭。原地重启仅保留目标设备的锁，并校验进程、设备和文件身份后接管。取消选择时释放临时占用，进程结束时由系统释放剩余锁。空文件可以复用，存在文件并不表示设备被占用。
- **连接切换**　[ConnectionMonitor.swift](../Sources/Connection/ConnectionMonitor.swift) 在本机检查媒体绑定的隧道接口，连续两次消失时通知引擎重连。[USBAddress.m](../Engine/Connection/USBAddress.m) 的 IOKit 插拔通知只触发加速查询，连接类型由 CoreDevice 对同一设备的就绪记录确认。[USBAddress.swift](../Sources/Connection/USBAddress.swift) 独立读取地址。[Handoff.swift](../Sources/Connection/Handoff.swift) 控制轮询节奏，[Handoff.inc](../Engine/Connection/Handoff.inc) 负责更新原生会话。若设备标识、隧道两端地址、接口名和索引均匹配，USB 和无线切换只更新连接标识与音频缓冲，复用视频配置、音频队列和输入通道。隧道消失或被替换时使用 `--handoff`，普通中断沿用 `--resume` 的重试限制。重启后优先查找原设备，复核刚发现的隧道接口，连接进度和画面共用同一窗口。9 秒后仍在搜索则恢复设备列表。

## 从启动到退出

1. [App.swift](../Sources/App.swift) 处理 USB 地址查询子进程入口，正常启动时交给 [DevicePicker.swift](../Sources/UI/DevicePicker.swift)。[SelectionView.swift](../Sources/UI/SelectionView.swift) 负责列表和编辑界面。选择器在主线程更新界面，用请求序号丢弃迟到的搜索结果。
2. [MirrorDeviceManager.swift](../Sources/Device/MirrorDeviceManager.swift) 核对配对状态、标识和隧道。[Wireless.swift](../Sources/Connection/Wireless.swift) 用已保存的地址辅助发现。切换设备时先核对目标，取消选择会保留原会话。
3. [MirrorSession.m](../Engine/Session/MirrorSession.m) 的 `MirrorRun` 读取屏幕信息和设备偏好，打开媒体会话，建立输入队列、窗口和定时器。Swift 在调用期间持有 [DeviceInput](../Sources/Input/DeviceInput.swift)，原生层只借用它。
4. 关闭时，`requestClose` 取消待执行的声音联动，结束手势并释放按键。`shutdownMirror` 等待设备命令和输入收尾，停止画面提交，关闭发送器和媒体，最后由 Swift 取消隧道监测、线路轮询和地址读取，再移除本次注册的键盘。
5. [SessionResult.h](../Engine/Session/SessionResult.h) 根据首帧、传输方式和发送超时判断能否重连。[SessionPolicy.swift](../Sources/Session/SessionPolicy.swift) 选择目标并限制重试。无线和 USB 都优先协商模式 7，高清启动失败可回退一次到模式 5，已建立的连接断开后只找回原设备。恢复连接后 30 秒内再次掉线会停下并提示用户。
6. [WirelessHealth.h](../Engine/Media/WirelessHealth.h) 复用视频计数器，检查最近 6 个约一秒的有效样本。每个样本接收速率至少 4 Mbps，其中至少 4 个样本（含最新一次）低于 25 帧且帧间隔达到 120 毫秒或整秒无帧，才建议切换。卡顿提示只用于无线高清。USB 和无线共用码率菜单，用户主动切换档位时通过 `--video-mbps` 重开并复核设备和档位，兼容旧参数 `--wireless-mbps`。该请求不会写入偏好设置。
7. [VideoOfferRate.h](../Engine/Media/VideoOfferRate.h) 仅在发出本次 USB 或无线视频协商请求前修改匹配的带宽配置，由框架重新生成提议。60 和 6 Mbps 使用各自的原生配置。音频和已建立的流不经过此调整。菜单按接收端协商完成后的上限标记当前档位。

## 多设备共用系统服务时的超时处理

设备进程各自独立，Mac 的 CoreDevice 服务仍由所有窗口共享。[MirrorDeviceManager.swift](../Sources/Device/MirrorDeviceManager.swift) 在后台读取目标设备的初始显示信息，成功后再次检查隧道。查询失败时沿用选择器的重试和取消流程。成功时将带有设备标识的只读结果传给原生会话，避免在主线程重复查询。

运行中，[ControlHealth.h](../Engine/Connection/ControlHealth.h) 按当前窗口的单调时钟记录显示查询连续失败的时间，同时检查视频帧和解码音频的到达时间。静音的音频包也有效。首次查询失败时，若上次确认解锁距本次查询开始不足 3 秒，且持续收到画面、没有待处理的旋转或异常几何，普通触控和硬件键盘可继续使用，最长 25 秒。画面停止更新达 1 秒或不符合上述条件时，结束手势并暂停新输入。剪贴板、旋转和音量联动仍需等待状态恢复。只重试读取操作，间隔依次为 350 毫秒、1 秒和 2 秒。至少失败两次，且查询连续失败与媒体停止均满 8 秒时，才按该设备的连接中断处理。会话从未解码过音频时，考虑静止画面，等待期限放宽至 20 秒。明确的发送错误、无效显示几何、隧道消失和首帧超时仍由各自的故障处理流程负责。

[ControlRecoveryTests.m](../Tests/ControlRecoveryTests.m) 用模拟时钟和控制服务驱动真实的串行队列和主线程回调，分别检查音频仍持续时的原地恢复、停止传输后的单设备重连和旋转指令不重放。

在同一隧道中切换线路时，前 4.5 秒观察会话内的音视频到达时间。此前收到过两种媒体，且两者都停顿超过 250 毫秒，才暂停新输入。恢复收包就解除这层暂停。普通状态下发送时限为 2 秒。线路切换时，正在进行的 HID 报告可以在原时限后额外等待最多 2.5 秒，实体按键保持原时限。等待期间不会重发。当输入队列已有至少 8 项时，允许同一手势的相邻移动采样用最新位置替换旧位置。起止事件、键盘、不同手势和不同滚动阶段始终分开。

## 修改入口

| 功能 | 实现 | 对应测试 |
| --- | --- | --- |
| 发现、无线地址和重连 | `Sources/Device/MirrorDeviceManager.swift`、`ConnectionMonitor.swift`、`Wireless.swift`、`Handoff.swift`、`Engine/Connection/USBAddress.m`、`SessionResult.h`、`Sources/Session/SessionPolicy.swift` | Discovery、DeviceCommand、USBAddress、SessionPolicy、VideoOffer |
| 多窗口和设备独占 | `Sources/UI/MirrorWindows.swift`、`Sources/Device/DeviceReservations.swift`、`MirrorWindow.inc`、`WindowPlacement.h` | DeviceReservations、WindowPlacement、PlaybackKey |
| 视频协商与降级 | `Engine/Media/MediaSession.m`、`MediaNegotiation.inc`、`VideoProfile.h`、`QualityPolicy.h` | VideoOffer、MediaFallback |
| 显示、旋转与统计 | `FramePipeline.inc`、`FrameCrop.m`、`Display.inc`、`Rotation.inc`、`MeterView.inc`、`WirelessHealth.h` | FrameCrop、Geometry、Rotation、VideoMeter、PlaybackKey |
| 音频解码与设备联动 | `AudioPlayer.m`、`AudioContinuity.h`、`AudioPolicy.h`、`DeviceSound.inc`、`Sources/Input/ButtonController.swift` | AudioPacket、AudioContinuity、AudioRecovery、AudioReport、DeviceSound、PlaybackKey |
| 菜单、提示、悬浮栏与快捷键 | `Commands.h`、`NoticeView.inc`、`FloatingBar.inc`、`WindowGeometry.h`、`Toolbar.inc`、`MirrorView.inc`、`MirrorWindow.inc` | PlaybackKey |
| 触控、键盘与剪贴板 | `PointerEvents.inc`、`KeyboardEvents.inc`、`InputQueue.h`、`InputLifecycle.inc`、`InputSender.inc`、`KeyboardSender.inc`、`Sources/Input/DeviceInput.swift` | InputQueue、InputSender、Input、Geometry |

Swift 文件位于 `Sources/`，原生文件位于 `Engine/`，两者按职责分目录。每个 `.m` 文件独立编译。`.inc` 文件由所属的 `.m` 引入，例如 `MediaNegotiation.inc` 随 `MediaSession.m` 编译，窗口、手势和键盘回调随 `MirrorSession.m` 编译并共享该会话的私有状态。新增独立算法可参考 [FrameCrop.h](../Engine/Media/FrameCrop.h)，让调用方传入数据和状态，测试无需启动镜像。

## 操作宏

[ActionMacro.m](../Engine/Input/ActionMacro.m) 只编码相对时间、归一化触摸和滚动，以及显式选择录制的设备键盘报告。主线程在 `submitEvent` 入队成功后记录，回放直接调用 `enqueueInput`，不会再次录入。每个文件单独原子替换，加载时验证格式、时间顺序、动作配对和边界。按设备 UUID 隔离目录，沿用原有的设备独占锁。

[MacroStep.m](../Engine/Input/MacroStep.m) 把触摸按下到抬起、滚动及惯性、按键按下到释放归为完整动作。[步骤编辑器](../Engine/UI/MacroStepEditor.inc) 使用独立副本，按录制时的方向显示坐标。保存时将等待时间和持续时间还原成事件时间线，转换回设备坐标，并复用录制文件的配对与边界检查。

[MacroController.inc](../Engine/Input/MacroController.inc) 在会话时钟上调度。只有输入队列空闲时才提交下一条动作，按新会话重新分配手势编号与键盘代数。停止时在队列锁内撤掉尚未取走的动作，保留必要的抬起事件。已经开始的同步 HID 调用不能取消。中断后不补发后续操作。[MacroMenu.inc](../Engine/UI/MacroMenu.inc) 为悬浮栏和主菜单提供同一套入口。快捷键触发只经过镜像视图。编辑时，[快捷键输入框](../Engine/UI/MacroShortcutField.inc) 仅在按下设置按钮后临时接收该弹窗的本地事件，不注册全局键盘监听。[MacroShortcut.m](../Engine/Input/MacroShortcut.m) 按 Mac 键码和修饰键匹配，单独的修饰键在松开时触发。读取旧文件时把首版预设编号转换为键码，保存时写入第 2 版格式。

## 线程和资源

- **视频**　媒体回调只保留最新一帧待显示的画面。帧、裁剪信息和截屏引用由同一把锁保护。主线程合并通知并提交画面，旧帧直接释放。iPhone 的显示和输入都以 `ipbInterfaceQuarter` 计算界面方向。只有界面发生旋转或显示几何变化时才结束现有手势并更新变换。仅传感器变化时不打断触控。
- **音频**　[MediaSession.m](../Engine/Media/MediaSession.m) 管理视频套接字和媒体服务。音频套接字传给 `mirrorAudioPrepare` 后由 [AudioPlayer.m](../Engine/Media/AudioPlayer.m) 负责关闭，包括初始化失败的情况。[AudioContinuity.h](../Engine/Media/AudioContinuity.h) 分开控制起播和队列容量，连续积压时将每包 480 个立体声采样帧缩到 478 或 476 帧。界面和联动逻辑读取计数与时间戳，播放缓冲留在播放器内部。每次建立会话都按设备偏好重新准备联动，等待解锁和持续声音。手动切换优先，自动按键最多尝试一次。
- **输入**　主线程生成事件，串行发送队列按顺序处理。队列最多等待 64 项，传输中的文本和排队的文本共用 2 MiB 预算。组合键、剪贴板交互和按键释放都结束后才取下一项。退出期间仍需处理主线程上的剪贴板回调，避免双方互相等待。

## 框架与协议

1. `Sources/Device/MirrorDeviceManager.swift` 从本机 CoreDevice 自带的 `devicectl` 读取设备列表，列出 iPhone 和 iPad 真机，仅允许已配对且就绪的设备进入镜像。打开前核对设备标识、现有隧道的 IPv6 地址和本机接口。USB 或无线隧道空闲时重新查询设备详情。程序不接收外部启动 URL，也不读取或保存配对密钥。
2. `Engine/Media/MediaSession.m` 通过 CoreDevice 的媒体服务为声音和画面协商同一个会话。AVConference 在本进程内解码，`Engine/Media/FramePipeline.inc` 在主线程用 AVSampleBufferDisplayLayer 显示最新画面。接收器在本进程中为 VCImageQueue 配置输出，没有向其他进程注入代码。设备方向和主屏尺寸由本机开发者服务定期查询。
3. `Engine/UI/DisplayGeometry.h` 与 `Engine/UI/Display.inc`、`Engine/Input/PointerEvents.inc` 分开计算视频旋转和触摸坐标。iPhone 12 的原生方向是 rot0，iPad mini 的原生方向是 rot270。以下以 iPad mini 为例。右横屏时视频要转 180°，触摸要从窗口坐标变换到设备竖屏坐标。两个变换混用会点到相邻区域。
4. `Sources/Input/DeviceInput.swift` 直接获取当前设备的 UniversalHIDService 和 HIDButton 实现。`Engine/Input/Reports.h` 负责触摸、键盘、指针和滚动数据。发送队列有长度和超时限制。焦点丢失、旋转或退出时会结束手势并释放按键。
5. `Interfaces/` 是从本机系统导出符号核对的 Swift 编译期接口，只生成模块声明。真正的实现由本机 Apple 框架提供。应用包不含 Device Hub、DeviceKit、Xcode 或系统组件安装包。仍需要已安装的 Apple 开发者运行组件。未在卸载 Xcode 后测试。
6. `Engine/Media/AudioPlayer.m` 仅接收配对隧道中所选设备的音频包。AudioToolbox 解码 48 kHz 双声道 AAC-ELD。USB 起播预缓冲约 60 毫秒，无线约 120 毫秒。实际播放延迟还取决于网络与 Mac 音频输出设备。队列耗尽或音频包缺失后，新数据用约 3 毫秒平滑接入。回报使用本次协商的接收端标识，启用音频失败时仍可尝试视频。数据格式参考 [idevice 媒体协商实现](https://docs.rs/idevice/latest/src/idevice/services/core_device/display_stream/negotiation.rs.html) 和 [devicehub_rs 的会话流程](https://github.com/jkcoxson/devicehub_rs/blob/5bcd100281bd0afa56a139735f3bf1fa78caf3dd/src/session.rs)，没有打包这两个项目或额外的音频运行库。
7. `Sources/Connection/USBAddress.swift` 和 `Engine/Connection/USBAddress.m` 在已配对的设备通过 USB 就绪时，用独立短时进程查询 Apple Instruments。先核对 Wi‑Fi 接口，再从系统连接元数据里选取该接口的本机 IPv4。只把四字节地址送回主进程，不保存连接列表、远端地址或流量内容。读取失败时稍后重试一次。没有额外的 Python 运行时或移动端程序。接口语义参见 [Instruments 设备信息](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/pymobiledevice3/services/dvt/instruments/device_info.py) 和 [网络接口事件](https://github.com/doronz88/pymobiledevice3/blob/b6e6fe98216c3c69542147ff49bf4a2027f5bd61/pymobiledevice3/services/dvt/instruments/network_monitor.py)。
8. `Sources/Connection/Wireless.swift` 使用 Bonjour 和 [RFC 6762 第 5.5 节](https://www.rfc-editor.org/rfc/rfc6762#section-5.5) 的直接单播查询。查询仅限同网段的私有或链路本地 IPv4 地址，排除本机、广播、回环和 VPN 接口。服务回复由系统解析，媒体仍走 Apple 的配对隧道。

这些接口是私有接口。macOS、iOS、iPadOS 或开发者组件升级后可能需要重新适配。此程序在本机临时签名，未公证。未实现 Apple 的远程解锁、跨设备通知或完整的连续互通协议。

## 验证

在 IMirror 工程目录运行 `./test.sh`。脚本对整个应用做编译检查。输入测试把真实队列接到模拟设备，裁剪测试使用合成像素缓冲，协商测试调用本机 Apple 框架。`./test.sh --connected` 会额外检查已连接设备的标识与开发者隧道，不发送按键。真实出声、触控落点和拔线切换仍需在设备上单独验证。

`./test.sh --audio-output` 使用本机 AudioQueue 播放全零采样，验证 USB 和无线两种缓冲配置。每次耗尽时，音频接收队列在所有缓冲归还后同步停止输出，按当前待播放包数重新起播。仅暂停会保留旧的播放时间线，可能立刻消耗新缓冲。测试连续触发两次耗尽，检查起播门槛、回调、静音增益和丢包计数。

构建、签名、安装及使用限制见 [README](../README.md)。编译参数和框架路径由 [Tools/toolchain.sh](../Tools/toolchain.sh) 统一管理。
