# IMirror

[简体中文](README.md) · **English** · [Source license MITNC-1.0](#license-and-credits)

Control your iPhone and iPad from a Mac with a mouse, trackpad and keyboard. Connect over USB or Wi-Fi, or open a separate window for each device. You don’t need to install an app on the phone or tablet.

**[Download IMirror 4.2.0](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-4.2.0.zip)**　[All releases](https://github.com/xianrenzhou/IMirror/releases)　[Checksums](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/SHA256SUMS)

[![IMirror demo showing two devices, the switch from USB to Wi-Fi, bitrate selection and typing in Notes](docs/media/IMirror-en.webp)](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-en.mp4)

[English video](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-en.mp4) · [中文宣传片](https://github.com/xianrenzhou/IMirror/releases/download/v4.2.0/IMirror-zh.mp4) · 33 seconds, 1080p, 60 fps, with music

The two-device view combines recordings from real devices. The wait after unplugging USB is shortened. The video simulates network lag and illustrates changing the bitrate.

[User guide](docs/USAGE.md) · [Architecture and tests](docs/ARCHITECTURE.md) · [Audio experiments](docs/AUDIO_ROUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) (in Chinese)

## Requirements

- An Apple silicon Mac with macOS 27 or later, full Xcode and its device support components.
- An iPhone or iPad with Developer Mode enabled, developer pairing complete, and support for CoreDevice mirroring and input services.
- Tested with macOS 27.2, Xcode 27.3, iOS 27.2.1 and iPadOS 27.3. Compatibility with other versions depends on private system interfaces.

## Installation and language

Download `IMirror-4.2.0.zip`, unzip it and drag IMirror to Applications. Close all mirror windows before updating. The app is ad hoc signed and has not been notarized by Apple. You can also build it locally.

IMirror follows your macOS language preferences at launch. It supports English, Simplified Chinese and Traditional Chinese. To choose a language just for IMirror, add it under **System Settings → General → Language & Region → Applications**, select the language, then quit and reopen all IMirror windows. This leaves the language on your iPhone or iPad unchanged.

## Connect a device

1. Unlock your device, connect it to the Mac over USB, trust the Mac and [complete developer pairing](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub/).
2. Launch IMirror. It connects automatically when only one device is ready. Hold Option while launching to show the device list.
3. For Wi-Fi, enable wireless debugging and connect both devices to the same local network. Wait a few seconds after the picture appears, then unplug USB. IMirror keeps the current stream if the tunnel stays active and reconnects otherwise.
4. Open **Controls → Video Bitrate** to choose a limit between 2 and 60 Mbps. Changing the limit briefly reconnects the device. Press ⇧⌘P to see the actual frame rate and bitrate.

Device addresses and window preferences stay on your Mac. Copy, paste and some iPhone text input use the clipboard. Enter sensitive information directly on your device. If it locks, unlock it there to resume.

## Macros (4.4.1)

Press **⇧⌘R** in the mirror window to record taps, holds, drags and scrolling. Press it again to save. Click **Set shortcut**, press a single key or key combination, then choose a repeat count or loop indefinitely. Click × to clear the binding. Shortcuts work only in the active mirror window. macOS can intercept some system shortcuts first. **Esc** stops playback. Uncheck **Macros → Show playback indicator for shortcuts** to hide the overlay during shortcut playback.

Choose **Macros → your macro → Edit actions…** in the Mac menu bar or click the circular play button on the floating bar. You can change timing, tap positions, drag endpoints, scroll amounts and keystrokes. You can also insert taps, duplicate, delete or reorder actions. Use **Edit macro…** to change the name, shortcut or loop settings.

Open the same app screen in the original orientation before playing. Macros use coordinates and cannot verify the frontmost app or screen. Keyboard recording requires a separate opt-in. Avoid sensitive input. Recordings stay on this Mac.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Open a new window | ⌘N |
| Switch devices | ⇧⌘D |
| Go to the Home Screen | ⇧⌘H |
| Toggle audio playback on Mac | ⇧⌘M |
| Show frame rate and bitrate | ⇧⌘P |
| Switch iPad keyboard | ⇧⌘I |

## Build locally

The scripts default to `/Applications/Xcode.app/Contents/Developer`. Set `DEVELOPER_DIR` to use another installation.

```sh
git clone https://github.com/xianrenzhou/IMirror.git
cd IMirror
./test.sh
./build.sh
open build/IMirror.app
```

Builds and tests write to `build/` by default. Set `IMIRROR_BUILD_DIR` to use a different directory. The default tests run without a device. Use `./test.sh --connected` to check paired devices and tunnels or `./test.sh --audio-output` to exercise the Mac playback queue with silent samples.

To install in `/Applications/IMirror.app`, close all mirror windows and run `./build.sh --install`. The installer checks the old app’s identifier and signature, keeps preferences and prints the temporary backup path.

## Project layout

| Directory | Purpose |
| --- | --- |
| [Sources](Sources) | Swift app entry point, device picker, connection monitoring, session control and input |
| [Engine](Engine) | Objective-C and C code for audio, video, windows, input queues and device commands |
| [Interfaces](Interfaces) | Compile-time Swift declarations for frameworks installed on the Mac |
| [Tools](Tools) | Compiler options, icon generator and standalone diagnostics |
| [Tests](Tests) | Regression tests for discovery, input, layout, transport and media |

## License and credits

Original IMirror work by **xianrenzhou** is available under [MIT + NO CLAUDE (MITNC-1.0)](LICENSE). This is a source-available license. Its exclusion of specific parties conflicts with [section 5 of the OSI Open Source Definition](https://opensource.org/osd).

- **Use and distribution.** Eligible users may use, modify, distribute and sell the work under the license. Retain the copyright and permission notices and carry section 2 forward in redistributions, sublicenses and derivative works.
- **Anthropic exclusion.** Section 2 grants no rights to Anthropic, its affiliates or the other parties it defines as excluded, including for crawling, training or evaluation. You may not sublicense or knowingly provide the work to those parties. Independent users may choose their tools for their own non-Anthropic purposes. That choice grants Anthropic no rights.
- **Earlier versions.** Material already published under MIT through [commit 9562c3e](https://github.com/xianrenzhou/IMirror/blob/9562c3e/LICENSE), including the 4.2.0 release, remains available under its original MIT terms.

Parts of the mirroring engine are adapted from [ipb 0.6.0](https://github.com/ipbtools/ipb/tree/8c227a10710dad479852aa0203de729fed57471b) by Borealin and the ipbtools contributors. The upstream code retains its [original MIT license](Engine/LICENSE-ipb). Include that notice when redistributing it. See [third-party notices](THIRD_PARTY_NOTICES.md).

IMirror is an independent project unaffiliated with Apple Inc. Private interfaces including CoreDevice, UniversalHID and RemoteXPC can change with system updates. IMirror does not include Apple frameworks, Device Hub or Xcode. Its license does not cover those components or third-party trademarks.
