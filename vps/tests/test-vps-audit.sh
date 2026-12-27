#!/usr/bin/env bash
set -euo pipefail
trap 'printf "FAIL: test exited at line %s (status %s)\n" "$LINENO" "$?" >&2' ERR
cd "$(dirname "$0")/../.."
export VPS_AUDIT_OFFLINE_FIXTURE="$PWD/vps/tests/service-fixture.json"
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
cat > "$tmp/dig" <<'STUB'
#!/usr/bin/env bash
printf '"fixture-resolver"\n'
STUB
chmod +x "$tmp/curl" "$tmp/ping" "$tmp/dig"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --lang=en --json="$tmp/results.json" > "$tmp/output.txt"
grep -q 'FINAL SUMMARY' "$tmp/output.txt"
grep -q 'unavailable or probe failed' "$tmp/output.txt"
PATH="$tmp:$PATH" bash vps/vps-audit.sh --quick --ipv4 --lang=ru > "$tmp/russian.txt"
grep -q 'СИСТЕМА, ЖЕЛЕЗО И ВИРТУАЛИЗАЦИЯ' "$tmp/russian.txt"
grep -q 'СВОДКА И РЕКОМЕНДАЦИИ' "$tmp/russian.txt"
! grep -q 'РАСХОЖДЕНИЯ, ПРОПУСКИ И БРАУЗЕР' "$tmp/russian.txt"
! grep -q 'Модуль ядра не означает' "$tmp/russian.txt"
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
if bash vps/vps-audit.sh --quick --proxy='socks5h://invalid-userinfo@localhost:1080' >/dev/null 2>&1; then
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
# Default IPv6 source fails, alternate on the same interface works.
cat > "$tmp/ip" <<'STUB'
#!/usr/bin/env bash
case "$*" in
 "-6 route get 2606:4700:4700::1111") echo '2606:4700:4700::1111 dev eth0 src 2001:db8::1';;
 "-6 -o addr show dev eth0 scope global"|"-6 -o addr show scope global")
 printf '2: eth0 inet6 2001:db8::1/64 scope global\n2: eth0 inet6 2001:db8::2/64 scope global\n';;
esac
STUB
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
if [[ " $* " == *" --interface 2001:db8::2 "* && " $* " == *"https://api6.ipify.org"* ]]; then
 echo 2001:db8::2; exit 0
fi
exit 7
STUB
PATH="$tmp:$PATH" bash vps/vps-audit.sh --ipv6 --quick --json > "$tmp/fallback6.json" 2> "$tmp/fallback6.log"
python3 - "$tmp/fallback6.json" <<'PYTEST'
import json,sys
report=json.load(open(sys.argv[1]))
assert report['results']['ipv6']=='2001:db8::2'
assert report['results']['ipv6_source_fallback']=='2001:db8::2'
assert any('ip_version' in r for r in report['checks'])
assert all(r.get('source_bind')=='2001:db8::2' for r in [r for r in report['checks'] if 'ip_version' in r])
PYTEST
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
PATH="$tmp:$PATH" LC_ALL=C LANG=C bash vps/vps-audit.sh --quick --ipv4 --services=popular --json > "$tmp/service-countries.json" 2> "$tmp/service-output.txt"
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
assert found['google']['transport']=='fixture'
assert found['google']['http_status']==200
PY
grep -q 'СИСТЕМА, ЖЕЛЕЗО И ВИРТУАЛИЗАЦИЯ' "$tmp/service-output.txt"
grep -q 'Netflix' "$tmp/service-output.txt"
grep -q 'Disney+' "$tmp/service-output.txt"
grep -q 'Spotify' "$tmp/service-output.txt"
echo 'PASS: locale, UI, JSON, family filters, own-service country markers and unknowns'

# Verify terminal widths against real Unicode cell widths and stable frame alignment.
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=47 bash vps/vps-audit.sh --quick --ipv4 --services=basic --lang=auto > "$tmp/narrow.txt"
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=88 bash vps/vps-audit.sh --quick --ipv4 --services=basic --color=always > "$tmp/wide.txt"
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=80 bash vps/vps-audit.sh --quick --ipv4 --services=none --verbose --no-color > "$tmp/verbose.txt"
python3 - "$tmp" <<'PYTEST'
import pathlib, re, sys, unicodedata
folder=pathlib.Path(sys.argv[1])
ansi=re.compile(r'\x1b\[[0-9;]*m')
def width(s):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ('W','F') else 1 for c in s)
for filename,limit in [('narrow.txt',46),('wide.txt',87),('verbose.txt',79)]:
    raw=(folder/filename).read_text()
    clean=ansi.sub('',raw)
    assert all(width(line)<=limit for line in clean.splitlines()), [(width(x),x) for x in clean.splitlines() if width(x)>limit]
    assert all(width(line)==limit for line in clean.splitlines() if line.startswith(('┌','├','└','╭','╰','│'))), filename
    assert ('\x1b[' in raw) == (filename=='wide.txt'), filename
    assert ('FINAL SUMMARY' in clean) == (filename=='narrow.txt'), filename
    assert ('СВОДКА И РЕКОМЕНДАЦИИ' in clean) == (filename!='narrow.txt'), filename
    if filename=='wide.txt':
        assert 'Векторные инструкции CPU' not in clean
        assert any('Сервис' in line and 'IPv4' in line and 'IPv6' not in line for line in clean.splitlines())
        assert any(line.startswith('╭─') for line in clean.splitlines())
        assert not any(line.startswith(('┌','├','└')) for line in clean.splitlines())
    if filename=='verbose.txt':
        assert 'Векторные' in clean
        assert any(line.startswith('┌') for line in clean.splitlines())
PYTEST
echo 'PASS: default Russian, explicit locale, compact/verbose report, rounded cards and terminal widths'

# Verify new 2026 flags: --list-services, --ipregion, --mask-ip, default flags, --no-flags, --group
bash vps/vps-audit.sh --list-services > "$tmp/list-services.txt"
grep -q 'platforms' "$tmp/list-services.txt"
grep -q 'youtube_premium' "$tmp/list-services.txt"
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=90 bash vps/vps-audit.sh --ipregion --ipv4 --mask-ip --group=platforms,ai --no-color > "$tmp/ipregion.txt"
grep -q 'VPS Audit · IPRegion' "$tmp/ipregion.txt"
grep -q 'GOOGLE, GEMINI И YOUTUBE' "$tmp/ipregion.txt"
grep -q 'AI · WEB, IDE И КРЕАТИВ' "$tmp/ipregion.txt"
grep -q 'AI · API ПРОВАЙДЕРЫ' "$tmp/ipregion.txt"
! grep -q 'СИСТЕМА, ЖЕЛЕЗО И ВИРТУАЛИЗАЦИЯ' "$tmp/ipregion.txt"
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=90 bash vps/vps-audit.sh --ai --ipv4 --no-flags --no-color > "$tmp/ai-only.txt"
grep -q 'AI · API ПРОВАЙДЕРЫ' "$tmp/ai-only.txt"
PATH="$tmp:$PATH" LC_ALL=C COLUMNS=90 bash vps/vps-audit.sh --ipregion --ipv4 --no-flags --no-color > "$tmp/ipregion-noflags.txt"
grep -q 'VPS Audit · IPRegion' "$tmp/ipregion-noflags.txt"
echo 'PASS: --list-services, --ipregion, --ai, --mask-ip, default flags, --no-flags, --group'
COLUMNS=36 python3 vps/compare.py --lang=ru --no-color "$tmp/server-a.json" "$tmp/server-b.json" > "$tmp/compare-narrow.txt"
COLUMNS=92 python3 vps/compare.py --lang=ru --color=always "$tmp/server-a.json" "$tmp/server-b.json" > "$tmp/compare-wide.txt"
python3 - "$tmp" <<'PYTEST'
import pathlib, re, sys, unicodedata
folder=pathlib.Path(sys.argv[1])
for filename,limit in [('compare-narrow.txt',35),('compare-wide.txt',91)]:
    raw=(folder/filename).read_text()
    clean=re.sub(r'\x1b\[[0-9;]*m','',raw)
    assert 'server-a' in clean and 'server-b' in clean
    assert '✓' in clean
    assert ('\x1b[' in raw) == (filename=='compare-wide.txt')
    for line in clean.splitlines():
        w=sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ('W','F') else 1 for c in line)
        assert w<=limit,(filename,w,line)
PYTEST
# A mocked full/max HTTP test verifies both the actual query and displayed limits.
cat > "$tmp/curl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
 *'https://speed.cloudflare.com/__down?bytes='*) printf '%s\n' "$*" >> "$TRACE_HTTP"; printf '200 12500000';;
 *'https://speed.cloudflare.com/__up'*) printf '200 6250000 10485760';;
 *) exit 7;;
esac
STUB
cat > "$tmp/dd" <<'STUB'
#!/usr/bin/env bash
# No real upload data is needed for an offline formatter test.
exit 0
STUB
chmod +x "$tmp/curl" "$tmp/dd"
for profile in full max; do
  TRACE_HTTP="$tmp/http-$profile" TRACE_PING="$tmp/ping-$profile" PATH="$tmp:$PATH" bash vps/vps-audit.sh "--$profile" --ipv4 --services=none --json="$tmp/$profile.json" > "$tmp/$profile.log"
done
grep -q 'bytes=25000000' "$tmp/http-full"
grep -q 'bytes=100000000' "$tmp/http-max"
grep -q '10 MiB / 25 MB' "$tmp/full.log"
grep -q '20 MiB / 100 MB' "$tmp/max.log"
python3 - "$tmp" <<'PYTEST'
import json,pathlib,sys
for mode in ('full','max'):
    data=json.loads((pathlib.Path(sys.argv[1])/(mode+'.json')).read_text())
    assert data['results']['download_4']=='100.0'
    assert data['results']['upload_4']=='50.0'
PYTEST
echo 'PASS: comparison layout and actual full/max HTTP limits'

# Verify ./bench saving (.json + .md), --share output, and compare.py directory/markdown/iperf modes.
PATH="$tmp:$PATH" bash vps/vps-audit.sh --ai --ipv4 --mask-ip --out="$tmp/bench" --share > "$tmp/bench-run.txt"
grep -q 'СОХРАНЕНО В BENCH' "$tmp/bench-run.txt"
grep -q '### VPS Audit' "$tmp/bench-run.txt"
python3 - "$tmp/bench" <<'PYTEST'
import json, pathlib, sys
bench = pathlib.Path(sys.argv[1])
jsons = list(bench.glob('vps-audit-*-ai-ipv4-masked.json'))
mds = list(bench.glob('vps-audit-*-ai-ipv4-masked.md'))
assert len(jsons) == 1 and len(mds) == 1, (jsons, mds)
assert '### VPS Audit' in mds[0].read_text(encoding='utf-8')
# Add a second VPS report and two mock MTS iPerf reports to verify bench/ discovery.
(bench / 'vps-audit-20260101-000000-quick-ipv4.json').write_text(json.dumps({
    'schema_version': 2,
    'results': {'sysbench_1': '1500.0', 'download_4': '250.0'},
    'summary': {'service_regions_identified': 12},
}), encoding='utf-8')
(bench / 'vps-audit-20260102-000000-quick-ipv4.json').write_text(json.dumps({
    'schema_version': 2,
    'results': {'sysbench_1': '1800.0', 'download_4': '300.0'},
    'summary': {'service_regions_identified': 18},
}), encoding='utf-8')
for tag, up, down, rtt in (('a', 420.5, 510.2, 14.2), ('b', 610.0, 490.0, 11.8)):
    d = bench / f'iperf-mts-2026010{1 if tag=="a" else 2}-000000-msk-standard-ipv4-p4-10s'
    d.mkdir()
    (d / 'summary.json').write_text(json.dumps({
        'schema_version': 2,
        'endpoints': [],
        'results': [
            {'protocol': 'TCP', 'mode': 'upload', 'status': 'OK', 'upload_mbps': up, 'rtt_ms': rtt},
            {'protocol': 'TCP', 'mode': 'download', 'status': 'OK', 'download_mbps': down, 'rtt_ms': rtt},
        ],
    }), encoding='utf-8')
PYTEST
python3 vps/compare.py "$tmp/bench" --type vps --markdown > "$tmp/compare-vps.md"
grep -q '| Параметр |' "$tmp/compare-vps.md"
python3 vps/compare.py "$tmp/bench" --type iperf --json > "$tmp/compare-iperf.json"
python3 - "$tmp/compare-iperf.json" <<'PYTEST'
import json, sys
data = json.load(open(sys.argv[1], encoding='utf-8'))
assert data['tool_type'] == 'iperf'
assert len(data['servers']) == 2
up = next(m for m in data['metrics'] if m['metric'] == 'TCP Upload (max)')
assert up['best_indices'] == [1]
PYTEST
echo 'PASS: ./bench saving, --share Markdown, and compare.py bench/ discovery (VPS + iPerf)'

