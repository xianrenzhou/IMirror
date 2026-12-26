#!/bin/bash
# Check the hosted Mac and select exactly the Xcode used by the test and build jobs.
set -euo pipefail
[[ "$(uname -m)" == arm64 && "$(sw_vers -productVersion)" == 27.* ]] || {
    echo "IMirror requires an Apple silicon Mac running macOS 27." >&2
    exit 1
}
if [[ -d /Applications/Xcode_27.3.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer
else
    export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select --print-path)}"
    if [[ "$DEVELOPER_DIR" == /Library/Developer/CommandLineTools ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
fi
sw_vers
xcodebuild -version
[[ "$(xcrun --sdk macosx --show-sdk-version)" == 27.* ]]
frameworks=/Library/Developer/PrivateFrameworks
components=(
    "$frameworks/CoreDevice.framework/CoreDevice"
    "$frameworks/CoreDeviceUtilities.framework/CoreDeviceUtilities"
    "$frameworks/CoreDevice.framework/Frameworks/UniversalHID.framework/UniversalHID"
    "$(xcrun --sdk macosx --show-sdk-path)/System/Library/PrivateFrameworks/RemoteXPC.framework/RemoteXPC.tbd"
)
for file in "${components[@]}"; do
    if [[ ! -r "$file" && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]; then
        sudo -n env DEVELOPER_DIR="$DEVELOPER_DIR" xcodebuild -runFirstLaunch
        break
    fi
done
for file in "${components[@]}"; do
    [[ -r "$file" ]] || { echo "Missing Xcode component: $file" >&2; exit 1; }
done
for tool in cmake pkg-config make perl python3; do command -v "$tool"; done
if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
fi
