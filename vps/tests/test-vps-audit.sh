#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bash -n vps/vps-audit.sh
bash vps/vps-audit.sh --help | grep -q '^Usage:'
if bash vps/vps-audit.sh --invalid >/dev/null 2>&1; then echo 'FAIL: unknown flag'; exit 1; fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
exit 7
STUB
cat > "$tmp/ping" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
chmod +x "$tmp/curl" "$tmp/ping"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --json="$tmp/results.json" > "$tmp/output.txt"
grep -q 'FINAL SUMMARY' "$tmp/output.txt"
grep -q 'unavailable or probe failed' "$tmp/output.txt"
python3 -m json.tool "$tmp/results.json" >/dev/null
python3 - "$tmp/results.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
assert report['schema_version']==1
assert report['profile']=='quick'
assert report['results']['ipv4']=='unavailable'
PY
if PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --json="$tmp/results.json" >/dev/null 2>&1; then
  echo 'FAIL: existing file overwritten'; exit 1
fi
echo 'PASS: syntax, flags, offline fallback, JSON, safe overwrite'
