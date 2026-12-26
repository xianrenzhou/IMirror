"""Guard module ownership while keeping the session integration fixtures."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
engine = root / "Engine"
components = sorted(engine.glob("*/*.m"))
# build.sh currently uses the source filename for the output object.
assert len({p.stem for p in components}) == len(components), "Duplicate native object filename"
for path in engine.rglob("*"):
    if path.suffix not in {".h", ".m", ".inc"}:
        continue
    text = path.read_text()
    assert not re.search(r'^\s*#\s*(?:import|include)\s*".*\.m"', text, re.M), path
    if path.parent != engine / "Session":
        assert "MirrorSessionState" not in text, path
        assert not re.search(r"(?<![\w.])mirror\.\w", text), path
        assert not re.search(r'Session/[^"]*\.inc"', text), path
    if path.name != "FrameBuffer.m":
        assert not re.search(r"frames\.(?:lock|pacer|crop|screenshot)\b", text), path
    if path.name != "InputSender.m":
        assert not re.search(r"input\.(?:lock|events)\b", text), path

for swift in (root / "Sources/Session").glob("*.swift"):
    assert not re.search(r"\bDevicePicker\b", swift.read_text()), swift
print("Checked module ownership and separate compilation for", len(components), "native sources")
