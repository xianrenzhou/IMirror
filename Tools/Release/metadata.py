"""Validate a release tag against the actual host and render the bilingual notes."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess

NUMBER = r"(?:0|[1-9][0-9]*)"
TAG = re.compile(rf"v({NUMBER})\.({NUMBER})\.({NUMBER})")


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def version(info):
    tag = "v" + info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not TAG.fullmatch(tag) or not re.fullmatch(r"[1-9][0-9]*", build):
        raise ValueError("Expected X.Y.Z and a positive integer build in Info.plist")
    return tag, int(build)


def validate(tag, build, ref):
    if ref != tag:
        raise ValueError(f"Tag {ref} does not match {tag} in Info.plist")
    if git("rev-parse", f"refs/tags/{tag}^{{commit}}") != git("rev-parse", "HEAD"):
        raise ValueError("The checked-out commit does not match the tag")
    subprocess.run(["git", "merge-base", "--is-ancestor", "HEAD", "refs/remotes/origin/main"], check=True)
    tags = [t for t in git("tag", "--list", "v*").splitlines() if TAG.fullmatch(t)]
    def numbers(t):
        return tuple(map(int, TAG.fullmatch(t).groups()))
    for old in tags:
        if old == tag:
            continue
        if numbers(tag) <= numbers(old):
            raise ValueError(f"Version must be newer than {old}")
        previous = plistlib.loads(subprocess.check_output(["git", "show", f"refs/tags/{old}:Info.plist"]))
        if build <= version(previous)[1]:
            raise ValueError(f"Build {build} must be greater than the build at {old}")


def release_notes(tag, build, repo):
    history = Path("CHANGELOG.md").read_text(encoding="utf-8")
    section = re.search(rf"^## {re.escape(tag)}(?:[ \t][^\n]*)?\n(.*?)(?=^## |\Z)",
                        history, re.MULTILINE | re.DOTALL)
    changes = section[1].strip() if section else ""
    root = f"https://github.com/{repo}"
    blob = f"{root}/blob/{tag}"
    download = f"{root}/releases/download/{tag}"
    prefix = f"IMirror-{tag[1:]}"
    # Changelog entries can contain links relative to the repository root.
    changes = re.sub(r"\]\((?![a-z]+:|/|#)([^)]+)\)", rf"]({blob}/\1)", changes)
    return f"""## IMirror {tag[1:]} · Build {build}

| 下载 · Download | 连接方式 · Connections | SHA-256 |
| --- | --- | --- |
| [标准版 · Standard]({download}/{prefix}.zip) | USB + Wi-Fi | [SHA256SUMS]({download}/SHA256SUMS) |
| [直连版 · AWDL]({download}/{prefix}-AWDL.zip) | USB + Wi-Fi + AirPlay Direct | [SHA256SUMS-AWDL]({download}/SHA256SUMS-AWDL) |

[接收器对应源码与重建脚本 · Receiver source and relinking kit]({download}/{prefix}-AWDL-Receiver-Source.tar.gz)

{changes}

### 安装 · Installation

两个版本任选其一。需要 Apple 芯片 Mac、macOS 27、Xcode 27 和已完成开发者配对、开启开发者模式的 iOS 或 iPadOS 27 设备。应用为临时签名，未经 Apple 公证。更新前退出所有镜像窗口。直连版默认使用标准 Wi-Fi，在「控制 → 无线模式」切换至隔空播放直连。

Choose one ZIP. Use an Apple silicon Mac with macOS 27 and Xcode 27 and a paired iOS or iPadOS 27 device with Developer Mode enabled. The app is ad hoc signed and not notarized. Quit all mirror windows before updating. To use AWDL, select AirPlay Direct under Controls → Wireless Mode.

独立接收器按 GPL-3.0-only 分发，主程序的 MITNC 限制不适用于接收器及其依赖。UxPlay 上游提示，其使用的第三方 FairPlay 库法律地位尚不明确。

The separate receiver uses GPL-3.0-only. The host's MITNC terms do not apply to it or its dependencies. UxPlay notes legal uncertainty about a third-party FairPlay library it uses.

[上游声明 · Upstream disclaimer](https://github.com/FDH2/UxPlay#disclaimer) · [更新记录 · Changelog]({blob}/CHANGELOG.md) · [主程序许可 · Host license]({blob}/LICENSE) · [第三方声明 · Notices]({blob}/THIRD_PARTY_NOTICES.md)
"""


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="Check a tag push. Omit for a build without publication.")
    parser.add_argument("--notes", type=Path, required=True)
    args = parser.parse_args()
    tag, build = version(plistlib.loads(Path("Info.plist").read_bytes()))
    if args.tag is not None:
        validate(tag, build, args.tag)
    repo = os.getenv("GITHUB_REPOSITORY", "xianrenzhou/IMirror")
    args.notes.write_text(release_notes(tag, build, repo), encoding="utf-8")
    print(f"IMirror {tag} ({build})")
