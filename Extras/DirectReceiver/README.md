# DirectReceiver

Independent macOS AirPlay receiver process built from [UxPlay](https://github.com/FDH2/UxPlay/tree/026f9ba0a59d41002958e32f594c50d4be12c687). The receiver sources and build glue in this directory are offered under GPL-3.0-only, separately from the main application. See COPYING. Upstream files retain their individual notices.

Build with Xcode, CMake, pkg-config, libplist and openssl@3. The build exports the pinned upstream tree into a temporary directory, applies the AWDL socket filter there and uses the library's standard PIN pairing. No GStreamer renderer is required. Set UXPLAY_SOURCE to an existing Git checkout containing the pinned revision for an offline build.

With Xcode and Homebrew installed, run these commands at the **IMirror repository root**. Omit `--install` to build without replacing the installed app.

    brew install cmake pkgconf libplist openssl@3
    IMIRROR_AIRPLAY=1 ./build.sh --install

The helper accepts a public service label and device family as two arguments. It reads no commands. Its parent holds stdin open until shutdown. Start it in a private directory (0700) dedicated to this device. The helper creates and reuses a local receiver ID and a UxPlay-managed receiver.pem with mode 0600. It checks returning clients against the public key in client.pub. The parent commits a PIN-authenticated registration only after the advertised device name and scoped video connection have been checked. Forgetting a pairing stops the helper before deleting these three files. Bonjour publishes on the ordinary and peer-to-peer interfaces. The control and video listeners accept only scoped link-local IPv6 connections on awdl0. The first peer is pinned for the lifetime of the process. Common Wi-Fi discovery alone does not indicate that a video session is direct.

The output is a sequence of eight-byte headers and binary payloads, intended for a private pipe. Byte zero is an ASCII packet type, byte one is its variant, the next two bytes are reserved and the final four bytes are the big-endian payload size. R indicates registration, P carries an ephemeral code for local display, N identifies the sender by name, K carries a new client public key from the UxPlay registration callback, D indicates a verified AWDL video socket. V carries an Annex B access unit (1 AVC, 2 HEVC), A an audio packet with its negotiated compression type, E an end reason. Never redirect this pipe to a log or file. The receiver does not handle input events, change volume, or retain PINs.

## IMirror 4.9.0 downloads

The standard ZIP omits the receiver. The [AWDL ZIP](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL.zip) contains it and its notices in `Contents/Resources/DirectReceiver-Notices`. See the [upstream disclaimer](https://github.com/FDH2/UxPlay/blob/026f9ba0a59d41002958e32f594c50d4be12c687/README.md#disclaimer) about a third-party FairPlay library.

For the published receiver, download the [corresponding source and relinking kit](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/IMirror-4.9.0-AWDL-Receiver-Source.tar.gz) and the [AWDL checksums](https://github.com/xianrenzhou/IMirror/releases/download/v4.9.0/SHA256SUMS-AWDL). The kit includes UxPlay, libplist 2.8.0, OpenSSL 3.6.5, notices and scripts. Follow the kit’s top-level README. Its `pkg-config` wrapper makes sure the headers match the selected library versions even when several OpenSSL versions are installed. The host’s MITNC restrictions do not apply to these materials.
