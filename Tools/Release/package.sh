#!/bin/bash
# Build into a new directory. No installation, pairing, or access to user data.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir "${1:?Provide a new output directory}"
dist="$(cd "$1" && pwd)"
work=$(mktemp -d /private/tmp/IMirrorRelease.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
export MACOSX_DEPLOYMENT_TARGET=27.0
unset OPENSSL_PREFIX LIBPLIST_PREFIX
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
prefix="IMirror-$version"
kit="$prefix-AWDL-Receiver-Source"
mkdir "$work/archives"
while read -r digest name url; do
    [[ -n "$digest" && "$digest" != '#'* ]] || continue
    dest="$work/archives/$name"
    if [[ -n "${IMIRROR_SOURCE_CACHE:-}" && -f "$IMIRROR_SOURCE_CACHE/$name" ]]; then
        cp "$IMIRROR_SOURCE_CACHE/$name" "$dest"
    else
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --max-time 300 -o "$dest" "$url"
    fi
    printf '%s  %s\n' "$digest" "$dest" | shasum -a 256 -c -
done < Tools/Release/sources.lock

# Build the receiver from the very archive we ship, also exercising offline relinking.
python3 Extras/DirectReceiver/Release/prepare.py --archives "$work/archives" --output "$work/$kit"
COPYFILE_DISABLE=1 tar --no-mac-metadata --no-xattrs --uid 0 --gid 0 --uname root --gname wheel \
    -czf "$dist/$kit.tar.gz" -C "$work" "$kit"
mkdir "$work/verify"
tar -xzf "$dist/$kit.tar.gz" -C "$work/verify"
src="$work/verify/$kit"
RECEIVER_OUTPUT_DIR="$work/helper" bash "$src/rebuild.sh" > "$work/receiver.log" 2>&1 || {
    tail -60 "$work/receiver.log"
    exit 1
}
tail -6 "$work/receiver.log"

IMIRROR_BUILD_DIR="$work/standard" IMIRROR_AIRPLAY=0 bash build.sh
bash "$src/assemble.sh" "$work/standard/IMirror.app" "$work/helper/DirectReceiver" "$work/awdl"

archive_app() {
    local dir="$1" filename="$2" app="$work/check-$1/IMirror.app"
    ditto -c -k --keepParent --norsrc --noextattr --noqtn "$work/$dir/IMirror.app" "$dist/$filename"
    ditto -x -k "$dist/$filename" "$work/check-$dir"
    codesign --verify --deep --strict "$app"
    cmp Info.plist "$app/Contents/Info.plist"
    cmp LICENSE "$app/Contents/Resources/LICENSE"
    cmp Engine/LICENSE-ipb "$app/Contents/Resources/LICENSE-ipb"
    lipo "$app/Contents/MacOS/IMirror" -verify_arch arm64
}
archive_app standard "$prefix.zip"
archive_app awdl "$prefix-AWDL.zip"
test ! -e "$work/check-standard/IMirror.app/Contents/Helpers"
contents="$work/check-awdl/IMirror.app/Contents"
diff -qr "$src/Notices" "$contents/Resources/DirectReceiver-Notices"
helper="$contents/Helpers/DirectReceiver"
test -x "$helper"
codesign --verify --strict "$helper"
lipo "$helper" -verify_arch arm64
otool -L "$helper" | awk 'NR>1 && $1 !~ /^\/usr\/lib\// {print "Unexpected helper library", $1; exit 1}'
cd "$dist"
shasum -a 256 "$prefix.zip" > SHA256SUMS
shasum -a 256 "$prefix-AWDL.zip" "$kit.tar.gz" > SHA256SUMS-AWDL
shasum -a 256 -c SHA256SUMS SHA256SUMS-AWDL
