#!/usr/bin/env bash
set -u
HOSTS=(st.mtsws.net mskst.st.mtsws.net spbst.st.mtsws.net volst.st.mtsws.net yarst.st.mtsws.net kndst.st.mtsws.net kazst.st.mtsws.net tumst.st.mtsws.net norst.st.mtsws.net nskst.st.mtsws.net irkst.st.mtsws.net yktst.st.mtsws.net vldvst.st.mtsws.net sahst.st.mtsws.net pkst.st.mtsws.net)
NAMES=(Moscow Reutov Saint-Petersburg Vologda Yaroslavl Krasnodar Kazan Tyumen Norilsk Novosibirsk Irkutsk Yakutsk Vladivostok Sakhalin Kamchatka)
ALL=0; FAMILY=both; DURATION=10; STREAMS=4; MODE=both; UDP=0; RATE=100M; OUT=""; CHECK=0; PORT=3333
declare -a SELECT=()
RETRIES=5; RETRY_DELAY=15
usage() {
cat <<'HELP'
MTS regional iPerf3 benchmark (default: Moscow, IPv4+IPv6, TCP up/down)
Usage: bash iperf-mts.sh [--all] [--server CITY] [-4|-6] [-t N] [-P N]
  --all             Test 15 unique MTS regional hosts
  --server NAME     City or hostname; repeatable (overrides --all)
  --list            List regions
  -4, --ipv4        IPv4 only
  -6, --ipv6        IPv6 only
  --upload          Client to server only
  --download        Server to client only
  --bidir           Simultaneous TCP directions
  --udp             Also test UDP both directions
  --udp-rate RATE   UDP target per test (default 100M)
  --retries N       Busy retries per test (default 5, max 20)
  --retry-delay N   Initial busy cooldown in seconds (default 15, max 300)
  --precheck        Only probe TCP port
  -t, --time N      Duration per test (default 10, max 300)
  -P, --parallel N  Parallel TCP connections (default 4, max 32)
  --port N          iperf3 port (default 3333)
  --out DIR         Save raw JSON, errors and CSV summary
  -h, --help        Help
HELP
}
die() { echo "ERROR: $*" >&2; exit 2; }
while (($#)); do
 case "$1" in
 --all) ALL=1;; --list) for i in "${!HOSTS[@]}"; do printf '%-20s %s\n' "${NAMES[i]}" "${HOSTS[i]}"; done; exit 0;;
 --server) (($#>1)) || die 'missing server'; SELECT+=("$2"); shift;;
 -4|--ipv4) FAMILY=4;; -6|--ipv6) FAMILY=6;;
 --upload) MODE=upload;; --download) MODE=download;; --bidir) MODE=bidir;;
 --udp) UDP=1;; --udp-rate) (($#>1)) || die 'missing rate'; RATE=$2; shift;;
 --retries) (($#>1)) || die 'missing retries'; RETRIES=$2; shift;;
 --retry-delay) (($#>1)) || die 'missing retry delay'; RETRY_DELAY=$2; shift;;
 --precheck) CHECK=1;;
 -t|--time) (($#>1)) || die 'missing duration'; DURATION=$2; shift;;
 -P|--parallel) (($#>1)) || die 'missing streams'; STREAMS=$2; shift;;
 --port) (($#>1)) || die 'missing port'; PORT=$2; shift;;
 --out) (($#>1)) || die 'missing directory'; OUT=$2; shift;;
 -h|--help) usage; exit 0;; *) die "unknown option: $1";;
 esac
 shift
done
for spec in "$DURATION:1:300" "$STREAMS:1:32" "$PORT:1:65535" "$RETRIES:0:20" "$RETRY_DELAY:1:300"; do
 IFS=: read -r n min max <<< "$spec"
 [[ $n =~ ^[0-9]+$ ]] && (( 10#$n >= min && 10#$n <= max )) || die "invalid numeric option: $n"
done
[[ $RATE =~ ^[1-9][0-9]*[KMG]?$ ]] || die 'invalid UDP rate'
command -v python3 >/dev/null || die 'python3 is required'
command -v timeout >/dev/null || die 'GNU timeout is required'
if (( ! CHECK )); then command -v iperf3 >/dev/null || die 'install iperf3: apt install iperf3'; fi
declare -a INDEX=()
if (("${#SELECT[@]}")); then
 for wanted in "${SELECT[@]}"; do
 found=0
 for i in "${!HOSTS[@]}"; do
 if [[ ( ${wanted,,} == spb && $i == 2 ) || ( ${wanted,,} == msk && $i == 0 ) || ${wanted,,} == "${NAMES[i],,}" || ${wanted,,} == "${HOSTS[i],,}" ]]; then
 seen=0; for j in "${INDEX[@]}"; do [[ $i == "$j" ]] && seen=1; done
 ((seen)) || INDEX+=("$i")
 found=1; break
 fi
 done
 ((found)) || die "unknown server: $wanted"
 done
elif ((ALL)); then INDEX=("${!HOSTS[@]}")
else INDEX=(0)
fi
FAMILIES=(4 6); [[ $FAMILY == both ]] || FAMILIES=("$FAMILY")
MODES=(upload download); [[ $MODE == both ]] || MODES=("$MODE")
[[ $MODE == bidir ]] && MODES=(bidir)
WORK=$(mktemp -d) || die mktemp
trap 'rm -rf -- "$WORK"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
CSV="$WORK/summary.csv"
echo 'city,hostname,ip_family,protocol,mode,status,upload_mbps,download_mbps,retransmits,loss_percent,jitter_ms,error' > "$CSV"
[[ -z $OUT ]] || mkdir -p -- "$OUT" || die 'output directory'
echo "MTS iPerf3 | servers: ${#INDEX[@]} | IP: $FAMILY | $DURATION sec | TCP streams: $STREAMS"
printf '%-20s %3s %-5s %-8s %-7s %10s %10s %8s\n' CITY IP PROTO MODE STATUS UP_Mbps DOWN_Mbps RETRANS
failed=0; completed=0; busy=0
QUEUE=()
declare -A READY=()
for i in "${INDEX[@]}"; do
 city=${NAMES[i]}; host=${HOSTS[i]}
 for ip in "${FAMILIES[@]}"; do
  if ! python3 - "$host" "$ip" <<'PY' >/dev/null 2>&1
import socket,sys
try: socket.getaddrinfo(sys.argv[1],None,socket.AF_INET6 if sys.argv[2]=='6' else socket.AF_INET)
except OSError: sys.exit(1)
PY
  then printf '%-20s %3s NO_DNS\n' "$city" "$ip"; continue; fi
  if ((CHECK)); then
   if python3 - "$host" "$ip" "$PORT" <<'PY' >/dev/null 2>&1
import socket,sys
try:
 for fam,typ,proto,_,addr in socket.getaddrinfo(sys.argv[1],int(sys.argv[3]),socket.AF_INET6 if sys.argv[2]=='6' else socket.AF_INET,socket.SOCK_STREAM):
  try:
   with socket.socket(fam,typ,proto) as s: s.settimeout(3); s.connect(addr)
   sys.exit(0)
  except OSError: pass
except OSError: pass
sys.exit(1)
PY
   then state=OPEN; else state=FAIL; failed=$((failed+1)); fi
   printf '%-20s %3s %s\n' "$city" "$ip" "$state"; continue
  fi
  PROTOS=(tcp); ((UDP)) && PROTOS+=(udp)
  for protocol in "${PROTOS[@]}"; do
   for mode in "${MODES[@]}"; do
    [[ $protocol == udp && $mode == bidir ]] && continue
    QUEUE+=("$i $ip $protocol $mode 0")
   done
  done
 done
done
while (("${#QUEUE[@]}")); do
  selected=-1; earliest=2147483647
  for q in "${!QUEUE[@]}"; do
    read -r idx _ <<< "${QUEUE[q]}"
    due=${READY[$idx]:-0}
    if (( due <= SECONDS )); then selected=$q; break; fi
    ((due<earliest)) && earliest=$due
  done
  if ((selected<0)); then
    wait_for=$((earliest-SECONDS)); ((wait_for<1)) && wait_for=1
    echo "Waiting ${wait_for}s for busy servers..."
    sleep "$wait_for"
    continue
  fi
  read -r i ip protocol mode attempt <<< "${QUEUE[selected]}"
  unset 'QUEUE[selected]'
  QUEUE=("${QUEUE[@]}")
  city=${NAMES[i]}; host=${HOSTS[i]}
    args=(-c "$host" -p "$PORT" "-$ip" -t "$DURATION" -J --connect-timeout 3000)
    if [[ $protocol == tcp ]]; then args+=(-P "$STREAMS"); else args+=(-u -b "$RATE"); fi
    [[ $mode == download ]] && args+=(-R)
    [[ $mode == bidir ]] && args+=(--bidir)
    file="$WORK/${i}_${ip}_${protocol}_${mode}.json"
    err="$WORK/${i}_${ip}_${protocol}_${mode}.stderr"
    if timeout --signal=TERM --kill-after=3 "$((DURATION+30))" iperf3 "${args[@]}" >"$file" 2>"$err"; then rc=0; else rc=$?; fi
    if grep -Eiq 'server is busy running a test|server is busy|server busy' "$file" "$err"; then
      if (( attempt < RETRIES )); then
        delay=$(( RETRY_DELAY * (attempt+1) )); ((delay>300)) && delay=300
        READY[$i]=$((SECONDS+delay))
        QUEUE+=("$i $ip $protocol $mode $((attempt+1))")
        printf '%-20s %3s %-5s %-8s BUSY (retry %s/%s in >=%ss)\n' "$city" "$ip" "$protocol" "$mode" "$((attempt+1))" "$RETRIES" "$delay"
        continue
      fi
      busy=$((busy+1))
    fi
    if python3 - "$CSV" "$city" "$host" "$ip" "$protocol" "$mode" "$file" "$err" "$rc" <<'PY'
import csv,json,sys
csvpath,city,host,ip,proto,mode,path,errpath,rc=sys.argv[1:]
try: obj=json.load(open(path,encoding='utf-8'))
except (OSError,ValueError): obj={}
end=obj.get('end') or {}
error=obj.get('error') or ''
if rc!='0' and not error:
 try: error=open(errpath,errors='replace').read().strip().splitlines()[-1][:160]
 except (OSError,IndexError): error='process exited '+rc
if not end and not error: error='missing summary'
def mbps(d):
 try: return round(float(d.get('bits_per_second',0))/1e6,2)
 except (AttributeError,ValueError,TypeError): return ''
sent=end.get('sum_sent') or {}
recv=end.get('sum_received') or {}
up=down=retrans=loss=jitter=''
if proto=='tcp':
 if mode=='upload': up=mbps(sent or recv)
 elif mode=='download': down=mbps(recv or sent)
 else:
  # Reject ambiguous version-specific bidir schemas rather than reporting false figures.
  a=end.get('sum_received') or end.get('sum_sent')
  b=end.get('sum_received_bidir_reverse') or end.get('sum_sent_bidir_reverse')
  if a and b: up=mbps(a); down=mbps(b)
  else: error=error or 'unknown bidir summary format'
 retrans=sent.get('retransmits','')
else:
 summ=recv or end.get('sum') or sent
 if mode=='upload': up=mbps(summ)
 else: down=mbps(summ)
 loss=summ.get('lost_percent','')
 jitter=summ.get('jitter_ms','')
status='BUSY' if 'server is busy' in error.lower() or 'server busy' in error.lower() else ('FAIL' if error else 'OK')
with open(csvpath,'a',newline='',encoding='utf-8') as f:
 csv.writer(f).writerow([city,host,ip,proto,mode,status,up,down,retrans,loss,jitter,error])
print(f'{city[:20]:20} {ip:>3} {proto:5} {mode:8} {status:7} {str(up):>10} {str(down):>10} {str(retrans):>8}')
if error: print('  error:',error)
if proto=='udp' and not error: print('  loss:',loss,'%; jitter:',jitter,'ms')
sys.exit(2 if status=='BUSY' else 1 if error else 0)
PY
    then :; else result=$?; if ((result==1)); then failed=$((failed+1)); fi; fi
    completed=$((completed+1))
    if [[ -n $OUT ]]; then
     cp -- "$file" "$OUT/${i}_${ip}_${protocol}_${mode}.json"
     cp -- "$err" "$OUT/${i}_${ip}_${protocol}_${mode}.stderr"
    fi

done
if [[ -n $OUT ]]; then cp -- "$CSV" "$OUT/summary.csv"; echo "Saved: $OUT"; fi
echo "Tests: $completed | Failed: $failed | Still busy: $busy"
((failed==0 && busy==0))
