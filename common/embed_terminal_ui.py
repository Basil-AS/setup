"""Generate identical terminal rendering primitives into standalone scripts."""
from pathlib import Path
import sys

base = Path(__file__).resolve().parents[1]
src = (base / "common/terminal_ui.py").read_text(encoding="utf-8").rstrip()
begin = "# BEGIN GENERATED TERMINAL UI\n"
end = "# END GENERATED TERMINAL UI\n"

for rel in ("iperf-mts.sh", "vps/vps-audit.sh"):
    path = base / rel
    old = path.read_text(encoding="utf-8")
    parts = old.split(begin)
    if len(parts) < 2:
        raise SystemExit(rel + ": missing terminal UI marker")
    rebuilt = [parts[0]]
    for segment in parts[1:]:
        _, after = segment.split(end, 1)
        rebuilt.append(begin + src + "\n" + end + after)
    new = "".join(rebuilt)
    if "--check" in sys.argv:
        if old != new:
            raise SystemExit(rel + ": generated UI is stale")
    else:
        path.write_text(new, encoding="utf-8")
