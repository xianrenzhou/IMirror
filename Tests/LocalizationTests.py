"""Check the resource contract shared by Swift, Objective-C and Info.plist."""
import json
from pathlib import Path
import re
import subprocess

root = Path(__file__).resolve().parents[1]


def table(language, name):
    path = root / "Resources" / (language + ".lproj") / (name + ".strings")
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


def placeholders(value):
    return re.findall(r"%[0-9$.*hlz]*.", value)


english = table("en", "Localizable")
for language in ("en", "zh-Hans", "zh-Hant"):
    info = table(language, "InfoPlist")
    assert info["CFBundleDisplayName"] == info["CFBundleName"] == "IMirror"
    assert info["NSLocalNetworkUsageDescription"].strip()
    strings = table(language, "Localizable")
    assert strings.keys() == english.keys(), (language, strings.keys() ^ english.keys())
    for key, value in strings.items():
        assert value.strip() and placeholders(value) == placeholders(key), (language, key)

for folder in ("Engine", "Sources"):
    for source in (root / folder).rglob("*"):
        if source.suffix not in {".swift", ".h", ".inc", ".m"}:
            continue
        for key in re.findall(r'MirrorText\(@"([^"]+)"\)|MirrorText\("([^"]+)"\)', source.read_text()):
            text = (key[0] or key[1]).replace(r"\n", "\n")
            assert text in english, (source, text)
print(f"Checked {len(english)} interface strings and permissions in 3 languages")
