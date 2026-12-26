#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
. Tools/toolchain.sh
out="$mirrorBuildDir/tests-native"
mkdir -p "$out"
/usr/bin/python3 Tests/LocalizationTests.py
/usr/bin/python3 Tests/ArchitectureTests.py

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
xcrun swiftc "${swiftFlags[@]}" -import-objc-header Engine/MirrorBridge.h Sources/Session/{SessionPolicy,SessionPlan}.swift Sources/Connection/Handoff.swift Tests/SessionCoordinatorTests.swift -o "$out/coordinator"
"$out/coordinator"
xcrun swiftc "${swiftFlags[@]}" Sources/Device/DeviceReservations.swift Tests/DeviceReservationsTests.swift -o "$out/reservations"
"$out/reservations"
runMirrorTest DeviceCommand Engine/Device/DeviceCommand.m
runMirrorTest Geometry -framework CoreGraphics
runMirrorTest WindowPlacement -framework AppKit -framework ColorSync
runMirrorTest FrameCrop Engine/Media/FrameCrop.m -framework CoreGraphics -framework CoreVideo
runMirrorTest FramePacer -framework CoreMedia -framework CoreVideo -fsanitize=undefined
runMirrorTest Rotation -framework CoreGraphics
runMirrorTest VideoOffer
runMirrorTest MediaFallback
runMirrorTest VideoMeter
for name in AudioPacket AudioContinuity; do
    xcrun clang -Wall -Werror -fsanitize=undefined -fno-sanitize-recover=all "Tests/${name}Tests.c" -o "$out/$name"
    "$out/$name"
done
runMirrorTest DeviceSound Engine/Media/DeviceSound.m -framework AppKit
runMirrorTest AudioReport -lz
if [[ " $* " == *" --audio-output "* ]]; then
    runMirrorTest AudioRecovery -framework AudioToolbox -framework CoreAudio -lz
    "$out/AudioRecovery" wireless
fi
runMirrorTest USBAddress -framework IOKit
runMirrorTest InputQueue -fsanitize=undefined
runMirrorTest InputSender Engine/Input/{InputSender,InputLifecycle}.m Engine/Device/DeviceCommand.m -framework AppKit
runMirrorTest Handoff Engine/Connection/Handoff.m
runMirrorTest DirectSession Engine/AirPlay/DirectSession.m -framework CoreGraphics
runMirrorTest FrameBuffer Engine/Media/{FrameBuffer,FrameCrop}.m -framework CoreGraphics -framework CoreMedia -framework CoreVideo -fsanitize=undefined -fno-sanitize-recover=all
runMirrorTest MacroExecution Engine/Input/{MacroExecution,ActionMacro,MacroShortcut}.m -framework AppKit -framework Carbon -framework CoreGraphics -fsanitize=undefined -fno-sanitize-recover=all
runMirrorTest PlaybackDetection -framework CoreGraphics
runMirrorTest MacroGroup Engine/Input/{ActionMacro,MacroShortcut}.m -framework AppKit -framework Carbon
runMirrorTest MacroOffset Engine/Input/{ActionMacro,MacroShortcut}.m -framework AppKit -framework Carbon -framework CoreGraphics
for name in VirtualStep MacroCanvas; do
    runMirrorTest "$name" Engine/Input/{ActionMacro,MacroStep,MacroShortcut}.m -framework AppKit -framework Carbon -framework CoreGraphics
done
# Compile the same native components used by the application. Only the
# session shell and the low-level audio harness have white-box fixtures.
sessionSources=()
for source in "${mirrorNativeSources[@]}"; do
    case "$source" in
        Engine/Session/MirrorSession.m|Engine/Media/AudioPlayer.m) continue ;;
    esac
    object="$out/${source##*/}.o"
    xcrun clang "${objcFlags[@]}" -Werror -c "$source" -o "$object"
    sessionSources+=("$object")
done
runMirrorTest Direct "${sessionSources[@]}" Engine/Media/AudioPlayer.m "${engineFlags[@]}"
for name in PlaybackKey ControlRecovery Macro; do
    runMirrorTest "$name" "${sessionSources[@]}" "${engineFlags[@]}"
done
# Exercise the real app resource lookup without changing system preferences.
testApp="$out/LanguageTests.app/Contents"
mkdir -p "$testApp/MacOS" "$testApp/Resources"
cp Info.plist "$testApp/"
plutil -replace CFBundleIdentifier -string dev.localfirst.IMirrorLanguageTests "$testApp/Info.plist"
cp "$out/Direct" "$testApp/MacOS/IMirror"
cp -R Resources/*.lproj "$testApp/Resources/"
for language in zh-Hans zh-Hant en; do
    "$testApp/MacOS/IMirror" -AppleLanguages "($language)"
done
cp "$out/PlaybackKey" "$testApp/MacOS/IMirror"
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
