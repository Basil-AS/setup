"""Synchronize the standalone shell artifact with its reviewable Python source."""
from pathlib import Path
import sys

base = Path(__file__).resolve().parents[1]
script = base / "vps-audit.sh"
content = script.read_text(encoding="utf-8")
new = content
for name, filename in [
    ("SERVICE PROBES", "service_probes.py"),
    ("SPEEDTEST PROBE", "speedtest_probe.py"),
    ("REGION DASHBOARD", "region_dashboard.py"),
]:
    start = "# BEGIN GENERATED " + name + "\n"
    end = "# END GENERATED " + name + "\n"
    source = (base / "src" / filename).read_text(encoding="utf-8")
    before, rest = new.split(start, 1)
    _, after = rest.split(end, 1)
    new = before + start + source.rstrip() + "\n" + end + after
if "--check" in sys.argv:
    if new != content:
        raise SystemExit("embedded probe source is out of sync")
else:
    script.write_text(new, encoding="utf-8")
