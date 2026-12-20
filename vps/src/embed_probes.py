"""Synchronize the standalone shell artifact with its reviewable Python source."""
from pathlib import Path
import sys
base=Path(__file__).resolve().parents[1]
script=base/'vps-audit.sh'
start='# BEGIN GENERATED SERVICE PROBES\n'
end='# END GENERATED SERVICE PROBES\n'
source=(base/'src/service_probes.py').read_text()
content=script.read_text()
before,rest=content.split(start,1)
_,after=rest.split(end,1)
new=before+start+source.rstrip()+'\n'+end+after
if '--check' in sys.argv:
    if new!=content: raise SystemExit('embedded service probe source is out of sync')
else:
    script.write_text(new)
