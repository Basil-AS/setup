#!/usr/bin/env bash
# VPS Audit: bounded, read-only-first Linux VPS inspection.
set -u
export LC_ALL=C
mode=quick; json=; family_filter=; bind=; proxy=; browser=0; browser_dir=; lang=ru
while [ "$#" -gt 0 ]; do
 x=$1; shift
 case "$x" in
 --quick) mode=quick;; --full) mode=full;;
 --json) json=-;; --json=*) json=$(printf %s "$x" | cut -d= -f2-);;
 --ipv4) family_filter=4;; --ipv6) family_filter=6;;
 --lang=ru|--ru) lang=ru;; --lang=en|--en) lang=en;;
 --interface=*) bind=$(printf %s "$x" | cut -d= -f2-);;
 --interface) [ "$#" -gt 0 ] || exit 2; bind=$1; shift;;
 --proxy=*) proxy=$(printf %s "$x" | cut -d= -f2-);;
 --proxy) [ "$#" -gt 0 ] || exit 2; proxy=$1; shift;;
 --browser) browser=1;; --browser-dir=*) browser_dir=$(printf %s "$x" | cut -d= -f2-); browser=1;;
 --no-color) NO_COLOR=1;;
 --help|-h) echo "Usage: bash vps-audit.sh [--quick|--full] [--json[=FILE]] [--ipv4|--ipv6] [--interface IFACE_OR_IP] [--proxy socks5h://HOST:PORT] [--browser] [--browser-dir=PATH]"; exit 0;;
 *) echo "Unknown argument: $x" >&2; exit 2;;
 esac
done
if [ -n "$proxy" ] && [[ "$proxy" != socks5h://* && "$proxy" != socks5://* ]]; then
 echo "Only SOCKS5 URLs are supported" >&2; exit 2
fi
if [[ "$proxy" == *"@"* ]]; then echo "Do not pass proxy credentials in CLI arguments" >&2; exit 2; fi
if [ "$json" = "-" ] && ! command -v python3 >/dev/null 2>&1; then
 echo "--json needs python3" >&2; exit 3
fi
if [ "$json" = "-" ]; then exec 3>&1; exec 1>&2; fi
families=(4 6); [ -n "$family_filter" ] && families=("$family_filter")
curlopts=()
[ -n "$bind" ] && curlopts+=(--interface "$bind")
[ -n "$proxy" ] && curlopts+=(--proxy "$proxy")
curl_probe(){ command curl "${curlopts[@]}" "$@"; }
selected(){ [ -z "$family_filter" ] || [ "$family_filter" = "$1" ]; }
has(){ command -v "$1" >/dev/null 2>&1; }
if [ "$lang" = ru ] && has locale && locale -a 2>/dev/null | grep -qiE '^(C\.utf8|C\.UTF-8)
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
if [ "$lang" = ru ]; then
 printf '\n%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$CY" "$R"
 printf '%s║%s   VPS AUDIT 0.3.0       ДИАГНОСТИКА И ОЦЕНКА VPS              %s║%s\n' "$CY" "$B" "$CY" "$R"
 printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$CY" "$R"
 printf '  Дата: %s   Режим: %s\n' "$(date -u '+%F %T UTC')" "$mode"
else
 echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
fi
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
; then export LC_ALL=C.UTF-8; fi
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
 CY=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[1;36m'; GN=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[1;32m'; YL=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[1;33m'
 RD=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[1;31m'; DM=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[2m'; B=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[1m'; R=
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
\033[0m'
else CY= GN= YL= RD= DM= B= R=; fi
title_ru(){ case "$1" in
01) echo 'Система, железо и виртуализация';;
02) echo 'Память и дисковая система';;
03) echo 'VPN, ядро и криптография';;
04) echo 'Производительность CPU';;
05) echo 'IPv4, IPv6 и геолокация';;
06) echo 'Сеть и скорость';;
07) echo 'Репутация и доступность сервисов';;
08) echo 'Итоговый отчёт и рекомендации';;
*) echo "$2";; esac; }
label_ru(){ case "$1" in
  'OS') echo 'Операционная система';;
  'Kernel') echo 'Ядро Linux';;
  'Hypervisor') echo 'Гипервизор';;
  'CPU') echo 'Модель процессора (видимая)';;
  'vCPU') echo 'Виртуальные ядра';;
  'RAM') echo 'Оперативная память';;
  'CPU crypto instructions') echo 'Аппаратные инструкции';;
  'Uptime') echo 'Время работы';;
  'Architecture') echo 'Архитектура';;
  'Swap total') echo 'Файл подкачки';;
  'CPU steal (sample)') echo 'CPU steal (замер)';;
  'Effective capabilities') echo 'Права процесса';;
  'Disk benchmark') echo 'Тест диска';;
  'Disk 4K randrw 70/30') echo 'Диск 4K чтение/запись';;
  'TUN character device') echo 'TUN-устройство';;
  'IPv4 forwarding') echo 'Пересылка IPv4';;
  'IPv6 forwarding') echo 'Пересылка IPv6';;
  'TUN access (current UID)') echo 'Доступ к TUN';;
  'Network namespace') echo 'Сетевые пространства';;
  'Available TCP CC') echo 'Алгоритмы TCP';;
  'Default qdisc') echo 'Очередь трафика';;
  'IP risk verdict') echo 'Репутация IP';;
  'Service checks') echo 'Проверка сервисов';;
  'WireGuard module') echo 'WireGuard';;
  'AmneziaWG module') echo 'AmneziaWG';;
  'Quality score') echo 'Итоговый рейтинг';;
  'Privacy') echo 'Конфиденциальность';;
  'Bandwidth') echo 'Пропускная способность';;
  'IPv6 sources') echo 'Исходящие IPv6-адреса';;
  'IPv4 outbound') echo 'Внешний IPv4';;
  'IPv6 outbound') echo 'Внешний IPv6';;
  'IPv4 route') echo 'Маршрут IPv4';;
  'IPv6 route') echo 'Маршрут IPv6';;
  'IPv4 IPinfo country') echo 'IPv4 · страна IPinfo';;
  'IPv6 IPinfo country') echo 'IPv6 · страна IPinfo';;
  'IPv4 ipwho.is country') echo 'IPv4 · страна ipwho.is';;
  'IPv6 ipwho.is country') echo 'IPv6 · страна ipwho.is';;
  'IPv4 ASN') echo 'IPv4 · ASN';;
  'IPv6 ASN') echo 'IPv6 · ASN';;
  'IPv4 RDAP registry') echo 'IPv4 · реестр RDAP';;
  'IPv6 RDAP registry') echo 'IPv6 · реестр RDAP';;
  'IPv4 RDAP range') echo 'IPv4 · диапазон адресов';;
  'IPv6 RDAP range') echo 'IPv6 · диапазон адресов';;
  'IPv4 download') echo 'IPv4 · скачивание';;
  'IPv6 download') echo 'IPv6 · скачивание';;
  'YouTube IPv4 context GL') echo 'YouTube IPv4 · страна';;
  'YouTube IPv6 context GL') echo 'YouTube IPv6 · страна';;
  'Claude IPv4 CF trace') echo 'Claude IPv4 · CDN';;
  'Claude IPv6 CF trace') echo 'Claude IPv6 · CDN';;
*) echo "$1";; esac; }
value_ru(){ case "$1" in
loaded) echo 'загружен';;
available) echo 'доступен';;
enabled) echo 'включён';;
'not detected'|not_detected|unavailable) echo 'не обнаружено';;
unknown) echo 'нет данных';;
reachable) echo 'работает';;
failed_or_unknown) echo 'ошибка / неизвестно';;
'device_accessible') echo 'есть доступ';;
'skipped (--full)') echo 'пропущено — доступно в --full';;
'unavailable or probe failed') echo 'недоступно / ошибка запроса';;
'not issued without comparable benchmarks') echo 'нет проверенной методики';;
'unknown; do not infer cleanliness from a single source') echo 'недостаточно данных';;
'review outbound IP and route before sharing') echo 'не публикуйте IP и сетевые сведения';;
*) echo "$1";; esac; }
headr(){ local n=$1 title=$2
 if [ "$lang" = ru ]; then title=$(title_ru "$n" "$title"); fi
 printf '\n%s  ┏━━ %s ━━ %s%s\n' "$CY" "$n" "$title" "$R"
}
row(){ local label=$1 val=$2 original=$2 color=$R
 if [ "$lang" = ru ]; then label=$(label_ru "$label"); val=$(value_ru "$val"); fi
 case "$original" in
 loaded|available|reachable|enabled|device_accessible) color=$GN;;
 *unknown*|*unavailable*|*'not detected'*|*not_detected*|*skipped*|*403*|*401*|*429*) color=$YL;;
 *100%*|*error*|*failed*) color=$RD;;
 esac
 printf '  %s%-35s%s %s%s%s\n' "$DM" "$label" "$R" "$color" "$val" "$R"
}
sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
echo "VPS AUDIT 0.3.0 | $(date -u '+%F %T UTC') | $mode"
headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
virt=$(systemd-detect-virt 2>/dev/null || echo unknown)
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"
flags=" $(sed -n 's/^flags[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1) "
features=
for f in aes avx2 avx512f vaes vpclmulqdq sha_ni; do [[ "$flags" == *" $f "* ]] && features="$features$f "; done
row 'CPU crypto instructions' "$features"
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==5 {print $(NF-1)}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then row 'cgroup CPU max' "$(cat /sys/fs/cgroup/cpu.max)"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then row 'cgroup memory max' "$(cat /sys/fs/cgroup/memory.max)"; fi
if [ -r /proc/self/status ]; then row 'Effective capabilities' "$(awk '/^CapEff:/ {print $2}' /proc/self/status) (hex mask)"; fi
headr 02 'DISK / MEMORY'
has lsblk && lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5 | sed 's/^/  /'
df -hT / 2>/dev/null | tail -1 | awk '{printf "  Filesystem                %s, free %s\n",$2,$5}'
has free && free -h | awk '/^Mem:/ {printf "  Available memory         %s\n",$7}'
if [ "$mode" = full ]; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt 300000 ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size=128M --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime=6 --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
for m in wireguard amneziawg tun udp_tunnel ip6_udp_tunnel nf_tables nf_conntrack nf_nat tcp_bbr sch_fq sch_cake tls chacha20poly1305 libchacha20poly1305; do
 status=$(mod "$m"); row "$m" "$status"; rec "module_$m" "$status"
done
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg awg nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if [ "$mode" = full ] && has openssl; then
  raw=$(openssl speed -elapsed -seconds 2 -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if [ "$mode" = full ] && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time=4 --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if [ "$mode" = full ]; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
   fi
  fi
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "  $src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  row "IPv$fam $host" "loss $(test -n "$loss" && echo "$loss" || echo unknown); RTT $(test -n "$avg" && echo "$avg" || echo unknown) ms"
 done
fi
if [ "$mode" = full ] && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
else row Bandwidth 'skipped (--full)'; fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if [ "$mode" = full ] && has getent && selected 4 && [ -z "$proxy" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   answer=$(getent ahostsv4 "$reverse.$zone" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer"
  done
 fi
fi
if [ "$mode" = full ] && has curl; then
 for service in 'ChatGPT Web|https://chatgpt.com/' 'OpenAI API|https://api.openai.com/v1/models' 'Google Search|https://www.google.com/search?q=example' 'Google Accounts|https://accounts.google.com/' 'Gemini Web|https://gemini.google.com/app' 'Gemini API|https://generativelanguage.googleapis.com/v1beta/models' 'YouTube|https://www.youtube.com/' 'Claude Web|https://claude.ai/' 'Claude API|https://api.anthropic.com/v1/models'; do
  name=$(printf %s "$service" | cut -d'|' -f1); url=$(printf %s "$service" | cut -d'|' -f2)
  for fam in "${families[@]}"; do
   response=$(curl_probe "-$fam" -L -sS --connect-timeout 3 --max-time 7 -o /dev/null -w '%{http_code} %{url_effective}' "$url" 2>/dev/null || true)
   read -r status finalurl <<< "$response"
   [[ "$status" =~ ^[1-5][0-9][0-9]$ ]] || status=unavailable
   if [ "$status" = unavailable ]; then verdict=network_error
   elif [ "$status" = 401 ] || [ "$status" = 403 ]; then verdict=unknown_auth_or_policy
   elif [ "$status" = 429 ]; then verdict=unknown_rate_limited
   else verdict=unknown_http_reachable; fi
   row "$name IPv$fam" "$status / $verdict (not model access)"
   rec service_http "$name:$fam:$status:$verdict:$finalurl"
  done
 done
for fam in 4 6; do
  selected "$fam" || continue
  youtube=$(curl_probe "-$fam" -fsSL --compressed --max-time 9 --max-filesize 1500000 'https://www.youtube.com/' 2>/dev/null || true)
  gl=$(printf '%s' "$youtube" | grep -oE '"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"[A-Z]{2}"' | head -1 | sed -E 's/.*"([A-Z]{2})"/\1/' || true)
  if [[ "$gl" =~ ^[A-Z]{2}$ ]]; then
   row "YouTube IPv$fam context GL" "$gl (page marker, not account country)"
   rec "youtube_gl_$fam" "$gl"
  else
   row "YouTube IPv$fam context GL" 'unknown'
   rec "youtube_gl_$fam" unknown
  fi
  trace=$(curl_probe "-$fam" -fsSL --max-time 7 "https://claude.ai/cdn-cgi/trace" 2>/dev/null || true)
  edge_loc=$(printf '%s' "$trace" | awk -F= '/^loc=/{print $2;exit}')
  edge_colo=$(printf '%s' "$trace" | awk -F= '/^colo=/{print $2;exit}')
  [ -n "$edge_loc" ] || edge_loc=unknown
  [ -n "$edge_colo" ] || edge_colo=unknown
  row "Claude IPv$fam CF trace" "loc=$edge_loc; colo=$edge_colo (edge only)"
  rec "cf_trace_$fam" "$edge_loc:$edge_colo"
 done
else row 'Service checks' 'skipped (--full)'; fi
if [ "$browser" = 1 ]; then
 headr 08 'BROWSER / SCREENSHOTS'
 if ! has python3 || ! python3 -c 'import playwright.sync_api' >/dev/null 2>&1; then
  row Browser 'skipped: Playwright Python module not available'
  rec browser_status skipped_missing_playwright
 else
  [ -n "$browser_dir" ] || browser_dir="./vps-audit-screenshots"
  if [ -e "$browser_dir" ] && [ ! -d "$browser_dir" ]; then
   row Browser 'skipped: screenshot path is not a directory'
   rec browser_status skipped_bad_path
  else
   (umask 077; mkdir -p -- "$browser_dir") || true
   if [ -d "$browser_dir" ]; then
    row Browser 'isolated Chromium context; IP family unverified'
    browser_results=$(mktemp)
    python3 - "$browser_dir" "$proxy" > "$browser_results" <<'PYBROWSER'
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('youtube','https://www.youtube.com/'),
 ('gemini','https://gemini.google.com/app'),
 ('chatgpt','https://chatgpt.com/'),
 ('claude','https://claude.ai/')
]
try:
 with sync_playwright() as pw:
  options={'headless':True}
  if proxy:
   options['proxy']={'server':proxy.replace('socks5h://','socks5://')}
  try:
   browser=pw.chromium.launch(**options)
  except Exception:
   print('browser|skipped|Chromium executable not installed')
   sys.exit(0)
  try:
   context=browser.new_context()
   try:
    for name,url in sites:
     page=context.new_page()
     try:
      res=page.goto(url,wait_until='domcontentloaded',timeout=8000)
      title=page.title().lower()
      final=page.url.lower()
      status='unknown'
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+' screenshot='+name+'.png')
     except Exception:
      print(name+'|unknown|timeout or page/screenshot error')
     finally:
      page.close()
   finally:
    context.close()
  finally:
   browser.close()
except Exception:
 print('browser|unknown|browser run failed')
PYBROWSER
    while IFS='|' read -r name state details; do
     [ -n "$name" ] || continue
     row "Browser $name" "$state: $details"
     rec "browser_$name" "$state:$details"
    done < "$browser_results"
    rm -f -- "$browser_results"
   else
    row Browser 'skipped: cannot create screenshot directory'
    rec browser_status permission_denied
   fi
  fi
 fi
fi
headr 08 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Refusing to overwrite: $json" >&2; exit 1; fi
 if ! has python3; then echo 'JSON export requires python3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('youtube_gl_'): return 'https://www.youtube.com/ INNERTUBE_CONTEXT_GL'
 if k.startswith('cf_trace_'): return 'https://claude.ai/cdn-cgi/trace'
 if k.startswith('asn_'): return 'https://ipwho.is/'
 if k.startswith('ipv6_source'): return 'https://api6.ipify.org'
 if k.startswith('ipv'): return 'https://api4.ipify.org / https://api6.ipify.org'
 if k.startswith('dnsbl_'): return 'DNS DNSBL'
 if k.startswith('service_http'): return 'HTTP probe (see value for URL)'
 if k.startswith('module_'): return '/sys/module and modinfo'
 if k.startswith('sysbench_'): return 'sysbench'
 if k.startswith('aes-') or k.startswith('chacha20-'): return 'openssl speed'
 if k=='disk': return 'fio'
 return 'local system'
def classify(k,v):
 if k=='service_http': return 'unknown'
 if v in ('unavailable','unknown','not detected',''): return 'unknown'
 if v.startswith('skipped'): return 'skipped'
 if v.startswith('failed_or_unknown') or v.endswith(':failed_or_unknown'): return 'unknown'
 if k.startswith('dnsbl_'): return v.split(':',1)[0]
 if k.startswith('module_') and v=='loaded': return 'enabled'
 if k.startswith('module_') and v=='available': return 'available'
 return 'available'
with open(sys.argv[1]) as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k in data:
   if not isinstance(data[k],list): data[k]=[data[k]]
   data[k].append(v)
  else: data[k]=v
  check={'id':k,'status':classify(k,v),'value':v or None,'source':source_for(k),'checked_at_utc':checked,'reason':None}
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.3.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else row JSON "$json"; fi
fi
