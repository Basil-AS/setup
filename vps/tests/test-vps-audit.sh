#!/usr/bin/env bash
set -euo pipefail
trap 'printf "FAIL: test exited at line %s (status %s)\n" "$LINENO" "$?" >&2' ERR
cd "$(dirname "$0")/../.."
bash -n vps/vps-audit.sh
bash vps/vps-audit.sh --help | grep -q 'VPS Audit'
if bash vps/vps-audit.sh --invalid >/dev/null 2>&1; then echo 'FAIL: unknown flag'; exit 1; fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
exit 7
STUB
cat > "$tmp/ping" <<'STUB'
#!/usr/bin/env bash
if [ -n "$TRACE_PING" ]; then printf '%s\n' "$*" >> "$TRACE_PING"; fi
exit 1
STUB
chmod +x "$tmp/curl" "$tmp/ping"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --lang=en --json="$tmp/results.json" > "$tmp/output.txt"
grep -q 'FINAL SUMMARY' "$tmp/output.txt"
grep -Eq 'unavailable or probe failed|не определено|ошибка запроса' "$tmp/output.txt"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --ipv4 --lang=ru > "$tmp/russian.txt"
grep -q 'Система, железо и виртуализация' "$tmp/russian.txt"
grep -q 'Сводка и рекомендации' "$tmp/russian.txt"
grep -q 'Расхождения, пропуски и браузер' "$tmp/russian.txt"
grep -q 'ChatGPT' "$tmp/russian.txt"
TRACE_PING="$tmp/ping-calls" PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --ipv4 --lang=en > /dev/null
grep -q -- '-4 ' "$tmp/ping-calls"
if grep -q -- '-6 ' "$tmp/ping-calls"; then echo 'FAIL: IPv6 ping in IPv4 mode'; exit 1; fi
if grep -q 'IPv6.*ChatGPT' "$tmp/russian.txt"; then echo 'FAIL: IPv6 included in IPv4 mode'; exit 1; fi
python3 -m json.tool "$tmp/results.json" >/dev/null
python3 - "$tmp/results.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
assert report['schema_version']==2
assert report['profile']=='quick'
assert report['results']['ipv4']=='unavailable'
PY
if PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --json="$tmp/results.json" >/dev/null 2>&1; then
  echo 'FAIL: existing file overwritten'; exit 1
fi
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --ipv6 --json > "$tmp/stdout.json" 2> "$tmp/stderr.txt"
python3 - "$tmp/stdout.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
assert report['schema_version']==2
assert 'ipv6' in report['results']
assert 'ipv4' not in report['results']
PY
if LC_ALL=C grep -Pq '\x1b' "$tmp/stdout.json"; then echo 'FAIL: ANSI in JSON'; exit 1; fi
if bash vps/vps-audit.sh --quick --proxy='socks5h://user:password@localhost:1080' >/dev/null 2>&1; then
 echo 'FAIL: credential URL accepted'; exit 1
fi
cat > "$tmp/ip" <<'STUB'
#!/usr/bin/env bash
if [ "$*" = "-6 -o addr show scope global" ]; then
 printf '2: eth0 inet6 2001:db8::1/64 scope global\n'
 printf '2: eth0 inet6 2001:db8::2/64 scope global\n'
fi
exit 0
STUB
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
for arg in "$@"; do
 [ "$arg" = "2001:db8::1" ] && { printf '2001:db8::1\n'; exit 0; }
done
exit 7
STUB
chmod +x "$tmp/ip" "$tmp/curl"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --ipv6 --quick --json > "$tmp/two-ipv6.json" 2> "$tmp/two-ipv6.log"
python3 - "$tmp/two-ipv6.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
v=report['results']['ipv6_source']
assert len(v)==2
assert v[0]=='2001:db8::1:reachable'
assert v[1]=='2001:db8::2:failed_or_unknown'
PY
python3 - "$tmp" <<'PY'
import json,sys
from pathlib import Path
out=Path(sys.argv[1])
for label,cpu,aes in (('server-a',900,1200),('server-b',1100,800)):
 (out/(label+'.json')).write_text(json.dumps({
  'schema_version':2,
  'results':{'sysbench_1':str(cpu),'aes-128-gcm':str(aes),'ipv4':'unavailable'}
 }))
PY
python3 vps/compare.py --json "$tmp/server-a.json" "$tmp/server-b.json" > "$tmp/compare.json"
python3 - "$tmp/compare.json" <<'PY'
import json,sys
x=json.load(open(sys.argv[1]))
assert len(x['servers'])==2
cpu=next(row for row in x['metrics'] if row['metric']=='CPU single')
aes=next(row for row in x['metrics'] if row['metric']=='AES-128-GCM')
assert cpu['best_indices']==[1]
assert aes['best_indices']==[0]
PY
cat > "$tmp/getconf" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = _NPROCESSORS_ONLN ]; then printf '1\n'; else /usr/bin/getconf "$@"; fi
STUB
cat > "$tmp/sysbench" <<'STUB'
#!/usr/bin/env bash
echo 'events per second: 99.99'
STUB
cat > "$tmp/openssl" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = speed ]; then echo 'type 8192 bytes' && echo 'test 1234567.89k'; else echo 'OpenSSL mocked'; fi
STUB
cat > "$tmp/fio" <<'STUB'
#!/usr/bin/env bash
echo '{"jobs":[{"error":0,"read":{"iops":7000},"write":{"iops":3000}}]}'
STUB
cat > "$tmp/getent" <<'STUB'
#!/usr/bin/env bash
exit 2
STUB
chmod +x "$tmp/getconf" "$tmp/sysbench" "$tmp/openssl" "$tmp/fio" "$tmp/getent"
PATH="$tmp:$PATH" TRACE_PING="$tmp/ping-full" bash vps/vps-audit.sh --full --ipv4 --lang=en > "$tmp/full.txt"
if [ "$(grep -c 'Sysbench 1 thread(s)' "$tmp/full.txt")" != 1 ]; then
 echo 'FAIL: duplicate sysbench when vCPU = 1'; exit 1
fi
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --ipv4 --json > "$tmp/regions.json" 2> "$tmp/regions.log"
python3 - "$tmp/regions.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
assert report['schema_version']==2
assert report['summary']['model_access_verified'] is False
PY
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
 *gspe1-ssl.ls.apple.com/pep/gcc*) printf 'DE\n';;
 *data.services.jetbrains.com/geo*) printf '{"code":"FR"}\n';;
 *'accounts.google.com/v3/signin/identifier'*) printf '<input name="region" value="JP">';;
 *'reddit.com/api/v1/not-found'*) printf 'country code: US';;
 *) exit 7;;
esac
STUB
chmod +x "$tmp/curl"
PATH="$tmp:$PATH" LANG=ru_RU.UTF-8 bash vps/vps-audit.sh --quick --ipv4 --services=popular --json > "$tmp/service-countries.json" 2> "$tmp/service-output.txt"
python3 - "$tmp/service-countries.json" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
found={c['service']:c for c in report['checks'] if c['id']=='service_region'}
assert found['google']['country']=='JP'
assert found['apple']['country']=='DE'
assert found['jetbrains']['country']=='FR'
assert found['reddit']['country']=='US'
assert found['spotify']['country'] is None
assert found['spotify']['status']=='unknown'
assert found['apple']['source'].startswith('https://gspe1-ssl.ls.apple.com/')
assert report['summary']['service_regions_identified']>=4
PY
grep -q 'Система, железо и виртуализация' "$tmp/service-output.txt"
grep -q 'Netflix' "$tmp/service-output.txt"
grep -q 'Disney+' "$tmp/service-output.txt"
grep -q 'Spotify' "$tmp/service-output.txt"
echo 'PASS: locale, UI, JSON, family filters, own-service country markers and unknowns'

