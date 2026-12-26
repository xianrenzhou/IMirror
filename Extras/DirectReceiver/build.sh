#!/bin/bash
# Build the independent receiver in a private staging directory. No installed
# UxPlay settings, pairings or source trees are read or modified.
set -euo pipefail
cd "$(dirname "$0")"
dest="$1"
src="$2"
commit=026f9ba0a59d41002958e32f594c50d4be12c687
mkdir -p "$src" "$dest"
if [[ -z "${UXPLAY_SOURCE:-}" ]]; then
    git init -q "$src/upstream"
    git -C "$src/upstream" fetch -q --depth 1 https://github.com/FDH2/UxPlay.git "$commit"
    UXPLAY_SOURCE="$src/upstream"
fi
git -C "$UXPLAY_SOURCE" archive "$commit" lib LICENSE | tar -xf - -C "$src"
cp CMakeLists.txt receiver.c "$src/"
# Limit both TCP acceptors to an AWDL peer before any protocol parsing.
python3 scope.py "$src/lib"
brewroot=$(brew --prefix)
crypto=$(brew --prefix openssl@3)
plist=$(brew --prefix libplist)
export PKG_CONFIG_PATH="$crypto/lib/pkgconfig:$plist/lib/pkgconfig:$brewroot/lib/pkgconfig"
cmake -S "$src" -B "$src/out" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_BUILD_TYPE=Release -DPKG_CONFIG_USE_CMAKE_PREFIX_PATH=FALSE -DCMAKE_C_FLAGS="-I$crypto/include" \
    -DCMAKE_PREFIX_PATH="$crypto;$plist;$brewroot" -DLIBCRYPTO="$crypto/lib/libcrypto.a" \
    -DLIBPLIST="$plist/lib/libplist-2.0.a"
cmake --build "$src/out" --parallel 6
cp "$src/out/DirectReceiver" "$dest/"
cp "$src/LICENSE" "$dest/UxPlay-LICENSE"
codesign --force --sign - --options runtime --timestamp=none "$dest/DirectReceiver"
