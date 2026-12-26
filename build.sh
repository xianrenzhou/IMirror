#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
. Tools/toolchain.sh
[[ "$(uname -m)" == arm64 ]]
artifacts="$mirrorBuildDir"
mkdir -p "$artifacts"
work=$(mktemp -d /private/tmp/iPadMirror-build.XXXXXX)
cleanup() {
    /usr/bin/python3 - "$work" <<'PY'
import shutil,sys
from pathlib import Path
p=Path(sys.argv[1])
if p.parent==Path("/private/tmp") and p.name.startswith("iPadMirror-build.") and not p.is_symlink():
    shutil.rmtree(p)
PY
}
trap cleanup EXIT
app="$work/IMirror.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Mirror.iconset"
cp -R Resources/*.lproj "$app/Contents/Resources/"
for strings in "$app"/Contents/Resources/*.lproj/*.strings; do plutil -lint "$strings"; done
cp Info.plist "$app/Contents/"
cp LICENSE Engine/LICENSE-ipb THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
# These are compile-time Swift ABI declarations only. The linked implementations
# are the Apple frameworks supplied by the installed developer runtime.
compileMirrorInterfaces "$work"
for source in "${mirrorNativeSources[@]}"; do
    object="${source##*/}"
    xcrun clang "${objcFlags[@]}" -c "$source" -o "$work/${object%.m}.o"
done
xcrun swiftc -swift-version 6 -parse-as-library -O -I "$work" -import-objc-header Engine/MirrorBridge.h \
    "${mirrorSwiftSources[@]}" "$work"/*.o "${engineFlags[@]}" -o "$app/Contents/MacOS/IMirror"
xcrun swift Tools/Icon.swift "$work/Mirror.iconset"
iconutil -c icns -o "$app/Contents/Resources/Mirror.icns" "$work/Mirror.iconset"
cp "$work/Mirror.iconset/icon_256x256.png" "$artifacts/Preview.png"
if [[ "${IMIRROR_AIRPLAY:-0}" == 1 ]]; then
    bash Extras/DirectReceiver/build.sh "$app/Contents/Helpers" "$work/DirectReceiver"
    mv "$app/Contents/Helpers/UxPlay-LICENSE" "$app/Contents/Resources/"
fi
codesign --force --sign - --options runtime --timestamp=none "$app"
codesign --verify --strict --deep "$app"
target="$artifacts/IMirror.app"
# Finder and File Provider can attach FinderInfo to a .app created in Documents.
# Install from the already verified temporary bundle, outside synced folders.
if [[ "${1:-}" == "--install" ]]; then
    target="/Applications/IMirror.app"
    if pgrep -x IMirror >/dev/null || pgrep -x iPadMirror >/dev/null || ps -axo comm | grep -q "^$target/Contents/Applications/DeviceHub.app/"; then
        echo '请先关闭所有正在运行的 IMirror 窗口，包括旧版本。' >&2
        exit 1
    fi
fi
existing="$target"
legacy="/Applications/iPad 镜像.app"
if [[ "${1:-}" == "--install" && -d "$legacy" && ! -e "$target" && ! -L "$target" ]]; then
    existing="$legacy"
fi
if [[ -e "$existing" || -L "$existing" ]]; then
    [[ ! -L "$existing" && -O "$existing" && $(plutil -extract CFBundleIdentifier raw "$existing/Contents/Info.plist") == dev.localfirst.iPadMirror ]]
    if [[ "${1:-}" == "--install" ]]; then
        # Dock bookmarks can follow the old .app into the backup folder.
        # Retain the installed directory and swap only its signed Contents.
        [[ -d "$existing/Contents" && ! -L "$existing/Contents" ]]
        codesign --verify --deep --strict "$existing"
        previous=$(mktemp -d /private/tmp/iPadMirror-previous.XXXXXX)/launcher.app
        mv "$app" "$previous"
        swapMirrorContents() {
            xcrun swift - "$existing/Contents" "$previous/Contents" <<'SWIFT'
import Darwin
let paths = CommandLine.arguments
if renamex_np(paths[1], paths[2], UInt32(RENAME_SWAP)) != 0 {
    perror("IMirror update")
    exit(1)
}
SWIFT
        }
        swapMirrorContents
        if ! codesign --verify --strict --deep "$existing" ||
            { [[ "$existing" != "$target" ]] && ! mv "$existing" "$target"; }; then
            swapMirrorContents
            exit 1
        fi
        printf '旧版本保留于 %s\n' "$previous"
        printf '已生成 %s\n' "$target"
        exit 0
    fi
    previous="$work/previous.app"
    mv "$existing" "$previous"
fi
if ! mv "$app" "$target"; then
    if [[ -n "${previous:-}" && ! -e "$existing" ]]; then mv "$previous" "$existing"; fi
    exit 1
fi
if [[ "${1:-}" == "--install" ]]; then
    codesign --verify --strict --deep "$target"
fi
printf '已生成 %s\n' "$target"
