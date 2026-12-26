# SPDX-License-Identifier: GPL-3.0-only
# Copyright (c) 2026 xianrenzhou
"""Build an offline, independently redistributable receiver kit from verified archives."""

import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import tarfile

HERE = Path(__file__).resolve().parent
RECEIVER = HERE.parent
ROOT = RECEIVER.parents[1]
UXPLAY = "026f9ba0a59d41002958e32f594c50d4be12c687"
LIBPLIST = "2.8.0"
OPENSSL = "3.6.5"
OPENSSL_NOTICES = (
    "crypto/LPdir_unix.c", "include/internal/o_dir.h", "crypto/x509/v3_pcia.c",
    "crypto/x509/v3_pci.c", "crypto/seed/seed.c", "crypto/seed/seed_local.h",
    "include/openssl/seed.h",
)


def source_files(archive, include):
    """Read only license material from regular files. Never extract archive paths."""
    files = {}
    with tarfile.open(archive, "r|*") as stream:
        for member in stream:
            path = member.name.partition("/")[2]
            if member.isfile() and include(path):
                files[path] = stream.extractfile(member).read().decode("utf-8")
    return files


def comment(text, marker):
    for block in re.findall(r"/\*.*?\*/", text, re.S):
        if marker in block:
            return block
    raise ValueError("Missing copyright or license notice matching " + marker)


def write_notices(folder, filename, blocks):
    if not blocks:
        raise ValueError("Empty notices for " + filename)
    (folder / filename).write_text("\n\n".join(blocks) + "\n", encoding="utf-8")


def uxplay_notices(archive, folder):
    copies = {"LICENSE": "UxPlay-GPL-3.0.txt", "lib/llhttp/LICENSE-MIT": "llhttp-MIT.txt",
              "lib/playfair/LICENSE.md": "PlayFair-GPL-3.0.md"}
    files = source_files(archive, lambda p: p in copies or p == "README.md" or (
        p.startswith("lib/") and not p.startswith("lib/mdnsd/") and p.endswith((".c", ".h"))))
    for name, dest in copies.items():
        (folder / dest).write_text(files[name], encoding="utf-8")
    readme = files["README.md"]
    disclaimer = readme[readme.index("# Disclaimer\n"):]
    (folder / "UxPlay-Disclaimer-and-Authors.md").write_text(disclaimer, encoding="utf-8")
    srp = ["lib/srp.c", "lib/srp.h"]
    write_notices(folder, "SRP-MIT.txt", [
        name + "\n\n" + comment(files[name], "Permission is hereby granted") for name in srp])
    notices = []
    for name, text in sorted(files.items()):
        if name.endswith((".c", ".h")) and name not in srp:
            header = re.match(r"\s*(/\*.*?\*/)", text, re.S)
            if header and re.search("copyright|licen[cs]e", header[1], re.I):
                notices.append(name + "\n\n" + header[1])
    write_notices(folder, "UxPlay-File-Notices.txt", notices)


def plist_notices(archive, folder):
    copies = {"COPYING": "libplist-COPYING.txt", "COPYING.LESSER": "libplist-LGPL-2.1.txt",
              "libcnary/COPYING": "libcnary-COPYING.txt", "AUTHORS": "libplist-AUTHORS.txt"}
    files = source_files(archive, lambda p: p in copies or (
        p.startswith(("include/", "libcnary/", "src/")) and p.endswith((".c", ".h"))))
    for name, dest in copies.items():
        (folder / dest).write_text(files[name], encoding="utf-8")
    authors = {line.strip(" *\t") for name, text in files.items() if name.endswith((".c", ".h"))
               for line in text.splitlines() if re.match(r"\s*\*?\s*Copyright \(c\)", line, re.I)}
    blocks = [f"libplist {LIBPLIST} and libcnary · LGPL-2.1-or-later and nested MIT notices",
              *sorted(authors)]
    for name in ("src/jsmn.c", "src/jsmn.h", "src/time64.c"):
        blocks.append(name + "\n\n" + comment(files[name], "Permission is hereby granted"))
    write_notices(folder, "libplist-NOTICES.txt", blocks)


def openssl_notices(archive, folder):
    files = source_files(archive, lambda p: p in OPENSSL_NOTICES or p in ("AUTHORS.md", "LICENSE.txt"))
    (folder / "OpenSSL-AUTHORS.md").write_text(files["AUTHORS.md"], encoding="utf-8")
    (folder / "OpenSSL-Apache-2.0.txt").write_text(files["LICENSE.txt"], encoding="utf-8")
    blocks = [f"OpenSSL {OPENSSL} · Additional notices and alternative licenses"]
    for name in OPENSSL_NOTICES:
        blocks.append(name + "\n\n" + comment(files[name], "Redistributions of source code"))
    write_notices(folder, "OpenSSL-NOTICES.txt", blocks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archives", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    kit = args.output
    info = plistlib.loads((ROOT / "Info.plist").read_bytes())
    values = dict(VERSION=info["CFBundleShortVersionString"], BUILD=info["CFBundleVersion"],
                  TARGET=info["LSMinimumSystemVersion"], UXPLAY=UXPLAY, LIBPLIST=LIBPLIST,
                  OPENSSL=OPENSSL, REPOSITORY=os.getenv("GITHUB_REPOSITORY", "xianrenzhou/IMirror"))
    for key in ("VERSION", "BUILD", "TARGET"):
        if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", values[key]):
            raise ValueError("Invalid " + key)
    if "commit=" + UXPLAY not in (RECEIVER / "build.sh").read_text().splitlines():
        raise ValueError("The app and source kit must use the same UxPlay commit")

    kit.mkdir(parents=True)
    for name in ("Notices", "DirectReceiver", "archives"):
        (kit / name).mkdir()
    for name in ("CMakeLists.txt", "receiver.c", "scope.py", "COPYING"):
        shutil.copyfile(RECEIVER / name, kit / "DirectReceiver" / name)
    for name in ("README.md", "Notices/README.md", "assemble.sh", "rebuild.sh"):
        template = "Notices.md" if name.startswith("Notices/") else name
        text = (HERE / (template + ".in")).read_text(encoding="utf-8")
        text = re.sub(r"@([A-Z]+)@", lambda m: values[m[1]], text)
        (kit / name).write_text(text, encoding="utf-8")
    shutil.copyfile(HERE / "pkg-config", kit / "pkg-config")
    for name in ("assemble.sh", "rebuild.sh", "pkg-config"):
        (kit / name).chmod(0o755)

    hashes = []
    for name, collect in [(f"UxPlay-{UXPLAY}.tar.gz", uxplay_notices),
                          (f"libplist-{LIBPLIST}.tar.bz2", plist_notices),
                          (f"openssl-{OPENSSL}.tar.gz", openssl_notices)]:
        target = kit / "archives" / name
        shutil.copyfile(args.archives / name, target)
        hashes.append(hashlib.sha256(target.read_bytes()).hexdigest() + "  archives/" + name)
        collect(target, kit / "Notices")
    (kit / "ARCHIVE-SHA256SUMS").write_text("\n".join(hashes) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
