#!/usr/bin/env bash
# VPS Audit: bounded, read-only-first Linux VPS inspection.
set -u
original_locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}"
export LC_ALL=C
mode=quick; json=; family_filter=; bind=; proxy=; browser=0; browser_dir=; lang=auto; iperf_target=
services_level=auto; interactive=auto; color_choice=auto; argv_count=$#
while [ "$#" -gt 0 ]; do
 x=$1; shift
 case "$x" in
 --quick) mode=quick;; --standard) mode=standard;; --full) mode=full;; --max) mode=max;;
 --interactive) interactive=yes;; --non-interactive) interactive=no;;
 --services=basic|--services=popular|--services=all|--services=none) services_level=${x#*=};;
 --color=auto|--color=always|--color=never) color_choice=${x#*=};;
 --json) json=-;; --json=*) json=$(printf %s "$x" | cut -d= -f2-);;
 --ipv4) family_filter=4;; --ipv6) family_filter=6;;
 --lang=ru|--ru) lang=ru;; --lang=en|--en) lang=en;; --lang=auto) lang=auto;;
 --interface=*) bind=$(printf %s "$x" | cut -d= -f2-);;
 --interface) [ "$#" -gt 0 ] || exit 2; bind=$1; shift;;
 --proxy=*) proxy=$(printf %s "$x" | cut -d= -f2-);;
 --proxy) [ "$#" -gt 0 ] || exit 2; proxy=$1; shift;;
 --browser) browser=1;; --browser-dir=*) browser_dir=$(printf %s "$x" | cut -d= -f2-); browser=1;;
 --iperf=*) iperf_target=$(printf %s "$x" | cut -d= -f2-);;
 --no-color) export NO_COLOR=1; color_choice=never;;
 --help|-h)
  printf '%s\n' 'VPS Audit — usage / справка'
  printf '%s\n' '  --quick | --standard | --full | --max'
  printf '%s\n' '  --interactive | --non-interactive'
  printf '%s\n' '  --services=basic|popular|all|none'
  printf '%s\n' '  --lang=auto|ru|en  --color=auto|always|never'
  printf '%s\n' '  --ipv4 | --ipv6  --json[=FILE]  --no-color'
  printf '%s\n' '  --interface=IFACE_OR_IP  --proxy=socks5h://HOST:PORT'
  printf '%s\n' '  --iperf=HOST:PORT   --browser [--browser-dir=PATH]'
  printf '%s\n' '  No args: interactive TTY wizard; non-TTY defaults to quick.'
  printf '%s\n' '  Quick: inventory; Standard: wider services; Full/Max: bounded load.'
  exit 0;;
 *) echo "Неизвестный параметр: $x" >&2; exit 2;;
 esac
done
# Preserve caller locale before deterministic parsing overrides.
requested_locale=$(printf '%s' "$original_locale" | tr '[:upper:]' '[:lower:]')
if [ "$lang" = auto ]; then
 case "$requested_locale" in ru*|ru_*|ru-*) lang=ru;; *) lang=en;; esac
fi
profile_heavy(){ [ "$mode" = full ] || [ "$mode" = max ]; }
profile_at_least_standard(){ [ "$mode" != quick ]; }
choose_tty(){
 local prompt=$1 default=$2 options=$3 answer
 while :; do
  printf '\n%s\n' "$prompt" >&9
  printf '%s\n' "$options" >&9
  printf '[%s] > ' "$default" >&9
  IFS= read -r answer <&9 || return 130
  answer=${answer:-$default}
  case "$answer" in q|Q|quit|exit|й|Й) return 130;; esac
  local limit
  limit=$(printf "%s\n" "$options" | grep -cE "^[0-9]+[[:space:]]" || true)
  if [[ "$answer" =~ ^[0-9]+$ ]] && ((answer>=1 && answer<=limit)); then REPLY=$answer; return 0; fi
  printf '%s\n' 'Invalid choice / Неверный выбор' >&9
 done
}
run_wizard(){
 exec 9<>/dev/tty || return 2
 printf '\n%s\n' '━━━━━━━━  VPS AUDIT  •  SETUP / НАСТРОЙКА  ━━━━━━━━' >&9
 printf '%s\n' 'Enter: recommended · q: exit / выход' >&9
 if [ "$lang" = ru ]; then
  choose_tty '01 / ПОЛНОТА ТЕСТА' 2 \
'1  ✓ Быстрый      Только обзор · минимальная нагрузка
2  ◆ Обычный      Обзор + расширенные сайты · без fio (рекомендуется)
3  ◈ Полный       CPU/крипто/диск/сеть + репутация · нагрузка
4  ★ Максимум     Увеличенные лимиты и полный каталог · максимальная нагрузка' || return $?
 else
  choose_tty '01 / TEST PROFILE' 2 \
'1  ✓ Quick        Inventory + lightweight websites
2  ◆ Standard     Wider service checks, no disk benchmark (recommended)
3  ◈ Full         CPU, crypto, disk, throughput and reputation
4  ★ Maximum      Larger bounded tests and complete catalog' || return $?
 fi
 case "$REPLY" in 1) mode=quick;;2) mode=standard;;3) mode=full;;4) mode=max;; esac
 choose_tty '02 / IP FAMILY / СЕМЕЙСТВО IP' 1 \
'1  IPv4 + IPv6
2  Только IPv4 / IPv4 only
3  Только IPv6 / IPv6 only' || return $?
 case "$REPLY" in 1) family_filter=;;2) family_filter=4;;3) family_filter=6;; esac
 choose_tty '03 / СЕРВИСЫ / SERVICES' 2 \
'1  Базовые / Basic: Google, ChatGPT, Claude, Gemini, YouTube
2  Популярные / Popular: + Netflix, Disney+, Spotify, Prime, Twitch...
3  Все / All: расширенный каталог + экспериментальные сигналы
4  Без сервисов / None (только системные проверки)' || return $?
 case "$REPLY" in 1) services_level=basic;;2) services_level=popular;;3) services_level=all;;4) services_level=none;; esac
 if profile_heavy; then
  choose_tty '04 / НАГРУЗКА И РЕСУРСЫ / LOAD' 1 \
'1  Рекомендованные пределы / Use profile limits
2  Назад к стандартному режиму / Downgrade to standard
3  Только обзор / Downgrade to quick' || return $?
  case "$REPLY" in 2) mode=standard;;3) mode=quick;; esac
 fi
 choose_tty '05 / ПОДТВЕРЖДЕНИЕ / CONFIRM' 1 \
'1  ▶ Запустить / Start
2  ✕ Отмена / Cancel' || return $?
 [ "$REPLY" = 1 ] || return 130
 exec 9>&-
 return 0
}
if [ "$interactive" = yes ] || { [ "$interactive" = auto ] && [ "$argv_count" -eq 0 ] && [ -t 1 ] && [ -r /dev/tty ]; }; then
 if ! run_wizard; then
  printf '%s\n' 'Отменено / Cancelled.' >&2
  exit 130
 fi
fi
if [ "$services_level" = auto ]; then
 case "$mode" in quick) services_level=basic;;standard) services_level=popular;;*) services_level=all;; esac
fi
if [ "$color_choice" = never ]; then export NO_COLOR=1; fi
if [ "$color_choice" = always ]; then export VPS_FORCE_COLOR=1; fi
if [ -n "$proxy" ] && [[ "$proxy" != socks5h://* && "$proxy" != socks5://* ]]; then
 echo "Поддерживаются только адреса SOCKS5" >&2; exit 2
fi
if [[ "$proxy" == *"@"* ]]; then echo "Не передавайте логин и пароль прокси в аргументах CLI" >&2; exit 2; fi
if [ "$json" = "-" ] && ! command -v python3 >/dev/null 2>&1; then
 echo "Для --json нужен Python 3" >&2; exit 3
fi
if [ "$json" = "-" ]; then exec 3>&1; exec 1>&2; fi
families=(4 6); [ -n "$family_filter" ] && families=("$family_filter")
curlopts=()
[ -n "$bind" ] && curlopts+=(--interface "$bind")
[ -n "$proxy" ] && curlopts+=(--proxy "$proxy")
curl_probe(){ command curl "${curlopts[@]}" "$@"; }
selected(){ [ -z "$family_filter" ] || [ "$family_filter" = "$1" ]; }
has(){ command -v "$1" >/dev/null 2>&1; }
if has locale && locale -a 2>/dev/null | grep -qiE '^(C\.utf8|C\.UTF-8)$'; then
 export LC_ALL=C.UTF-8
fi
if { [ -t 1 ] || [ "${VPS_FORCE_COLOR:-}" = 1 ]; } && [ -z "${NO_COLOR+x}" ] && { [ "${TERM:-}" != dumb ] || [ "${VPS_FORCE_COLOR:-}" = 1 ]; }; then
 CY=$'\033[1;36m'; GN=$'\033[1;32m'; YL=$'\033[1;33m'
 RD=$'\033[1;31m'; DM=$'\033[2m'; B=$'\033[1m'; R=$'\033[0m'
else CY= GN= YL= RD= DM= B= R=; fi
title_ru(){ case "$1" in
01) echo 'Система, железо и виртуализация';;
02) echo 'Память и дисковая система';;
03) echo 'VPN, ядро и криптография';;
04) echo 'Производительность CPU';;
05) echo 'IPv4, IPv6 и геолокация';;
06) echo 'Сеть и скорость';;
07) echo 'Репутация и доступность сервисов';;
08) echo 'Расхождения, пропуски и браузер';;
09) echo 'Сводка и рекомендации';;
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
'Effective capabilities') echo 'Capabilities процесса';;
'Disk benchmark') echo 'Тест диска';;
'Disk 4K randrw 70/30') echo 'Диск 4K, чтение/запись';;
'TUN character device') echo 'Устройство TUN';;
'IPv4 forwarding') echo 'Маршрутизация IPv4';;
'IPv6 forwarding') echo 'Маршрутизация IPv6';;
'Network namespace') echo 'Пространства имён';;
'Available TCP CC') echo 'Алгоритмы TCP';;
'Default qdisc') echo 'Очередь трафика';;
'Tool '*) echo "Утилита ${1#Tool }";;
'Capability '*) echo "Право ${1#Capability }";;
'IP risk verdict') echo 'Репутация IP';;
'Service checks') echo 'Проверка сервисов';;
'WireGuard module') echo 'WireGuard';;
'AmneziaWG module') echo 'AmneziaWG';;
'Quality score') echo 'Итоговый рейтинг';;
'Privacy') echo 'Конфиденциальность';;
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
label_en(){ case "$1" in
 'Частота CPU (видимая)') printf '%s\n' 'Visible CPU clock';;
 'Память (данные DMI)') printf '%s\n' 'Guest DMI memory';;
 'Сетевой адаптер') printf '%s\n' 'Network interface';;
 'Тип накопителя') printf '%s\n' 'Disk type caveat';;
 'Группы модулей') printf '%s\n' 'Kernel modules';;
 'ПРОВЕРКА ИНТЕРНЕТ-СВЯЗНОСТИ') printf '%s\n' 'Internet connectivity';;
 'Методика') printf '%s\n' 'Method';;
 'Сервисы') printf '%s\n' 'Services';;
 'IPv4 / IPv6 (выход)') printf '%s\n' 'Outbound IPv4 / IPv6';;
 'VPN маршрутизация 4/6') printf '%s\n' 'VPN forwarding 4/6';;
 'Региональные проверки') printf '%s\n' 'Service region probes';;
 'Ответов DNSBL') printf '%s\n' 'DNSBL lookups';;
 'Внимание: AmneziaWG') printf '%s\n' 'Attention: AmneziaWG';;
 'Внимание: IPv6 VPN') printf '%s\n' 'Attention: IPv6 VPN';;
 'Ограничение оценки') printf '%s\n' 'Interpretation limit';;
 'Нагрузочные тесты') printf '%s\n' 'Load benchmarks';;
 'Время выполнения') printf '%s\n' 'Elapsed time';;
 'Устройство TUN') printf '%s\n' 'TUN device';;
 'Доступно ОЗУ') printf '%s\n' 'Available RAM';;
 'Версия') printf '%s\n' 'Version';;
 *) printf '%s\n' "$1";; esac; }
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
headr(){ local n=$1 title=$2 rule size
 if [ "$lang" = ru ]; then title=$(title_ru "$n" "$title"); fi
 printf '\n%s  ━━ %s  %s%s\n' "$CY" "$n" "$title" "$R"
 size=$((UI_COLS-4))
 ((size>0)) || size=40
 printf -v rule '%*s' "$size" ''
 rule=${rule// /─}
 printf '%s  %s%s\n' "$DM" "$rule" "$R"
}
ui_columns(){
 if [ -t 1 ] && has tput; then UI_COLS=$(tput cols 2>/dev/null || echo 88); else UI_COLS=88; fi
 [[ "$UI_COLS" =~ ^[0-9]+$ ]] || UI_COLS=88
 ((UI_COLS<48)) && UI_COLS=48
 ((UI_COLS>130)) && UI_COLS=130
}
ui_columns
row(){
 local label=$1 val=$2 original=$2 color=$R pad=0 leftwidth=30 span=
 if [ "$lang" = ru ]; then label=$(label_ru "$label"); val=$(value_ru "$val"); else label=$(label_en "$label"); fi
 case "$original" in
 loaded|available|reachable|enabled|device_accessible|true) color=$GN;;
 *unknown*|*unavailable*|*'not detected'*|*not_detected*|*skipped*|*403*|*401*|*429*|false) color=$YL;;
 *100%*|*error*|*failed*) color=$RD;;
 esac
 if ((UI_COLS<75)); then
  printf '  %s%s%s\n  %s%s%s\n' "$DM" "$label" "$R" "$color" "$val" "$R"
  return
 fi
 leftwidth=$((UI_COLS/3))
 ((leftwidth>35)) && leftwidth=35
 pad=$((leftwidth-${#label}))
 ((pad<1)) && pad=1
 printf '  %s%s%s%*s ' "$DM" "$label" "$R" "$pad" ''
 span=$((UI_COLS-leftwidth-5))
 while (("${#val}">span)); do
  printf '%s%s%s\n' "$color" "${val:0:span}" "$R"
  val=${val:span}
  printf '%*s' "$((leftwidth+3))" ''
 done
 printf '%s%s%s\n' "$color" "$val" "$R"
}
ui_module_grid(){
 local names=$1 m status mark col=0 columns=1 w=31
 ((UI_COLS>=75)) && columns=2
 ((UI_COLS>=106)) && columns=3
 for m in $names; do
  status=$(mod "$m")
  case "$status" in loaded) mark="${GN}✓${R}";; available) mark="${CY}○${R}";; *) mark="${DM}·${R}";; esac
  printf '  %-20s %s%*s' "$m" "$mark" "$((w-23))" ''
  col=$((col+1))
  rec "module_$m" "$status"
  if ((col>=columns)); then printf '\n';col=0;fi
 done
 ((col==0)) || printf '\n'
}

sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
case "$mode" in
 quick) grade='I   ■□□□'; intensity='minimal'; note_ru='Без нагрузочных бенчмарков'; note_en='No load benchmarks';;
 standard) grade='II  ■■□□'; intensity='low'; note_ru='Расширенные сервисы, без тяжёлого диска';note_en='Wider services, no disk load';;
 full) grade='III ■■■□'; intensity='medium'; note_ru='Ограниченные CPU/диск/сеть';note_en='Bounded CPU/disk/network';;
 max) grade='IV  ■■■■'; intensity='high'; note_ru='Повышенная нагрузка и охват';note_en='Higher load and widest catalog';;
esac
fio_size=128M; fio_seconds=6; fio_min_kib=300000; bench_seconds=4; crypto_seconds=2; dl_bytes=25000000; up_mib=10
if [ "$mode" = max ]; then
 fio_size=256M; fio_seconds=10; fio_min_kib=450000; bench_seconds=8; crypto_seconds=4; dl_bytes=100000000; up_mib=20
fi
printf '\n%s  VPS AUDIT   v0.4.0%s\n' "$CY" "$R"
printf '  %s%s%s  ·  %s  ·  %s  ·  IPv%s\n' "$B" "$grade" "$R" "$mode" "$(date -u '+%F %T UTC')" "${family_filter:-4+6}"
if [ "$lang" = ru ]; then
 printf '  %s%s · %s · сервисы: %s%s\n' "$DM" "$intensity" "$note_ru" "$services_level" "$R"
else
 printf '  %s%s · %s · services: %s%s\n' "$DM" "$intensity" "$note_en" "$services_level" "$R"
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
flags=" $(awk -F: '/^flags[ \t]*:|^Features[ \t]*:/ {print $2;exit}' /proc/cpuinfo) "
cpu_group(){
 local items=$1 flag found=
 for flag in $items; do
  [[ "$flags" == *" $flag "* ]] && found="$found $flag"
 done
 found=${found# }
 printf '%s' "${found:-not exposed}"
}
row 'CPU crypto instructions' "$(cpu_group 'aes pclmulqdq vpclmulqdq vaes sha_ni sha1 sha2 sha3 sha512 pmull crc32')"
row 'CPU vector features' "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"
row 'CPU entropy & virtualization' "$(cpu_group 'rdrand rdseed vmx svm hypervisor')"
rec cpu_flags_crypto "$(cpu_group 'aes pclmulqdq vpclmulqdq vaes sha_ni sha1 sha2 sha3 sha512 pmull crc32')"
rec cpu_flags_vector "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"

if has lscpu; then
 freq=$(lscpu 2>/dev/null | awk -F: '/^CPU max MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}')
 if [ -z "$freq" ]; then freq=$(lscpu 2>/dev/null | awk -F: '/^CPU MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}'); fi
 [ -n "$freq" ] && row 'Частота CPU (видимая)' "$freq МГц"
fi
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
 ddr=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Type: (DDR[345]|LPDDR[345])/ {gsub(/^ +/,"",$2);print $2;exit}')
 speed=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Configured Memory Speed:/ {gsub(/^ +/,"",$2);print $2;exit}')
 if [ -n "$ddr" ]; then row 'Память (данные DMI)' "$ddr / $speed (видимые виртуальной машине)"; fi
fi
row 'Uptime' "$(uptime -p 2>/dev/null || echo unknown)"
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==2 {for(i=1;i<=NF;i++) if($i=="st") col=i} NR>2 && col {v=$col} END {print v}' || true)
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
has free && free -h | awk '/^Mem:/ {printf "  Доступно ОЗУ             %s\n",$7}'
if has ip && has ethtool; then
 nic=$(ip -4 route show default 2>/dev/null | awk 'NR==1 {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1);exit}}')
 if [ -n "$nic" ]; then
  driver=$(ethtool -i "$nic" 2>/dev/null | awk -F: '/^driver:/ {gsub(/^ +/,"",$2);print $2}')
  [ -n "$driver" ] || driver=unknown
  row 'Сетевой адаптер' "$nic / $driver"
  rec nic_driver "$driver"
 fi
fi
row 'Тип накопителя' 'QEMU/VirtIO и ROTA не подтверждают физический HDD/SSD'
if profile_heavy; then
 if has fio && has jq; then
  available_kib=$(df -Pk /var/tmp 2>/dev/null | awk 'END {print $4}')
  if [[ "$available_kib" =~ ^[0-9]+$ ]] && [ "$available_kib" -gt "$fio_min_kib" ]; then
   root=$(mktemp -d /var/tmp/vps-audit.XXXXXXXX) || root=
  else root=; row 'Disk 4K randrw 70/30' 'skipped: free space below 300 MiB'; fi
  if [ -n "$root" ]; then
   raw=$(fio --name=probe --filename="$root/data" --size="$fio_size" --rw=randrw --rwmixread=70 --bs=4k --direct=1 --ioengine=libaio --iodepth=16 --numjobs=1 --runtime="$fio_seconds" --time_based --group_reporting --eta=never --output-format=json 2>/dev/null || true)
   rm -rf -- "$root"
   disk=$(printf %s "$raw" | jq -r 'if .jobs[0].error == 0 then "read " + (.jobs[0].read.iops|floor|tostring) + " / write " + (.jobs[0].write.iops|floor|tostring) + " IOPS" else empty end' 2>/dev/null)
   row 'Disk 4K randrw 70/30' "$disk"; rec disk "$disk"
  fi
 else row 'Disk benchmark' 'fio/jq missing'; fi
else row 'Disk benchmark' 'skipped (--full)'; fi
headr 03 'VPN / KERNEL FEATURES'
row 'Группы модулей' '✓ загружен   ○ доступен   · не обнаружен'
ui_module_grid 'wireguard amneziawg tun udp_tunnel ip6_udp_tunnel chacha20poly1305 libchacha20poly1305'
ui_module_grid 'nf_tables nf_conntrack nf_nat nf_tproxy_ipv4 nf_tproxy_ipv6 xt_TPROXY xt_socket xt_MASQUERADE'
ui_module_grid 'tcp_bbr sch_fq sch_cake tls xfrm_user af_key esp4 esp6 ah4 ah6'
ui_module_grid 'ip6_tunnel ip_tunnel sit vxlan ip_set br_netfilter veth'
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
row 'IPv4 forwarding' "$(sys net.ipv4.ip_forward)"
row 'IPv6 forwarding' "$(sys net.ipv6.conf.all.forwarding)"
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
for tool in wg wg-quick awg openvpn ipsec strongswan xray sing-box hysteria nft iptables ip6tables ip netns; do
 if [ "$tool" = netns ]; then continue; fi
 if has "$tool"; then state=available; else state=not_detected; fi
 row "Tool $tool" "$state"; rec "tool_$tool" "$state"
done
# Versions are user-visible program versions, not tunnel/protocol capability proof.
for program in wg awg openvpn xray sing-box hysteria iperf3; do
 has "$program" || continue
 case "$program" in
  openvpn) ver=$("$program" --version 2>/dev/null | head -1);;
  *) ver=$("$program" version 2>/dev/null | head -1);;
 esac
 if [ -z "$ver" ] || [ "$ver" = unknown ]; then
  ver=$("$program" --version 2>/dev/null | head -1)
 fi
 ver=$(printf '%s' "$ver" | cut -c 1-95)
 [ -n "$ver" ] || ver=unknown
 row "Версия $program" "$ver"
 rec "version_$program" "$ver"
done
for module in wireguard amneziawg; do
 if has modinfo; then
  ver=$(modinfo -F version "$module" 2>/dev/null | head -1)
  [ -n "$ver" ] && row "Версия модуля $module" "$ver"
 fi
done
# Probe config flags without changing kernel settings. Unknown when config is unavailable.
kernel_conf="/boot/config-$(uname -r)"
if [ -r "$kernel_conf" ]; then
 for flag in CONFIG_WIREGUARD CONFIG_CRYPTO_CHACHA20 CONFIG_CRYPTO_POLY1305 CONFIG_TUN CONFIG_NF_TABLES CONFIG_NF_CONNTRACK CONFIG_NETFILTER_XT_TARGET_TPROXY CONFIG_XFRM CONFIG_INET_ESP CONFIG_IPV6 CONFIG_TCP_CONG_BBR CONFIG_NET_SCH_CAKE CONFIG_TLS CONFIG_VIRTIO_NET; do
  setting=$(grep -m1 "^$flag=" "$kernel_conf" | cut -d= -f2)
  [ -n "$setting" ] || setting=unknown
  row "$flag" "$setting"
  rec "config_$flag" "$setting"
 done
fi
if [ -e /proc/self/ns/net ]; then row 'Network namespace' available; fi
cap_hex=$(awk '/^CapEff:/ {print $2}' /proc/self/status 2>/dev/null)
if [[ "$cap_hex" =~ ^[[:xdigit:]]+$ ]]; then
 for capability in NET_ADMIN NET_RAW; do
  bit=12; [ "$capability" = NET_RAW ] && bit=13
  cap_state=permission_denied
  if (( (16#$cap_hex & (1 << bit)) != 0 )); then cap_state=enabled; fi
  row "Capability $capability" "$cap_state"
  rec "cap_$capability" "$cap_state"
 done
fi
row 'Available TCP CC' "$(sys net.ipv4.tcp_available_congestion_control)"
row 'Default qdisc' "$(sys net.core.default_qdisc)"
headr 04 'CPU / CRYPTO'
has openssl && row OpenSSL "$(openssl version)"
for algo in aes-128-gcm aes-256-gcm chacha20-poly1305; do
 if profile_heavy && has openssl; then
  raw=$(openssl speed -elapsed -seconds "$crypto_seconds" -bytes 8192 -evp "$algo" -aead 2>/dev/null | tail -1)
  if [[ "$raw" == *k ]]; then
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed MB/s"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else row "$algo" 'skipped (--full)'; fi
done
if profile_heavy && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time="$bench_seconds" --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps events/s"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if valid "$family" "$addr"; then
  row "IPv$family outbound" "$addr"; rec "ipv$family" "$addr"
  if has getent; then
   ptr=$(getent hosts "$addr" 2>/dev/null | awk 'NR==1{print $2}')
   [ -n "$ptr" ] || ptr=unknown
   row "IPv$family reverse DNS (PTR)" "$ptr"
   rec "rdns_$family" "$ptr"
  fi
  geo_url=https://ipinfo.io/country
  [ "$family" = 6 ] && geo_url=https://v6.ipinfo.io/country
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 "$geo_url" 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo='unknown (нет ответа или отказ источника)'
  row "IPv$family IPinfo country" "$geo"; rec "country_$family" "$geo"
  if has jq; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   cc=$(printf %s "$info" | jq -r 'if .success == true then .country_code else empty end' 2>/dev/null)
   asn=$(printf %s "$info" | jq -r 'if .success == true then (.connection.asn|tostring) else empty end' 2>/dev/null)
   [[ "$cc" =~ ^[A-Z]{2}$ ]] || cc=unknown
   [[ "$asn" =~ ^[0-9]+$ ]] || asn=unknown
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
   if profile_heavy; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    [ -n "$registry" ] || registry=unknown
    [ -n "$network" ] || network=unknown
    [ -n "$startip" ] || startip=unknown
    [ -n "$endip" ] || endip=unknown
    row "IPv$family RDAP registry" "$registry / $network"
    row "IPv$family RDAP range" "$startip - $endip"
    rec "rdap_country_$family" "$registry"
    rec "rdap_network_$family" "$network"
    rec "rdap_range_$family" "$startip - $endip"
     # BGP origin differs conceptually from RDAP allocation ASN.
     bgp=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://stat.ripe.net/data/network-info/data.json?resource=$addr" 2>/dev/null || true)
     bgp_prefix=$(printf '%s' "$bgp" | jq -r '.data.prefix // empty' 2>/dev/null)
     bgp_asns=$(printf '%s' "$bgp" | jq -r '(.data.asns // []) | map(tostring) | join(", ")' 2>/dev/null)
     [ -n "$bgp_prefix" ] || bgp_prefix=unknown
     [ -n "$bgp_asns" ] || bgp_asns=unknown
     row "IPv$family BGP origin" "$bgp_prefix / ASN $bgp_asns (RIPEstat)"
     rec "bgp_prefix_$family" "$bgp_prefix"
     rec "bgp_origins_$family" "$bgp_asns"
     if [[ "$asn" =~ ^[0-9]+$ ]]; then
      pdb=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://www.peeringdb.com/api/net?asn=$asn" 2>/dev/null || true)
      info_type=$(printf '%s' "$pdb" | jq -r '.data[0].info_type // "unknown"' 2>/dev/null)
      [ -n "$info_type" ] || info_type=unknown
      row "IPv$family PeeringDB" "$info_type (самоописание оператора)"
      rec "peeringdb_type_$family" "$info_type"
     fi
    fi
    if profile_heavy; then
     # Public, unauthenticated external classifiers: results are source claims, not facts.
     intel=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://api.ipapi.is/?q=$addr" 2>/dev/null || true)
     for property in is_datacenter is_vpn is_proxy is_tor is_abuser; do
      state=$(printf '%s' "$intel" | jq -r --arg k "$property" 'if has($k) and .[$k] != null then (.[$k] | tostring) else "unknown" end' 2>/dev/null)
      [ -n "$state" ] || state=unknown
      case "$property" in
       is_datacenter) title=datacenter;; is_vpn) title=VPN;;
       is_proxy) title=proxy;; is_tor) title=Tor;;
       is_abuser) title=abuser;; esac
      row "IPv$family ipapi.is $title" "$state (заявление источника)"
      rec "ipapi.$property.$family" "$state"
     done
     result=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://proxycheck.io/v2/$addr?vpn=1&risk=1" 2>/dev/null || true)
     pstatus=$(printf '%s' "$result" | jq -r '.status // "unknown"' 2>/dev/null)
     proxy_flag=$(printf '%s' "$result" | jq -r --arg ip "$addr" '.[$ip].proxy // "unknown"' 2>/dev/null)
     proxy_type=$(printf '%s' "$result" | jq -r --arg ip "$addr" '.[$ip].type // "unknown"' 2>/dev/null)
     proxy_risk=$(printf '%s' "$result" | jq -r --arg ip "$addr" '.[$ip].risk // "unknown"' 2>/dev/null)
     [ -n "$pstatus" ] || pstatus=unknown
     if [ "$pstatus" != ok ]; then
      proxy_flag=unknown; proxy_type=unknown; proxy_risk=unknown
     fi
     row "IPv$family proxycheck.io" "proxy=$proxy_flag, тип=$proxy_type, риск=$proxy_risk (источник)"
     rec "proxycheck_$family" "$pstatus:$proxy_flag:$proxy_type:$proxy_risk"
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
if profile_heavy && has curl; then
 for fam in "${families[@]}"; do
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' 'https://speed.cloudflare.com/__down?bytes=$dl_bytes' 2>/dev/null || true)
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [ -n "$speed" ]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   row "IPv$fam download" "$mbps Mbps / 25 MB"; rec "download_$fam" "$mbps"
  else row "IPv$fam download" unavailable; fi
 done
if has mktemp && has curl; then
  payload=$(mktemp /var/tmp/vps-audit-upload.XXXXXXXX) || payload=
  if [ -n "$payload" ]; then
   if dd if=/dev/urandom of="$payload" bs=1M count="$up_mib" status=none 2>/dev/null; then
    for fam in 4 6; do
     selected "$fam" || continue
     answer=$(curl_probe "-$fam" -sS --connect-timeout 4 --max-time 20 -o /dev/null \
        -H 'Content-Type: application/octet-stream' --data-binary @"$payload" \
        -w '%{http_code} %{speed_upload} %{size_upload}' \
        'https://speed.cloudflare.com/__up' 2>/dev/null || true)
     read -r status speed bytes <<< "$answer"
     if [[ "$status" =~ ^2[0-9][0-9]$ ]] && [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
      mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
      row "IPv$fam upload" "$mbps Mbps / 10 MiB (HTTP burst)"
      rec "upload_$fam" "$mbps"
     else row "IPv$fam upload" 'недоступно / ошибка upload'; fi
    done
   else row 'Upload speed' 'пропущен: нет прав на временный файл'; fi
   rm -f -- "$payload"
  fi
 fi
else row Bandwidth 'skipped (--full)'; fi
if [ -n "$iperf_target" ]; then
 if ! profile_heavy; then
  row iperf3 'пропущен: требуется --full'
 elif ! has iperf3 || ! has jq; then
  row iperf3 'пропущен: необходимы iperf3 и jq'
 else
  iperf_host=$(printf '%s' "$iperf_target" | sed -E 's/:[0-9]+$//')
  iperf_port=$(printf '%s' "$iperf_target" | sed -nE 's/^.*:([0-9]+)$/\1/p')
  if [[ ! "$iperf_host" =~ ^[A-Za-z0-9.-]+$ ]] || [[ ! "$iperf_port" =~ ^[0-9]+$ ]] || [ "$iperf_port" -lt 1 ] || [ "$iperf_port" -gt 65535 ]; then
   row iperf3 'некорректный HOST:PORT, тест пропущен'
  else
   for fam in 4 6; do
    selected "$fam" || continue
    for direction in upload download udp; do
     args=("-$fam" -c "$iperf_host" -p "$iperf_port" -t 5 -J)
     case "$direction" in
      download) args+=(-R);;
      udp) args+=(-u -b 20M);;
     esac
     result=$(iperf3 "${args[@]}" 2>/dev/null || true)
     if [[ "$result" == *'busy'* ]] || [[ "$result" == *'another test'* ]]; then
      sleep 2
      result=$(iperf3 "${args[@]}" 2>/dev/null || true)
     fi
     speed=$(printf '%s' "$result" | jq -r '(.end.sum_received.bits_per_second // .end.sum_sent.bits_per_second // 0) / 1000000 | if .>0 then (.*100|round)/100 else empty end' 2>/dev/null)
     if [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
      title="IPv$fam TCP $direction"; [ "$direction" = udp ] && title="IPv$fam UDP upload"
      row "$title" "$speed Мбит/с (iperf3, 5 с)"
      rec "iperf_$fam-$direction" "$speed"
      if [ "$direction" = udp ]; then
       loss=$(printf '%s' "$result" | jq -r '.end.sum.lost_percent // empty' 2>/dev/null)
       [ -n "$loss" ] && row "IPv$fam потери UDP" "$loss%"
      fi
     else row "IPv$fam iperf3 $direction" 'недоступно / сервер занят / ошибка'; fi
    done
   done
  fi
 fi
fi
if has curl && profile_at_least_standard && [ "$services_level" != none ]; then
  probe_sites=(
    'Google|https://www.google.com/generate_204|204'
    'Apple|https://captive.apple.com/hotspot-detect.html|200'
    'Microsoft|http://www.msftconnecttest.com/connecttest.txt|200'
  )
  healthy=0; checked=0
  for probe in "${probe_sites[@]}"; do
   IFS='|' read -r name url expected <<< "$probe"
   for fam in "${families[@]}"; do
    response=$(curl_probe "-$fam" -sS -L --connect-timeout 2 --max-time 5 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || true)
    checked=$((checked+1))
    outcome=unknown
    if [ "$response" = "$expected" ]; then
     outcome=http_expected; healthy=$((healthy+1))
    fi
    rec "connectivity_$fam" "$name:$response:$outcome"
   done
  done
  row 'Сетевые контрольные точки' "$healthy/$checked HTTP-ответов совпали с ожидаемыми (не доказательство доступа)"
fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
row 'IP risk verdict' 'unknown; do not infer cleanliness from a single source'
if profile_heavy && has getent && selected 4 && [ -z "$proxy" ]; then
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
# Region means a country signaled by that service, NEVER by GeoIP or CDN.
service_timeout=4
[ "$mode" = standard ] && service_timeout=5
profile_heavy && service_timeout=7
[ "$mode" = max ] && service_timeout=9
region_json(){
 if has jq; then printf '%s' "$1" | jq -r "$2 // empty" 2>/dev/null | head -1
 elif has python3; then
  printf '%s' "$1" | python3 -c 'import json,sys
try:
 x=json.load(sys.stdin)
 for key in sys.argv[1].split("."): x=x[int(key)] if key.isdigit() else x[key]
 print(x if isinstance(x,str) else "")
except (ValueError,TypeError,KeyError,IndexError): pass' "$2" 2>/dev/null
 fi
}
region_probe(){
 local svc=$1 family=$2 url= selector= pattern= body= val= headers=()
 REGION=; REGION_REASON=unknown; REGION_SOURCE=
 case "$svc" in
 google) url='https://accounts.google.com/v3/signin/identifier?flowName=GlifSetupAndroid'; pattern='name="region"[[:space:]]+value="([A-Z]{2})"' ;;
 youtube|youtube_premium) url='https://www.youtube.com/sw.js_data'; pattern='"INNERTUBE_CONTEXT_GL"[[:space:]]*:[[:space:]]*"([A-Z]{2})"' ;;
 chatgpt) url='https://ab.chatgpt.com/v1/initialize'; pattern='"country"[[:space:]]*:[[:space:]]*"([A-Z]{2})"' ;;
 claude) url='https://claude.ai/api/bootstrap'; selector='.country // .region.country' ;;
 gemini) url='https://gemini.google.com/app'; REGION_REASON=unsupported_public_region_marker ;;
 netflix) url='https://api.fast.com/netflix/speedtest/v2?https=true&urlCount=1'; selector='.client.location.country' ;;
 disney) url='https://www.disneyplus.com/'; REGION_REASON=unsupported_public_region_marker ;;
 spotify) url='https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1'; selector='.country' ;;
 twitch) url='https://www.twitch.tv/'; pattern='"countryCode"[[:space:]]*:[[:space:]]*"([A-Z]{2})"' ;;
 reddit) url='https://www.reddit.com/api/v1/not-found'; pattern='country code:[[:space:]]*([A-Z]{2})' ;;
 tiktok) url='https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988'; selector='.body.appProps.region' ;;
 apple) url='https://gspe1-ssl.ls.apple.com/pep/gcc' ;;
 steam) url='https://store.steampowered.com/'; pattern='steamCountry=([A-Z]{2})'; headers=(-i) ;;
 microsoft) url='https://login.live.com/'; pattern='"sRequestCountry"[[:space:]]*:[[:space:]]*"([A-Z]{2})"' ;;
 jetbrains) url='https://data.services.jetbrains.com/geo'; selector='.code' ;;
 ookla) url='https://www.speedtest.net/api/js/config-sdk'; selector='.location.countryCode' ;;
 playstation) url='https://www.playstation.com/'; pattern='[Cc]ookie:[[:space:]]*country=([A-Z]{2})'; headers=(-i) ;;
 primevideo) url='https://www.primevideo.com/'; REGION_REASON=unsupported_public_region_marker ;;
 hulu) url='https://www.hulu.com/'; REGION_REASON=unsupported_public_region_marker ;;
 max) url='https://www.max.com/'; REGION_REASON=unsupported_public_region_marker ;;
 google_search) url='https://www.google.com/search?q=example'; REGION_REASON=unsupported_public_region_marker ;;
 amazon) url='https://www.amazon.com/'; REGION_REASON=unsupported_public_region_marker ;;
 grok) url='https://grok.com/'; REGION_REASON=unsupported_public_region_marker ;;
 qwen) url='https://chat.qwen.ai/'; REGION_REASON=unsupported_public_region_marker ;;
 esac
 REGION_SOURCE=$url
 if [ "$REGION_REASON" = unsupported_public_region_marker ]; then return 0; fi
 body=$(curl_probe "-$family" -sS -L --compressed --connect-timeout 2 --max-time "$service_timeout" --max-filesize 900000 "${headers[@]}" "$url" 2>/dev/null || true)
 if [ -n "$selector" ]; then REGION=$(region_json "$body" "$selector"); fi
 if [ -z "$REGION" ] && [ -n "$pattern" ] && [[ "$body" =~ $pattern ]]; then REGION=${BASH_REMATCH[1]}; fi
 if [ "$svc" = apple ]; then val=$(printf '%s' "$body" | tr -d '\r\n '); [[ "$val" =~ ^[A-Z]{2}$ ]] && REGION=$val; fi
 if [[ "$REGION" =~ ^[A-Z]{2}$ ]]; then REGION_REASON=service_marker
 elif [ -z "$body" ]; then REGION_REASON=network_or_auth
 else REGION_REASON=marker_unavailable; fi
}
region_label(){
 case "$1" in
 google) echo 'Google Accounts';; youtube) echo YouTube;; youtube_premium) echo 'YouTube Premium';;
 chatgpt) echo ChatGPT;; claude) echo Claude;; gemini) echo Gemini;;
 netflix) echo Netflix;; disney) echo Disney+;; spotify) echo Spotify;;
 twitch) echo Twitch;; reddit) echo Reddit;; tiktok) echo TikTok;;
 apple) echo Apple;; steam) echo Steam;; microsoft) echo Microsoft;;
 jetbrains) echo JetBrains;; ookla) echo 'Ookla / Speedtest';; playstation) echo PlayStation;;
 primevideo) echo 'Prime Video';; hulu) echo Hulu;; max) echo 'HBO Max';;
 google_search) echo 'Google Search';; amazon) echo Amazon;; grok) echo Grok;; qwen) echo Qwen;;
 esac
}
service_cell(){
 local value=$1 padded
 if [[ "$value" =~ ^[A-Z]{2}$ ]]; then
  printf -v padded '%-9s' "✓ $value"
  printf '%s%s%s' "$GN" "$padded" "$R"
 else
  printf -v padded '%-9s' '—'
  printf '%s%s%s' "$YL" "$padded" "$R"
 fi
}
if [ "$services_level" != none ] && has curl; then
 catalog='google youtube chatgpt claude gemini'
 if [ "$services_level" = popular ] || [ "$services_level" = all ]; then
  catalog="$catalog netflix disney spotify twitch reddit tiktok apple steam microsoft jetbrains ookla playstation"
 fi
 if [ "$services_level" = all ]; then
  catalog="$catalog primevideo hulu max youtube_premium google_search amazon grok qwen"
 fi
 if [ -n "$proxy" ]; then
  row 'SOCKS5h' 'Семейство выходного IP определяется прокси; IPv4/IPv6 в таблице не подтверждены'
 fi
 printf '  %s%-22s │ %-9s │ %-9s%s\n' "$CY" "$( [ "$lang" = ru ] && echo 'Сервис' || echo 'Service' )" IPv4 IPv6 "$R"
 printf '  %s%s%s\n' "$DM" '───────────────────────┼───────────┼───────────' "$R"
 for svc in $catalog; do
  r4='—';r6='—'
  region_dir=$(mktemp -d) || region_dir=
  if [ -n "$region_dir" ]; then
   # Only two parallel requests, one per IP family. No unbounded background jobs.
   for fam in "${families[@]}"; do
    (
     region_probe "$svc" "$fam"
     printf '%s|%s|%s\n' "${REGION:-unknown}" "$REGION_REASON" "$REGION_SOURCE" > "$region_dir/$fam"
    ) &
   done
   wait
  fi
  for fam in "${families[@]}"; do
   if [ -n "$region_dir" ] && [ -r "$region_dir/$fam" ]; then
    IFS='|' read -r country reason source < "$region_dir/$fam"
   else
    region_probe "$svc" "$fam"
    country=${REGION:-unknown}
    reason=$REGION_REASON; source=$REGION_SOURCE
   fi
   [ -n "$country" ] || country=unknown
   if [ "$fam" = 4 ]; then r4=$country; else r6=$country; fi
   rec service_region "$svc|$fam|$country|$reason|$source"
  done
  [ -z "$region_dir" ] || rm -rf -- "$region_dir"
  [ "$r4" = unknown ] && r4='—'
  [ "$r6" = unknown ] && r6='—'
  if ((UI_COLS<60)); then
   printf '  %s  IPv4:%s  IPv6:%s\n' "$(region_label "$svc")" "$r4" "$r6"
  else
   printf '  %-22s │ %s │ %s\n' "$(region_label "$svc")" "$(service_cell "$r4")" "$(service_cell "$r6")"
  fi
 done
 printf '  %s%s%s\n' "$DM" '───────────────────────┴───────────┴───────────' "$R"
 row 'Методика' "$( [ "$lang" = ru ] && echo 'Страна из ответа сервиса; отсутствие не означает блокировку.' || echo 'Service-provided country only; missing does not prove a block.' )"
elif [ "$services_level" = none ]; then
 row 'Сервисы' 'отключены / disabled'
else
 row 'Сервисы' 'curl is not installed'
fi
headr 08 'ATTENTION / BROWSER'
if [ "$browser" = 1 ]; then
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
else
 row Browser 'пропущено (доступен --browser; Chromium нужен отдельно)'
 rec browser_status skipped_not_requested
fi
# Highlight conflicting GeoIP sources without fabricating a consensus.
for fam in 4 6; do
 selected "$fam" || continue
 a=$(awk -F '\t' -v f="$fam" '$1=="country_" f {v=$2} END{print v}' "$tmp")
 b=$(awk -F '\t' -v f="$fam" '$1=="country_ipwho_" f {v=$2} END{print v}' "$tmp")
 if [[ "$a" =~ ^[A-Z]{2}$ ]] && [[ "$b" =~ ^[A-Z]{2}$ ]] && [ "$a" != "$b" ]; then
  row "IPv$fam расхождение GeoIP" "IPinfo=$a / ipwho.is=$b (не ошибка сети)"
  rec "geo_discrepancy_$fam" "$a:$b"
 fi
done
headr 09 'FINAL SUMMARY'
row 'WireGuard module' "$(mod wireguard)"
row 'AmneziaWG module' "$(mod amneziawg)"
row 'Quality score' 'not issued without comparable benchmarks'
row 'Privacy' 'review outbound IP and route before sharing'
if [ "$lang" = ru ]; then
 printf '\n%s  ┌──────────────────────────────────────────────────────────────┐%s\n' "$CY" "$R"
 printf '%s  │  СВОДКА ПО ВАЖНЫМ ПАРАМЕТРАМ                                │%s\n' "$CY" "$R"
 printf '%s  └──────────────────────────────────────────────────────────────┘%s\n' "$CY" "$R"
else
 echo
 echo '  SUMMARY / OBSERVATIONS'
fi
wg_status=$(mod wireguard)
awg_status=$(mod amneziawg)
ip4_status=$(awk -F '\t' '$1=="ipv4"{v=$2} END{print v}' "$tmp")
ip6_status=$(awk -F '\t' '$1=="ipv6"{v=$2} END{print v}' "$tmp")
[ -n "$ip4_status" ] || ip4_status='не проверялся'
[ -n "$ip6_status" ] || ip6_status='не проверялся'
row 'IPv4 / IPv6 (выход)' "$ip4_status / $ip6_status"
row 'WireGuard / AmneziaWG' "$wg_status / $awg_status (модуль ≠ рабочий туннель)"
fw4=$(sys net.ipv4.ip_forward); fw6=$(sys net.ipv6.conf.all.forwarding)
row 'VPN маршрутизация 4/6' "$fw4 / $fw6 (0 = отключена)"
checks_count=$(awk -F '\t' '$1=="service_region"{n++} END{print n+0}' "$tmp")
unknown_services=$(awk -F '\t' '$1=="service_region" && $2 ~ /[|]unknown[|]/{n++} END{print n+0}' "$tmp")
row 'Региональные проверки' "$checks_count; без страны: $unknown_services"
dnsbl_count=$(awk -F '\t' '$1 ~ /^dnsbl_/{n++} END{print n+0}' "$tmp")
row 'Ответов DNSBL' "$dnsbl_count (нет ответа ≠ чистый IP)"
if [ "$awg_status" = 'not detected' ]; then
 row 'Внимание: AmneziaWG' 'модуль не найден; это не доказывает несовместимость ядра'
fi
if [ "$fw6" = 0 ] && [ -n "$ip6_status" ] && [ "$ip6_status" != unavailable ]; then
 row 'Внимание: IPv6 VPN' 'внешний IPv6 есть, но IPv6 forwarding отключён'
fi
row 'Ограничение оценки' 'HTTP 200/403 не доказывает доступность аккаунта или AI-модели'
row 'Нагрузочные тесты' 'результаты зависят от хостера, квот и соседей VPS'
row 'Время выполнения' "$SECONDS с"
rec elapsed_seconds "$SECONDS"

if [ -n "$json" ]; then
 if [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Файл уже существует, перезапись запрещена: $json" >&2; exit 1; fi
 if ! has python3; then echo 'Для экспорта JSON нужен Python 3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from datetime import datetime,timezone
data={}
checks=[]
def source_for(k):
 if k.startswith('country_ipwho_'): return 'https://ipwho.is/'
 if k=='country_6': return 'https://v6.ipinfo.io/country'
 if k.startswith('country_'): return 'https://ipinfo.io/country'
 if k.startswith('rdap_'): return 'https://rdap.org/ip/'
 if k.startswith('ipapi.'): return 'https://api.ipapi.is/'
 if k.startswith('bgp_'): return 'https://stat.ripe.net/data/network-info/data.json'
 if k.startswith('peeringdb_'): return 'https://www.peeringdb.com/api/net'
 if k.startswith('rdns_'): return 'system resolver (reverse DNS)'
 if k.startswith('region_google_accounts_'): return 'https://accounts.google.com/v3/signin/identifier'
 if k.startswith('region_chatgpt_'): return 'https://ab.chatgpt.com/v1/initialize'
 if k.startswith('region_claude_'): return 'https://claude.ai/api/bootstrap'
 if k.startswith('upload_') or k.startswith('download_'): return 'https://speed.cloudflare.com/'
 if k.startswith('iperf_'): return 'user-specified iperf3 server'
 if k.startswith('connectivity_'): return 'Google generate_204 / Apple captive / Microsoft NCSI'
 if k.startswith('proxycheck_'): return 'https://proxycheck.io/api/'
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
 if k=='service_http' or k=='service_region': return 'unknown'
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
  if k=='service_region':
   parts=v.split('|',4)
   if len(parts)==5:
    svc,family,country,reason,url=parts
    known=(len(country)==2 and country.isalpha() and country.isupper())
    check.update({
      'service':svc,
      'family':'IPv'+family,
      'country':country if known else None,
      'source':url,
      'reason':None if known else reason,
      'status':'available' if known else 'unknown',
      'evidence':'Service-owned country marker; not GeoIP or model access',
      'method':'GET',
      'parser_version':'service-region-v1'
    })
  if k=='service_http':
   parts=v.split(':',4)
   if len(parts)==5:
    name,family,code,verdict,url=parts
    check.update({'service':name,'family':'IPv'+family,'http_status':int(code) if code.isdigit() else None,'url':url,'method':'GET','evidence':'HTTP status only','parser_version':'http-v1','result':verdict,'country':None,'observed_ip':None})
    check['reason']='HTTP response does not prove service/model access or country'
  if k.startswith('region_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'Unstable internal or page region marker, not verified account or model availability','parser_version':'region-v1','result':'unknown' if v=='unknown' else 'marker_observed'})
  if k.startswith('youtube_gl_'):
   check.update({'country':v if v!='unknown' else None,'evidence':'YouTube internal page marker, not verified account region','parser_version':'youtube-gl-v1'})
  if k.startswith('cf_trace_'):
   check.update({'evidence':'Cloudflare edge data, not Claude model region','parser_version':'cf-trace-v1'})
  if k=='ipv6_source':
   check['reason']='This probes one explicit source; failure may be egress, endpoint or NAT'
  checks.append(check)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.4.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
 'results':data,
 'checks':checks,
 'summary':{
  'checks_total':len(checks),
  'checks_by_status':{status:sum(c['status']==status for c in checks) for status in sorted(set(c['status'] for c in checks))},
  'service_http_checks':sum(c['id']=='service_http' for c in checks),
  'service_region_checks':sum(c['id']=='service_region' for c in checks),
  'service_regions_identified':sum(c['id']=='service_region' and c.get('country') is not None for c in checks),
  'model_access_verified':False,
  'global_quality_score':None
 },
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
