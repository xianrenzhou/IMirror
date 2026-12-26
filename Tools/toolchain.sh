# Run from the project directory, including when building an exported source tree.
mirrorBuildDir="${IMIRROR_BUILD_DIR:-build}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export SDKROOT="$(xcrun --show-sdk-path)"
developerFrameworks=/Library/Developer/PrivateFrameworks
deviceFlags=(-F"$developerFrameworks" -F"$developerFrameworks/CoreDevice.framework/Frameworks"
    -framework CoreDevice -framework CoreDeviceUtilities -framework UniversalHID)
engineFlags=("${deviceFlags[@]}" -F/Library/Apple/System/Library/PrivateFrameworks
    -F"$SDKROOT/System/Library/PrivateFrameworks" -framework RemoteXPC -lz
    -framework AudioToolbox -framework CoreAudio -framework AVFoundation -framework CoreMedia
    -framework VideoToolbox -framework CoreVideo -framework QuartzCore -framework CoreImage -framework AppKit -framework Carbon -framework ColorSync -framework IOKit)
mirrorSwiftSources=(Sources/App.swift Sources/*/*.swift)
mirrorNativeSources=(Engine/*/*.m)
objcFlags=(-Os -fobjc-arc -fblocks -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations)
compileMirrorInterfaces() {
    local directory="$1" module
    for module in UniversalHID CoreDevice CoreDeviceUtilities; do
        xcrun swiftc -emit-module -enable-library-evolution -module-name "$module" "Interfaces/$module.swift" \
            -I "$directory" -emit-module-path "$directory/$module.swiftmodule"
    done
}
