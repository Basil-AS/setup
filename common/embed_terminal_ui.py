"""Generate identical terminal rendering primitives into standalone scripts."""
from pathlib import Path
import sys
base=Path(__file__).resolve().parents[1]
src=(base/'common/terminal_ui.py').read_text().rstrip()
begin='# BEGIN GENERATED TERMINAL UI\n'
end='# END GENERATED TERMINAL UI\n'
for rel in ('iperf-mts.sh','vps/vps-audit.sh'):
    path=base/rel; old=path.read_text()
    before,rest=old.split(begin,1)
    _,after=rest.split(end,1)
    new=before+begin+src+'\n'+end+after
    if '--check' in sys.argv:
        if old!=new: raise SystemExit(rel+': generated UI is stale')
    else: path.write_text(new)
