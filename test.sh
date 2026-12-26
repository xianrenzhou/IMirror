#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
. Tools/toolchain.sh
out="$mirrorBuildDir/tests-native"
mkdir -p "$out"
/usr/bin/python3 Tests/LocalizationTests.py

runMirrorTest() {
    local name="$1"
    shift
    xcrun clang "${objcFlags[@]}" -Werror "Tests/${name}Tests.m" -framework Foundation "$@" -o "$out/$name"
    "$out/$name"
}

swiftFlags=(-swift-version 6 -parse-as-library -warnings-as-errors)
xcrun clang "${objcFlags[@]}" -Werror -c Engine/Device/DeviceCommand.m -o "$out/DeviceCommand.o"
deviceSources=("$out/DeviceCommand.o" -import-objc-header Engine/MirrorBridge.h Sources/Device/DeviceProfile.swift Sources/Connection/Tunnel.swift Sources/Device/MirrorDeviceManager.swift)
xcrun swiftc "${swiftFlags[@]}" "${deviceSources[@]}" Sources/Connection/Wireless.swift Tests/DiscoveryTests.swift -o "$out/discovery"
env -u DEVELOPER_DIR -u SDKROOT "$out/discovery" "$@"
xcrun swiftc "${swiftFlags[@]}" -import-objc-header Engine/MirrorBridge.h Sources/Session/SessionPolicy.swift Sources/Connection/Handoff.swift Tests/SessionPolicyTests.swift -o "$out/session"
"$out/session"
xcrun swiftc "${swiftFlags[@]}" Sources/Device/DeviceReservations.swift Tests/DeviceReservationsTests.swift -o "$out/reservations"
"$out/reservations"
runMirrorTest DeviceCommand Engine/Device/DeviceCommand.m
runMirrorTest Geometry -framework CoreGraphics
runMirrorTest WindowPlacement -framework AppKit -framework ColorSync
runMirrorTest FrameCrop Engine/Media/FrameCrop.m -framework CoreGraphics -framework CoreVideo
runMirrorTest Rotation -framework CoreGraphics
runMirrorTest VideoOffer
runMirrorTest MediaFallback
runMirrorTest VideoMeter
for name in AudioPacket AudioContinuity; do
    xcrun clang -Wall -Werror -fsanitize=undefined -fno-sanitize-recover=all "Tests/${name}Tests.c" -o "$out/$name"
    "$out/$name"
done
runMirrorTest DeviceSound -framework AppKit
runMirrorTest AudioReport -lz
if [[ " $* " == *" --audio-output "* ]]; then
    runMirrorTest AudioRecovery -framework AudioToolbox -framework CoreAudio -lz
    "$out/AudioRecovery" wireless
fi
runMirrorTest USBAddress -framework IOKit
runMirrorTest InputQueue -fsanitize=undefined
sessionSources=(Engine/Input/ActionMacro.m Engine/Input/MacroStep.m Engine/Input/MacroShortcut.m Engine/Device/DeviceCommand.m Engine/Media/FrameCrop.m Engine/Media/MediaSession.m)
runMirrorTest InputSender "${sessionSources[@]}" Engine/Media/AudioPlayer.m "${engineFlags[@]}"
for name in PlaybackKey ControlRecovery Macro; do
    runMirrorTest "$name" "${sessionSources[@]}" "${engineFlags[@]}"
done
# Exercise the real app resource lookup without changing system preferences.
testApp="$out/LanguageTests.app/Contents"
mkdir -p "$testApp/MacOS" "$testApp/Resources"
cp Info.plist "$testApp/"
plutil -replace CFBundleIdentifier -string dev.localfirst.IMirrorLanguageTests "$testApp/Info.plist"
cp "$out/PlaybackKey" "$testApp/MacOS/IMirror"
cp -R Resources/*.lproj "$testApp/Resources/"
for language in en zh-Hans zh-Hant; do
    IMIRROR_TEST_LANGUAGE="$language" "$testApp/MacOS/IMirror" -AppleLanguages "($language)"
done
"$out/ControlRecovery" stalled
"$out/ControlRecovery" live
compileMirrorInterfaces "$out"
# Exercise the session coordinator and picker even in runs without hardware.
xcrun clang "${objcFlags[@]}" -Werror -fsyntax-only "${mirrorNativeSources[@]}"
xcrun swiftc "${swiftFlags[@]}" -I "$out" -import-objc-header Engine/MirrorBridge.h -typecheck "${mirrorSwiftSources[@]}"
xcrun swiftc "${swiftFlags[@]}" -I "$out" "${deviceFlags[@]}" "${deviceSources[@]}" Sources/Input/DeviceInput.swift Sources/Input/ButtonController.swift Tests/InputTests.swift -o "$out/hid"
"$out/hid"
