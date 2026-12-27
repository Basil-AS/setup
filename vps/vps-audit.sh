#!/usr/bin/env bash
# VPS Audit: bounded, read-only-first Linux VPS inspection.
set -u
VERSION=1.2.0
verbose=0; no_live=0; no_color=0; help_requested=0; started_seconds=$SECONDS
original_locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}"
export LC_ALL=C
mode=quick; json=''; family_filter=''; bind=''; proxy=''; browser=0; browser_dir=''; lang=ru; iperf_target=''; speedtest_region=''
services_level=auto; interactive=auto; color_choice=auto; argv_count=$#
ipregion_mode=0; ai_only=0; emoji=1; mask_ip=0; geoip_breakdown=0; show_attention=1; list_services=0
bench_dir=./bench; bench_dir_explicit=0; save_bench=1; share_mode=0
req_groups=''; req_services=''; yt_lang=ru; custom_timeout=''; google_maps_key="${GOOGLE_MAPS_API_KEY:-}"
while [ "$#" -gt 0 ]; do
 x=$1; shift
 case "$x" in
 --quick) mode=quick;; --standard) mode=standard;; --full) mode=full;; --max) mode=max;;
 --ipregion|--regions-only) ipregion_mode=1; mode=standard;;
 --ai|--ai-only) ai_only=1; ipregion_mode=1; mode=standard; req_groups='ai,geoip';;
 --interactive) interactive=yes;; --non-interactive) interactive=no;;
 --services=basic|--services=popular|--services=all|--services=none) services_level=${x#*=};;
 --group=*) req_groups="${req_groups:+${req_groups},}${x#*=}";;
 --group|-g) [ "$#" -gt 0 ] || exit 2; req_groups="${req_groups:+${req_groups},}$1"; shift;;
 --service=*) req_services="${req_services:+${req_services},}${x#*=}";;
 --service|-s) [ "$#" -gt 0 ] || exit 2; req_services="${req_services:+${req_services},}$1"; shift;;
 --list-services) list_services=1;;
 --emoji|--flags) emoji=1;;
 --no-emoji|--no-flags) emoji=0;;
 --mask-ip) mask_ip=1;;
 --geoip-breakdown) geoip_breakdown=1;;
 --no-attention) show_attention=0;;
 --out=*|--bench-dir=*) bench_dir=${x#*=}; bench_dir_explicit=1; save_bench=1;;
 --out|--bench-dir) [ "$#" -gt 0 ] || exit 2; bench_dir=$1; bench_dir_explicit=1; save_bench=1; shift;;
 --no-save) save_bench=0;;
 --share) share_mode=1;;
 --youtube-lang=*) yt_lang=${x#*=};;
 --youtube-lang) [ "$#" -gt 0 ] || exit 2; yt_lang=$1; shift;;
 --google-maps-key=*) google_maps_key=${x#*=};;
 --google-maps-key) [ "$#" -gt 0 ] || exit 2; google_maps_key=$1; shift;;
 --timeout=*) custom_timeout=${x#*=};;
 --timeout|-t) [ "$#" -gt 0 ] || exit 2; custom_timeout=$1; shift;;
 --color=auto|--color=always|--color=never) color_choice=${x#*=};;
 --color) [ "$#" -gt 0 ] || exit 2; color_choice=$1; shift; case "$color_choice" in auto|always|never) :;; *) exit 2;; esac;;
 --json) json=-;; --json=*) json=$(printf %s "$x" | cut -d= -f2-);;
 --ipv4|-4) family_filter=4;; --ipv6|-6) family_filter=6;; --both) family_filter='';;
 --lang=ru|--ru) lang=ru;; --lang=en|--en) lang=en;; --lang=auto) lang=auto;;
 --interface=*) bind=$(printf %s "$x" | cut -d= -f2-);;
 --interface|-i) [ "$#" -gt 0 ] || exit 2; bind=$1; shift;;
 --proxy=*) proxy=$(printf %s "$x" | cut -d= -f2-);;
 --proxy|-p) [ "$#" -gt 0 ] || exit 2; proxy=$1; shift;;
 --browser) browser=1;; --browser-dir=*) browser_dir=$(printf %s "$x" | cut -d= -f2-); browser=1;;
 --speedtest=ru|--speedtest=world|--speedtest=all) speedtest_region=${x#*=};;
 --iperf=*) iperf_target=$(printf %s "$x" | cut -d= -f2-);;
 --no-color) no_color=1; color_choice=never;;
 --verbose|-v) verbose=1;;
 --no-live) no_live=1;;
 --version) printf '%s\n' "$VERSION"; exit 0;;
 --lang) [ "$#" -gt 0 ] || exit 2; lang=$1; shift; case "$lang" in auto|ru|en) :;; *) exit 2;; esac;;
 --help|-h) help_requested=1;;
 *) echo "Неизвестный параметр: $x" >&2; exit 2;;
 esac
done
if [ -n "$custom_timeout" ] && [[ ! "$custom_timeout" =~ ^[1-9][0-9]*$ ]]; then
 echo "Некорректный --timeout: $custom_timeout" >&2; exit 2
fi
# Preserve caller locale before deterministic parsing overrides.
requested_locale=$(printf '%s' "$original_locale" | tr '[:upper:]' '[:lower:]')
if [ "$lang" = auto ]; then
 case "$requested_locale" in ru*) lang=ru;; *) lang=en;; esac
fi
profile_heavy(){ [ "$mode" = full ] || [ "$mode" = max ]; }
profile_at_least_standard(){ [ "$mode" != quick ]; }
if [ "$help_requested" = 1 ]; then
 if [ "$lang" = ru ]; then
  printf '%s\n' 'VPS Audit — диагностика VPS и геолокации сервисов (2026)' \
   '  Без аргументов: интерактивное меню; без TTY — быстрый тест.' \
   '  Русский по умолчанию. --lang=en — английский; --lang=auto — по локали.' \
   '  --ipregion — быстрый дашборд геолокации, платформ, AI, GeoIP и CDN.' \
   '  --ai — мгновенный аудит всех 55+ AI (Web, IDE, Creative и API) + GeoIP.' \
   '  По умолчанию сохраняет JSON и Markdown (поделиться) в ./bench (--no-save отключить).' \
   '  --share — вывести компактный Markdown-отчёт для копирования; --verbose — подробно.'
 else
  printf '%s\n' 'VPS Audit — Linux VPS & service region diagnostics (2026)' \
   '  No args: interactive TTY; non-TTY defaults to quick.' \
   '  Russian by default; --lang=en or --lang=auto select English or locale.' \
   '  --ipregion: fast IPRegion dashboard (platforms, AI, GeoIP, CDN).' \
   '  --ai: fast audit of all 55+ AI services (Web, IDE, Creative & API) + GeoIP.' \
   '  Saves JSON & shareable Markdown into ./bench by default (--no-save to disable).' \
   '  --share: print copy-ready Markdown summary; --verbose: detailed diagnostics.'
 fi
 printf '%s\n' \
  '  --quick | --standard | --full | --max | --ipregion | --ai' \
  '  --interactive | --non-interactive' \
  '  --services=basic|popular|all|none  --group=platforms,ai,availability,geoip,cdn' \
  '  --service=NAME[,NAME...]  --list-services' \
  '  --flags/--no-flags  --mask-ip  --geoip-breakdown  --no-attention' \
  '  --out=DIR (--bench-dir=DIR, default ./bench)  --no-save  --share' \
  '  --youtube-lang=LANG  --google-maps-key=KEY (or GOOGLE_MAPS_API_KEY)' \
  '  --lang=ru|en|auto  --color=auto|always|never  --no-color  -t/--timeout=SEC' \
  '  -4/--ipv4 | -6/--ipv6 | --both  --json[=FILE]' \
  '  -i/--interface=IFACE_OR_IP  -p/--proxy=socks5h://HOST:PORT' \
  '  --iperf=HOST:PORT  --browser [--browser-dir=PATH]' \
  '  --speedtest=ru|world|all (Ookla CLI)  --version'
 exit 0
fi
if [ "$list_services" = 1 ]; then
 printf '%s\n' \
  'platforms/google' 'platforms/youtube' 'platforms/twitch' 'platforms/chatgpt' 'platforms/claude' \
  'platforms/gemini' 'platforms/netflix' 'platforms/spotify' 'platforms/reddit' 'platforms/disney' \
  'platforms/tiktok' 'platforms/apple' 'platforms/steam' 'platforms/microsoft' 'platforms/bing' \
  'platforms/ookla' 'platforms/jetbrains' 'platforms/playstation' 'platforms/primevideo' \
  'platforms/deezer' 'platforms/max' \
  'ai/chatgpt' 'ai/claude' 'ai/sora' 'ai/grok' 'ai/copilot' 'ai/perplexity' 'ai/deepseek' \
  'ai/mistral' 'ai/cursor' 'ai/windsurf' 'ai/midjourney' 'ai/elevenlabs' 'ai/suno' 'ai/runway' \
  'ai/manus' 'ai/v0' 'ai/lovable' 'ai/character_ai' 'ai/huggingface' 'ai/poe' 'ai/meta_ai' \
  'ai/qwen' 'ai/kimi' 'ai/glm' 'ai/minimax' 'ai/doubao' \
  'ai/gemini_api' 'ai/openai_api' 'ai/anthropic_api' 'ai/grok_api' 'ai/openrouter_api' \
  'ai/groq_api' 'ai/together_api' 'ai/fireworks_api' 'ai/cohere_api' 'ai/cerebras_api' \
  'ai/replicate_api' 'ai/deepseek_api' 'ai/mistral_api' 'ai/perplexity_api' 'ai/hf_api' \
  'ai/elevenlabs_api' 'ai/nvidia_api' 'ai/sambanova_api' 'ai/github_copilot_api' 'ai/cursor_api' \
  'ai/qwen_api' 'ai/qwen_cn' 'ai/kimi_api' 'ai/kimi_cn' 'ai/glm_api' 'ai/glm_cn' \
  'ai/minimax_api' 'ai/minimax_cn' 'ai/doubao_api' 'ai/siliconflow_api' \
  'availability/youtube_premium' 'availability/youtube_noads' 'availability/google_search' \
  'availability/spotify_signup' 'availability/disney' 'availability/reddit_guest' \
  'availability/aistudio' 'availability/notebooklm' \
  'cdn/cloudflare_cdn' 'cdn/youtube_cdn' 'cdn/netflix_cdn' \
  'geoip/maxmind' 'geoip/ripe' 'geoip/ipinfo' 'geoip/cloudflare_geo' 'geoip/ipregistry' \
  'geoip/ipapi_co' 'geoip/ifconfig_geo' 'geoip/ip2location' 'geoip/country_is' 'geoip/geoapify' \
  'geoip/geojs' 'geoip/ipbase' 'geoip/ipquery' 'geoip/ipwho' 'geoip/ipapi_demo' 'geoip/ipapi_is'
 exit 0
fi
has(){ command -v "$1" >/dev/null 2>&1; }
if ! has python3; then
 printf '%s\n' 'VPS Audit: Python 3 is required / требуется Python 3' >&2
 exit 2
fi
if has locale && locale -a 2>/dev/null | grep -qiE '^(C\.utf8|C\.UTF-8)$'; then
 export LC_ALL=C.UTF-8
fi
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
'CPU vector features') echo 'Векторные инструкции CPU';;
'CPU entropy & virtualization') echo 'Генератор случайных чисел / виртуализация';;
'cgroup CPU max') echo 'Лимит CPU (cgroup)';;
'cgroup memory max') echo 'Лимит памяти (cgroup)';;
'Socket max RX/TX') echo 'Лимиты буферов RX / TX';;
'TUN access (current UID)') echo 'Доступ к TUN (UID)';;
'Bandwidth') echo 'Пропускная способность';;
'Upload speed') echo 'Скорость отдачи';;
'Proxy') echo 'Прокси';;
'Interface') echo 'Интерфейс';;
'Browser') echo 'Браузер';;
'Browser '*) echo "Браузер ${1#Browser }";;
'Sysbench '*' thread(s)') echo "Sysbench · $(printf '%s' "$1" | awk '{print $2}') поток(ов)";;
IPv[46]' reverse DNS (PTR)') echo "${1:0:4} · PTR (rDNS)";;
IPv[46]' BGP origin') echo "${1:0:4} · BGP / ASN";;
IPv[46]' upload') echo "${1:0:4} · отдача";;
IPv[46]' TCP upload') echo "${1:0:4} · TCP отдача";;
IPv[46]' TCP download') echo "${1:0:4} · TCP приём";;
IPv[46]' UDP upload') echo "${1:0:4} · UDP отдача";;
IPv[46]' iperf3 upload') echo "${1:0:4} · iperf3 отдача";;
IPv[46]' iperf3 download') echo "${1:0:4} · iperf3 приём";;

'OS') echo 'Операционная система';;
'Kernel') echo 'Ядро Linux';;
'Hypervisor') echo 'Виртуализация';;
'CPU') echo 'Процессор';;
'vCPU') echo 'Логические CPU';;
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
'IPv6 source') echo 'Выбранный IPv6';;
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
 'Сетевые контрольные точки') printf '%s\n' 'Connectivity endpoints';;
 'Версия модуля '*) printf 'Module version %s\n' "${1#Версия модуля }";;
 'Версия '*) printf 'Version %s\n' "${1#Версия }";;
 'Версия') printf '%s\n' 'Version';;
 *) printf '%s\n' "$1";; esac; }
value_ru(){ case "$1" in
none) echo 'не обнаружена (bare metal)';;
present) echo 'обнаружено';;
'not exposed') echo 'не представлено в гостевой ОС';;
unknown_or_denied) echo 'не подтверждён или запрещён';;
permission_denied) echo 'нет разрешения';;
'checking each address separately') echo 'проверка каждого адреса отдельно';;
'fio/jq missing') echo 'не установлены fio или jq';;
'skipped: free space below 300 MiB') echo 'недостаточно свободного места для fio';;
'curl is not installed') echo 'curl не установлен';;
'SOCKS5: target IP family may be selected by proxy') echo 'SOCKS5: семейство назначения выбирает прокси';;
'selected (local routing must support binding)') echo 'выбран; нужна подходящая локальная маршрутизация';;
'skipped: Playwright Python module not available') echo 'пропущено: нет модуля Playwright';;
'skipped: screenshot path is not a directory') echo 'пропущено: путь не является каталогом';;
'isolated Chromium context; IP family unverified') echo 'изолированный Chromium; семейство IP не подтверждено';;
'skipped: cannot create screenshot directory') echo 'пропущено: не удалось создать каталог';;
'true (заявление источника)') echo 'да (по данным источника)';;
'false (заявление источника)') echo 'нет (по данным источника)';;
'unknown (заявление источника)') echo 'нет данных';;
'unknown (нет ответа или отказ источника)') echo 'нет ответа или отказ источника';;
'no DNS answer') echo 'нет ответа DNS';;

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
# The table follows the MTS terminal contract: dim borders, cyan headers,
# width-aware wrapping, and vertical fallback on small terminals.
say(){ if [ "$lang" = ru ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }
ui_columns(){
 local cols=${COLUMNS:-}
 if [ -t 1 ] && command -v tput >/dev/null 2>&1; then cols=$(tput cols 2>/dev/null || echo "${cols:-80}"); fi
 [[ "$cols" =~ ^[0-9]{1,4}$ ]] || cols=80
 UI_COLS=$((10#$cols-1))
 ((UI_COLS<25)) && UI_COLS=25
 ((UI_COLS>160)) && UI_COLS=160
 return 0
}
ui_colors(){
 CY='' GN='' YL='' RD='' DM='' B='' R='' CN='' MG=''
 if [ "$no_color" = 0 ] && { [ "$color_choice" = always ] || { [ "$color_choice" = auto ] && [ -t 1 ] && [ "${TERM:-}" != dumb ] && [ -z "${NO_COLOR+x}" ]; }; }; then
  CY=$'\033[1;36m'; GN=$'\033[32m'; YL=$'\033[33m'; RD=$'\033[31m'
  DM=$'\033[90m'; B=$'\033[1m'; R=$'\033[0m'; CN=$'\033[36m'; MG=$'\033[35m'
 fi
}
ui_columns
ui_colors
ui_width(){ local w; w=$(printf '%s\n' "$1" | wc -L); printf '%d' "$w"; }
ui_clean(){
 # Never let remote text inject terminal controls. Preserve ordinary whitespace.
 printf '%s' "$1" | tr '\r\n\t' '   ' | tr -d '\000-\010\013-\014\016-\037\177'
}
ui_repeat(){ local s; printf -v s '%*s' "$2" ''; printf '%s' "${s// /$1}"; }
mask_ip_shell(){
 local ip=$1
 [ "$mask_ip" = 1 ] || { printf '%s' "$ip"; return 0; }
 if [[ "$ip" =~ ^([0-9]+\.[0-9]+)\.[0-9]+\.[0-9]+$ ]]; then
  printf '%s.*.*' "${BASH_REMATCH[1]}"
 elif [[ "$ip" == *:* ]]; then
  python3 -c 'import ipaddress,sys
try:
 p=ipaddress.ip_address(sys.argv[1]).exploded.split(":")[:3]
 print(":".join(x.lstrip("0") or "0" for x in p)+"::",end="")
except ValueError: print(sys.argv[1],end="")' "$ip"
 else
  printf '%s' "$ip"
 fi
}
fmt_cc_shell(){
 local cc=$1
 if [ "$emoji" = 1 ] && [[ "$cc" =~ ^[A-Z]{2}$ ]] && [ "$cc" != ZZ ] && has python3; then
  PYTHONIOENCODING=utf-8 python3 -c 'import sys
c=sys.argv[1]
print(chr(0x1F1E6+ord(c[0])-65)+chr(0x1F1E6+ord(c[1])-65)+" "+c,end="")' "$cc"
 else
  printf '%s' "$cc"
 fi
}
ui_note(){
 [ "${ui_table:-0}" -eq 0 ] || ui_close
 local value width
 value=$(ui_clean "$1"); width=$((UI_COLS-2))
 while [ -n "$value" ]; do
  ui_chunk "$value" "$width"
  if (( ${#CHUNK}<${#value} )) && [[ "$CHUNK" == *" "* ]] && [[ "${value:${#CHUNK}:1}" != " " && "$CHUNK" != *" " ]]; then
   local candidate="${CHUNK% *}"
   if [ -n "$candidate" ]; then CHUNK=$candidate; fi
  fi
  printf '  %s%s%s\n' "${2:-}" "$CHUNK" "$R"
  value=${value:${#CHUNK}}
  value="${value# }"
 done
}
ui_chunk(){
 # wc -L implements terminal cell widths (including wide/combining characters).
 local value=$1 limit=$2 w n
 CHUNK=$value
 if (( ${#value} > limit )); then CHUNK=${value:0:limit}; fi
 w=$(ui_width "$CHUNK")
 while ((w>limit && ${#CHUNK}>1)); do
  n=$((${#CHUNK}-1)); CHUNK=${CHUNK:0:n}; w=$(ui_width "$CHUNK")
 done
 # Include trailing combining characters and fill cells saved by zero-width chars.
 n=${#CHUNK}
 while ((n<${#value} && w<limit)); do
  local trial=${value:0:n+1} tw
  tw=$(ui_width "$trial")
  ((tw<=limit)) || break
  CHUNK=$trial; w=$tw; n=$((n+1))
 done
}
# Buffer a table until its section closes; use the exact same Python renderer
# as MTS, without a runtime dependency on repository files.
ui_table=0
ui_file=''
ui_card_title=''
ui_close(){
 [ "$ui_table" -eq 1 ] || return 0
 ui_table=0
 local color=0 card_title=$ui_card_title file=$ui_file
 ui_card_title=''; ui_file=''
 if [ -z "$file" ] || [ ! -f "$file" ]; then return 0; fi
 [ -z "$R" ] || color=1
 PYTHONIOENCODING=utf-8 python3 - "$UI_COLS" "$color" "$file" "$verbose" "$card_title" "${ui_spec[@]}" <<'PYUI'
import signal, sys
if hasattr(signal, 'SIGPIPE'):
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
# BEGIN GENERATED TERMINAL UI
# Shared terminal renderer (embedded into both standalone tools).
import re, unicodedata

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")

def strip_ansi(value):
    return ANSI_RE.sub("", str(value))

def clean_cell(value):
    return "".join(c for c in str(value) if c == "\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs"))

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR and code else s

def visible_width(value):
    text = strip_ansi(value)
    total = 0
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        cp = ord(c)
        if unicodedata.combining(c) or (0xFE00 <= cp <= 0xFE0F) or cp == 0x200D:
            i += 1
            continue
        if 0x1F1E6 <= cp <= 0x1F1FF and i + 1 < n and 0x1F1E6 <= ord(text[i + 1]) <= 0x1F1FF:
            total += 2
            i += 2
            continue
        if unicodedata.east_asian_width(c) in ("W", "F") or (0x1F300 <= cp <= 0x1FAFF) or cp in (0x2705, 0x26A0, 0x26A1):
            total += 2
        else:
            total += 1
        i += 1
    return total

def pad(value, width, align="left"):
    spaces = " " * max(0, width - visible_width(value))
    return spaces + value if align == "right" else value + spaces

def ansi_pad(text, width, align="left"):
    spaces = " " * max(0, width - visible_width(text))
    return spaces + text if align == "right" else text + spaces

def format_flag(code):
    if isinstance(code, str) and len(code) == 2 and code.isascii() and code.isalpha():
        up = code.upper()
        if up != "ZZ":
            return chr(0x1F1E6 + ord(up[0]) - 65) + chr(0x1F1E6 + ord(up[1]) - 65)
    return ""

def progress_bar(filled, total, width, color="36", dim="90"):
    width = max(1, int(width))
    done = max(0, min(width, width * int(filled) // max(int(total), 1)))
    return paint("━" * done, color) + paint("─" * (width - done), dim)

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский": "П.-Камчатский", "Санкт-Петербург": "С.-Петербург", "Южно-Сахалинск": "Ю.-Сахалинск"}
    if visible_width(name) <= width:
        return name
    compact = aliases.get(name, name)
    if visible_width(compact) > width:
        compact = {"Санкт-Петербург": "С.-Пб", "Петропавловск-Камчатский": "П.-Камч.",
                   "Южно-Сахалинск": "Ю.-Сах.", "Saint Petersburg": "St Petersburg",
                   "Petropavlovsk-Kamchatsky": "P.-Kamch.", "Yuzhno-Sakhalinsk": "Y.-Sakhalinsk"}.get(name, compact)
    return compact

def wrap_cell(value, width):
    """Prefer whitespace boundaries, breaking tokens only when they cannot fit."""
    width = max(1, width)
    result = []
    for paragraph in clean_cell(value).split("\n"):
        line = ""
        for token in re.findall(r"\S+| +", paragraph):
            if token.isspace():
                if line:
                    line += token
                continue
            if line and visible_width(line + token) > width:
                result.append(line.rstrip())
                line = ""
            while visible_width(token) > width:
                part = ""
                i = 0
                while i < len(token):
                    step = 2 if (0x1F1E6 <= ord(token[i]) <= 0x1F1FF and i + 1 < len(token) and 0x1F1E6 <= ord(token[i + 1]) <= 0x1F1FF) else 1
                    piece = token[i:i + step]
                    if part and visible_width(part + piece) > width:
                        break
                    part += piece
                    i += step
                if line:
                    result.append(line.rstrip())
                    line = ""
                result.append(part)
                token = token[len(part):]
            line += token
        if line or not paragraph:
            result.append(line.rstrip())
    return result or [""]

def ansi_fit_lines(lines, inner_width):
    inner_width = max(1, int(inner_width))
    fitted = []
    for raw in lines:
        text = str(raw)
        if "\n" not in text and visible_width(text) <= inner_width:
            fitted.append(text)
        else:
            fitted.extend(wrap_cell(strip_ansi(text), inner_width))
    return fitted

def bar_block(lines, width=None, mark="┃", color="36"):
    w = max(8, WIDTH if width is None else int(width))
    inner = max(1, w - 3)
    out = []
    prefix = paint(mark, color)
    for raw in lines:
        text = str(raw)
        if not strip_ansi(text).strip():
            out.append(prefix)
            continue
        for part in ansi_fit_lines([text], inner):
            out.append(prefix + "  " + part)
    return out

def render_card(title, lines, width=None, title_color="1;36", summary="", border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    clean_title = clean_cell(tr(title))
    if w < 30:
        header = "▌ " + clean_title + (" · " + strip_ansi(summary) if summary else "")
        out = [paint(part, title_color) for part in wrap_cell(header, w)]
        for raw in lines:
            out.extend(wrap_cell(strip_ansi(raw), w))
        return out
    inner = w - 4
    label = " " + paint(clean_title, title_color) + (paint(" · ", border_color) + summary if summary else "") + " "
    if visible_width(label) > w - 3:
        plain = clean_title + (" · " + strip_ansi(summary) if summary else "")
        trimmed = wrap_cell(plain, max(1, w - 5))[0]
        label = " " + paint(trimmed, title_color) + " "
    dash_count = max(0, w - 3 - visible_width(label))
    top = paint("╭─", border_color) + label + paint("─" * dash_count + "╮", border_color)
    body = [paint("│", border_color) + " " + ansi_pad(row, inner) + " " + paint("│", border_color)
            for row in ansi_fit_lines(lines, inner)]
    bottom = paint("╰" + "─" * (w - 2) + "╯", border_color)
    return [top, *body, bottom]

def render_card_pair(left, right, width=None, gap=1, border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    l_title, l_lines, l_color, l_summary = left
    r_title, r_lines, r_color, r_summary = right
    if w < 76:
        return (render_card(l_title, l_lines, width=w, title_color=l_color, summary=l_summary, border_color=border_color)
                + [""]
                + render_card(r_title, r_lines, width=w, title_color=r_color, summary=r_summary, border_color=border_color))
    lw = (w - gap) // 2 + ((w - gap) % 2)
    rw = (w - gap) // 2
    l_fitted = ansi_fit_lines(l_lines, lw - 4)
    r_fitted = ansi_fit_lines(r_lines, rw - 4)
    height = max(len(l_fitted), len(r_fitted))
    l_fitted += [""] * (height - len(l_fitted))
    r_fitted += [""] * (height - len(r_fitted))
    l_card = render_card(l_title, l_fitted, width=lw, title_color=l_color, summary=l_summary, border_color=border_color)
    r_card = render_card(r_title, r_fitted, width=rw, title_color=r_color, summary=r_summary, border_color=border_color)
    sep = " " * gap
    return [lc + sep + rc for lc, rc in zip(l_card, r_card)]

def record_field(label, value, width=None, color=""):
    """Keep long identifiers/addresses on the next full-width line when needed."""
    width = WIDTH if width is None else width
    label = clean_cell(tr(label))
    value = clean_cell(tr(value))
    prefix = label + ": " if label else ""
    if visible_width(prefix + value) <= width and "\n" not in value:
        return [paint(prefix, "90") + (paint(value, color) if color else value)]
    result = [paint(x, "90") for x in wrap_cell(label, width)] if label else []
    indent = "" if any(visible_width(token) > width - 2 for token in value.split()) else "  "
    for part in wrap_cell(value, max(1, width - len(indent))):
        result.append(indent + (paint(part, color) if color else part))
    return result

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("▌ " + tr(title), WIDTH):
        print(paint(chunk, "1;36"))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers) != len(ideal) or len(headers) != len(minimum) or any(m < 1 or i < m for i, m in zip(ideal, minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        if compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter"):
            self.widths[0] = max(minimum[0], min(24, self.widths[0]))
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact = compact
        self.key_value = compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter")
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator) * (len(headers) - 1) + (0 if compact else 4)
        self.vertical = sum(minimum) + sep_width > self.limit
        while not self.vertical and sum(self.widths) + sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i: self.widths[i] - minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not self.compact:
            extra = self.limit - sum(self.widths) - sep_width
            flexible = max(range(len(headers)), key=lambda i: ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths) + sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left == "├":
                    return
            else:
                print(paint(left + middle.join("─" * (w + 2) for w in self.widths) + right, "90"), flush=True)

    def start(self):
        if not self.vertical and not self.key_value:
            self.rule("┌", "┬", "┐")
            self.row([(h, "1;90" if self.compact else "1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])), c[1]) if isinstance(c, tuple) else (clean_cell(tr(c)), "") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.compact and self.key_value:
            label, value = values[0][0], values[1][0]
            color = values[1][1]
            values[0] = (label, "90")
            if (self.vertical or visible_width(label) > self.widths[0]
                    or any(visible_width(token) > self.widths[1] for token in value.split())):
                return record_field(label, value, self.limit, color)
        if self.compact and (self.vertical or any(
                any(visible_width(token) > w for token in value.split())
                for (value, _), w in zip(values, self.widths))):
            return [chunk for header, (value, color) in zip(self.headers, values)
                    if value for chunk in record_field(header, value, self.limit, color)]
        if self.vertical:
            return [paint(chunk, color) if color else chunk
                    for header, (value, color) in zip(self.headers, values)
                    for chunk in wrap_cell(header + ": " + str(value), self.limit)]
        result = []
        def fit(value, w, h, i):
            value = compact_city(value, w) if h in ("Город", "Лучший регион") else value
            if i in self.right and visible_width(str(value)) > w and re.fullmatch(r"[0-9 ]+(?:,[0-9]+)?%?", str(value)):
                plain = str(value).replace(" ", "")
                if len(plain) <= w:
                    return plain
                suffix = "%" if plain.endswith("%") else ""
                return f"{float(plain.rstrip('%').replace(',', '.')):.1e}" + suffix
            return value
        chunks = [wrap_cell(fit(value, w, h, i), w)
                  for i, ((value, _), w, h) in enumerate(zip(values, self.widths, self.headers))]
        for idx in range(max(map(len, chunks))):
            fields = []
            for j, (parts, w, (_, color)) in enumerate(zip(chunks, self.widths, values)):
                value = pad(parts[idx] if idx < len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value, color) if color else value)
            joined = paint(self.separator, "90").join(fields)
            result.append(joined.rstrip() if self.compact else paint("│ ", "90") + joined + paint(" │", "90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical and not self.compact:
            line(self.limit)

    def finish(self):
        self.rule("└", "┴", "┘")
# END GENERATED TERMINAL UI
WIDTH=int(sys.argv[1])
COLOR=sys.argv[2]=='1'
tr=str
path=sys.argv[3]
is_verbose=sys.argv[4]=='1'
card_title=sys.argv[5]
spec=sys.argv[6:]
headers=spec[::3]; ideal=list(map(int,spec[1::3])); minimum=list(map(int,spec[2::3]))
with open(path,'rb') as f: fields=f.read().decode('utf-8',errors='replace').split(chr(0))
if fields and fields[-1]=='': fields.pop()
use_card=(not is_verbose) and bool(card_title) and WIDTH>=48
tbl_width=(WIDTH-4) if use_card else WIDTH
table=Table(headers,ideal,minimum,width=tbl_width,compact=not is_verbose)
stride=2*len(headers)
if use_card:
    buf=[]
    if not table.vertical and not table.key_value:
        buf.extend(table.render([(h,'1;90') for h in table.headers]))
    for i in range(0,len(fields),stride):
        row=fields[i:i+stride]
        if len(row)!=stride: raise SystemExit('Incomplete terminal table row')
        cells=[]
        for val,color in zip(row[::2],row[1::2]):
            m=re.fullmatch(r'\x1b\[([0-9;]+)m',color)
            cells.append((val,m.group(1) if m else ''))
        buf.extend(table.render(cells))
    for ln in render_card(card_title,buf,width=WIDTH):
        print(ln,flush=True)
else:
    table.start()
    for i in range(0,len(fields),stride):
        row=fields[i:i+stride]
        if len(row)!=stride: raise SystemExit('Incomplete terminal table row')
        cells=[]
        for val,color in zip(row[::2],row[1::2]):
            # Accept only ANSI palette values generated by the shell itself.
            m=re.fullmatch(r'\x1b\[([0-9;]+)m',color)
            cells.append((val,m.group(1) if m else ''))
        table.row(cells)
    table.finish()
PYUI
 local result=$?
 rm -f -- "$file"
 return "$result"
}
ui_start(){
 ui_close
 ui_spec=("$@")
 ui_file=$(mktemp) || exit 1
 ui_table=1
}
ui_cells(){
 [ "$ui_table" -eq 1 ] || return 1
 printf '%s\0' "$@" >> "$ui_file"
}
ui_kv(){
 [ "$ui_table" -eq 1 ] || ui_start "$(say 'Параметр' 'Parameter')" 30 14 "$(say 'Значение' 'Value')" 48 12
}
ui_banner(){
 printf '%s┃%s  %sVPS Audit%s  %sv%s%s\n' "$CN" "$R" "$CY" "$R" "$DM" "$VERSION" "$R"
}
ui_heading(){
 ui_close
 printf '\n'
 if [ "$verbose" = 0 ] && ((UI_COLS>=48)); then
  ui_card_title="◈ $1"
 else
  ui_card_title=''
  ui_note "▌ $1" "$CY"
 fi
}
ui_flush_title(){
 if [ -n "$ui_card_title" ]; then
  local t=${ui_card_title#◈ }
  ui_card_title=''
  ui_note "▌ $t" "$CY"
 fi
}
headr(){
 local n=$1 title=$2
 if [ "$lang" = ru ]; then title=$(title_ru "$n" "$title"); fi
 ui_heading "${title^^}"
}
row(){
 local raw_label=$1 label=$1 val=$2 original=$2 color='' mark=''
 if [ "$lang" = ru ]; then
  label=$(label_ru "$label"); val=$(value_ru "$val")
  case "$raw_label|$original" in
   IPv[46]' forwarding|enabled') val='включена';;
   'Capability '*'|enabled') val='включено';;
   'Network namespace|available') val='доступны';;
  esac
 else
  label=$(label_en "$label")
 fi
 case "$original" in
  loaded|enabled|reachable|device_accessible|present) color=$GN; mark='✓ ';;
  available) color=$CN; mark='○ ';;
  ''|unknown|unavailable|not_detected|'not detected'|*unknown*|*unavailable*|*skipped*|*missing*|*403*|*401*|*429*) color=$YL; mark='— ';;
  permission_denied|*failed*|*error*) color=$RD; mark='✕ ';;
 esac
 [ -n "$original" ] || val=$(say 'нет данных' 'no data')
 ui_kv
 ui_cells "$label" "" "$mark$val" "$color"
}
ui_state(){
 case "$1" in
  loaded|enabled) STATE='✓'; STATE_COLOR=$GN;;
  available) STATE='○'; STATE_COLOR=$CN;;
  *) STATE='—'; STATE_COLOR=$YL;;
 esac
}
ui_inventory(){
 # 2 or 3 item/status pairs on a single row; all original statuses stay in JSON.
 local kind=$1 names=$2 m status args=() n=1 i headers=()
 if [ "$verbose" = 0 ]; then
  local loaded="" ready="" absent=""
  for m in $names; do
   if [ "$kind" = module ]; then status=$(mod "$m"); elif has "$m"; then status=available; else status=not_detected; fi
   rec "${kind}_$m" "$status"
   case "$status" in loaded|enabled) loaded+=" $m";; available) ready+=" $m";; *) absent+=" $m";; esac
  done
  if [ "$kind" = module ]; then
   [ -z "$loaded" ] || { ui_kv; ui_cells "$(say 'Модули (загружены)' 'Modules (loaded)')" "" "✓ ${loaded# }" "$GN"; }
   [ -z "$ready" ] || { ui_kv; ui_cells "$(say 'Модули (доступны)' 'Modules (available)')" "" "○ ${ready# }" "$CN"; }
   [ -n "$loaded$ready" ] || [ -z "$absent" ] || { ui_kv; ui_cells "$(say 'Модули (не найдены)' 'Modules (absent)')" "" "— ${absent# }" "$DM"; }
  else
   [ -z "$ready" ] || { ui_kv; ui_cells "$(say 'Утилиты (доступны)' 'Tools (installed)')" "" "✓ ${ready# }" "$GN"; }
   [ -z "$absent" ] || { ui_kv; ui_cells "$(say 'Утилиты (не найдены)' 'Tools (not found)')" "" "— ${absent# }" "$DM"; }
  fi
  return 0
 fi
 ui_close
 ui_flush_title
 ((UI_COLS>=75)) && n=2
 ((UI_COLS>=106)) && n=3
 for ((i=0;i<n;i++)); do headers+=("$(say "$([ "$kind" = module ] && echo 'Модуль' || echo 'Утилита')" "$([ "$kind" = module ] && echo 'Module' || echo 'Tool')")" 23 14 "$(say 'Статус' 'Status')" 7 6); done
 ui_start "${headers[@]}"
 for m in $names; do
  if [ "$kind" = module ]; then status=$(mod "$m"); elif has "$m"; then status=available; else status=not_detected; fi
  ui_state "$status"
  args+=("$m" "" "$STATE" "$STATE_COLOR")
  rec "${kind}_$m" "$status"
  if ((${#args[@]}==4*n)); then ui_cells "${args[@]}"; args=(); fi
 done
 if ((${#args[@]})); then
  while ((${#args[@]}<4*n)); do args+=("" "" "" ""); done
  ui_cells "${args[@]}"
 fi
 ui_close
}
ui_progress(){
 [ -t 1 ] && [ "$no_live" = 0 ] && [ "${TERM:-}" != dumb ] || return 0
 local value
 value=$(ui_clean "$1"); ui_chunk "$value" "$UI_COLS"
 printf '\r%s%s%s' "$CY" "$CHUNK" "$R"
 ui_live_active=1
}
ui_clear(){
 if [ "${ui_live_active:-0}" = 1 ]; then printf '\r%*s\r' "$UI_COLS" ''; ui_live_active=0; fi
}


menu_lines(){
 local active=$1 i label detail color marker rest
 shift
 local options=("$@")
 for ((i=0;i<${#options[@]};i++)); do
  IFS='|' read -r label detail color <<< "${options[i]}"
  marker=' '; [ "$((i+1))" != "$active" ] || marker=›
  case "$color" in green) color=$GN;; cyan) color=$CN;; magenta) color=$MG;; yellow) color=$YL;; *) color='';; esac
  ui_chunk "$label" "$((UI_COLS-7))"
  printf '  %s%s %2d.%s %s%s%s\n' "$CY" "$marker" "$((i+1))" "$R" "$color" "$CHUNK" "$R"
  rest=${label:${#CHUNK}}
  while [ -n "$rest" ]; do
   ui_chunk "$rest" "$((UI_COLS-7))"
   printf '       %s%s%s\n' "$color" "$CHUNK" "$R"
   rest=${rest:${#CHUNK}}
  done
  rest=$detail
  while [ -n "$rest" ]; do
   ui_chunk "$rest" "$((UI_COLS-7))"
   printf '       %s%s%s\n' "$DM" "$CHUNK" "$R"
   rest=${rest:${#CHUNK}}
  done
 done
}
choose_tty(){
 local heading=$1 default=$2 answer key old suffix active=$2 rows lines rendered help line
 shift 2
 local options=("$@")
 printf '\n%s%s%s\n' "$CY" "$heading" "$R" >&9
 rendered=$(menu_lines "$active" "${options[@]}")
 rows=$(printf '%s\n' "$rendered" | wc -l)
 lines=$(tput lines 2>/dev/null || echo 24)
 [[ "$lines" =~ ^[0-9]+$ ]] || lines=24
 # Bash read -n/-s temporarily sets the tty mode and restores it on return.
 # Use arrow selection only if the full menu fits, like MTS.
 if [ -t 9 ] && [ -n "$CY" ] && [ "${TERM:-}" != dumb ] && ((UI_COLS>=59 && rows+2<lines)); then
  help=$(say '↑/↓ или цифра · Enter — выбрать · b — назад · q — выход' '↑/↓ or digit · Enter — select · b — back · q — exit')
  ui_chunk "$help" "$((UI_COLS-2))"; help=$CHUNK
  printf '%s\n  %s%s%s\n' "$rendered" "$DM" "$help" "$R" >&9
  CHOOSE_TTY_ROWS=$((rows+4))
  while :; do
   IFS= read -rsn1 -u 9 key || return 130
   old=$active
   case "$key" in
    ''|$'\n') REPLY=$active; printf '  %s✓%s %s\n' "$GN" "$R" "${options[active-1]%%|*}" >&9; return 0;;
    q|Q|$'\004') return 130;;
    b|B) return 10;;
    j|J) active=$((active%${#options[@]}+1));;
    k|K) active=$(((active+${#options[@]}-2)%${#options[@]}+1));;
    [1-9]) ((key<=${#options[@]})) && active=$key;;
    $'\033')
     suffix=''; IFS= read -rsn2 -t 0.15 -u 9 suffix || true
     case "$suffix" in '[A') active=$(((active+${#options[@]}-2)%${#options[@]}+1));; '[B') active=$((active%${#options[@]}+1));; '') return 10;; esac;;
   esac
   if ((old!=active)); then
    # Same row count for every selected option; move to column 1 of row 1 without trailing newline.
    printf '\033[%dA\r' "$((rows+1))" >&9
    while IFS= read -r line; do printf '\033[2K%s\n' "$line" >&9; done < <(menu_lines "$active" "${options[@]}")
    printf '\033[2K  %s%s%s\n' "$DM" "$help" "$R" >&9
   fi
  done
 fi
 CHOOSE_TTY_ROWS=0
 printf '%s\n' "$rendered" >&9
 while :; do
  printf '  %s%s [%s]%s: ' "$B" "$(say 'Выбор' 'Select')" "$default" "$R" >&9
  IFS= read -r answer <&9 || return 130
  answer=${answer:-$default}
  case "$answer" in q|Q|quit|exit|й|Й|выход) return 130;; b|B|back|назад) return 10;; esac
  if [[ "$answer" =~ ^[1-9]$ ]] && ((answer<=${#options[@]})); then REPLY=$answer; return 0; fi
  printf '  %s%s%s\n' "$YL" "$(say 'Неверный выбор. Повторите.' 'Invalid selection. Try again.')" "$R" >&9
 done
}
run_wizard(){
 exec 9<>/dev/tty || return 2
 ui_banner >&9
 printf '%s┃%s  %s%s%s\n' "$CN" "$R" "$DM" "$(say 'Enter — рекомендуемый вариант · b — назад · q — выход' 'Enter — recommended option · b — back · q — exit')" "$R" >&9
 local step=1 rc profile_default=2 family_default=1 service_default=2 step5_default=1 cfg_block cfg_rows
 while :; do
  rc=0
  case "$step" in
   1)
    choose_tty "$(say '01 / УРОВЕНЬ ТЕСТИРОВАНИЯ' '01 / TEST PROFILE')" "$profile_default" \
      "$(say 'I   ■□□□  Быстрый|Обзор без нагрузочных тестов' 'I   ■□□□  Quick|Inventory without load')|green" \
      "$(say 'II  ■■□□  Обычный|Расширенные сервисы, без fio (рекомендуется)' 'II  ■■□□  Standard|Wider services, no fio (recommended)')|cyan" \
      "$(say 'III ■■■□  Полный|CPU, криптография, диск, сеть и репутация' 'III ■■■□  Full|CPU, crypto, disk, network and reputation')|magenta" \
      "$(say 'IV  ■■■■  Максимальный|Увеличенные лимиты и полный каталог' 'IV  ■■■■  Maximum|Higher limits and whole catalog')|yellow" \
      "$(say 'V   ◈◈◈◈  IPRegion|Только геолокация, платформы, AI, GeoIP и CDN' 'V   ◈◈◈◈  IPRegion|Only geolocation, platforms, AI, GeoIP & CDN')|cyan" \
      "$(say 'VI  ✦✦✦✦  AI Audit|Все 55+ AI Web, IDE и API + Gemini и GeoIP' 'VI  ✦✦✦✦  AI Audit|All 55+ AI Web, IDE & API + Gemini & GeoIP')|magenta" || rc=$?
    if ((rc==0)); then
     profile_default=$REPLY
     ipregion_mode=0; ai_only=0; req_groups=''
     case "$REPLY" in
      1) mode=quick;;
      2) mode=standard;;
      3) mode=full;;
      4) mode=max;;
      5) ipregion_mode=1; mode=standard;;
      6) ai_only=1; ipregion_mode=1; mode=standard; req_groups='ai,geoip'; services_level=popular;;
     esac
    fi;;
   2)
    choose_tty "$(say '02 / СЕМЕЙСТВО IP' '02 / IP FAMILY')" "$family_default" 'IPv4 + IPv6' "$(say 'Только IPv4' 'IPv4 only')" "$(say 'Только IPv6' 'IPv6 only')" || rc=$?
    if ((rc==0)); then family_default=$REPLY; case "$REPLY" in 1) family_filter='';;2) family_filter=4;;3) family_filter=6;; esac; fi;;
   3)
    if [ "$ai_only" = 0 ]; then
     choose_tty "$(say '03 / СЕРВИСЫ' '03 / SERVICES')" "$service_default" \
       "$(say 'Базовые|Google, ChatGPT, Claude, Gemini, YouTube' 'Basic|Google, ChatGPT, Claude, Gemini, YouTube')" \
       "$(say 'Популярные|Netflix, Disney+, Spotify, Twitch, AI и GeoIP' 'Popular|Netflix, Disney+, Spotify, Twitch, AI & GeoIP')" \
       "$(say 'Все|Расширенный каталог медиа и платформ' 'All|Extended media and platform catalog')" \
       "$(say 'Без сервисов|Только системные проверки' 'None|System checks only')" || rc=$?
     if ((rc==0)); then service_default=$REPLY; case "$REPLY" in 1) services_level=basic;;2) services_level=popular;;3) services_level=all;;4) services_level=none;; esac; fi
    fi;;
   4)
    if profile_heavy && [ "$ipregion_mode" = 0 ]; then
     choose_tty "$(say '04 / НАСТРОЙКИ НАГРУЗКИ' '04 / LOAD SETTINGS')" 1 \
      "$(say 'Рекомендованные пределы' 'Profile limits')" "$(say 'Обычный режим' 'Standard profile')" "$(say 'Только обзор' 'Inventory only')" || rc=$?
     if ((rc==0)); then case "$REPLY" in 2) mode=standard; profile_default=2;;3) mode=quick; profile_default=1;; esac; fi
    fi;;
   5)
    local svc_summary disp_flags disp_ip disp_save save_hint
    if [ "$ai_only" = 1 ]; then
     svc_summary=$(say 'Все AI + GeoIP' 'All AI + GeoIP')
    else
     svc_summary=$(services_name)
    fi
    if [ "$emoji" = 1 ]; then disp_flags=$(say 'флаги стран вкл' 'country flags on'); else disp_flags=$(say 'ASCII/текст' 'plain'); fi
    if [ "$mask_ip" = 1 ]; then disp_ip=$(say 'IP скрыт' 'IP masked'); else disp_ip=$(say 'IP открыт' 'IP shown'); fi
    if [ "$save_bench" = 1 ]; then
     disp_save="${bench_dir} (json · md)"
     save_hint=$(say 'включено' 'enabled')
    else
     disp_save=$(say 'только экран' 'screen only')
     save_hint=$(say 'выключено' 'disabled')
    fi
    ui_card_title="◈ $(say 'ПАРАМЕТРЫ ЗАПУСКА' 'RUN CONFIGURATION')"
    ui_start "$(say 'Параметр' 'Parameter')" 25 14 "$(say 'Значение' 'Value')" 30 12
    ui_cells "$(say 'Режим' 'Profile')" "" "$(profile_name)" "$CN"
    ui_cells "IP" "" "IPv${family_filter:-4 + IPv6}" ""
    ui_cells "$(say 'Сервисы' 'Services')" "" "$svc_summary" ""
    ui_cells "$(say 'Оформление' 'Display')" "" "${disp_flags} · ${disp_ip}" ""
    ui_cells "$(say 'Сохранение' 'Save report')" "" "$disp_save" "$GN"
    cfg_block=$(ui_close)
    rm -f -- "$ui_file"; ui_table=0; ui_file=''; ui_card_title=''
    cfg_rows=$(printf '%s\n' "$cfg_block" | wc -l)
    printf '\n%s\n' "$cfg_block" >&9
    choose_tty "$(say '05 / ГОТОВО К ЗАПУСКУ' '05 / READY TO START')" "$step5_default" \
      "$(say 'Запустить' 'Start')||green" \
      "$(say 'Отмена' 'Cancel')" \
      "$(say 'Флаги стран (--flags / --no-flags)' 'Country flags (--flags / --no-flags)')|$(if [ "$emoji" = 1 ]; then say 'включено' 'enabled'; else say 'выключено' 'disabled'; fi)" \
      "$(say 'Скрыть IP (--mask-ip)' 'Mask IP (--mask-ip)')|$(if [ "$mask_ip" = 1 ]; then say 'включено' 'enabled'; else say 'выключено' 'disabled'; fi)" \
      "$(say "Сохранять в ${bench_dir} (--no-save)" "Save to ${bench_dir} (--no-save)")|${save_hint}" || rc=$?
    if ((rc==0)); then
     if [ "$REPLY" = 1 ]; then break
     elif [ "$REPLY" = 2 ]; then return 130
     elif [ "$REPLY" = 3 ] || [ "$REPLY" = 4 ] || [ "$REPLY" = 5 ]; then
      step5_default=$REPLY
      if [ "$REPLY" = 3 ]; then emoji=$((1-emoji))
      elif [ "$REPLY" = 4 ]; then mask_ip=$((1-mask_ip))
      else save_bench=$((1-save_bench))
      fi
      if ((CHOOSE_TTY_ROWS>0)); then
       printf '\033[%dA\r\033[J' "$((cfg_rows+1+CHOOSE_TTY_ROWS))" >&9
      fi
      continue
     fi
    fi;;
  esac
  case "$rc" in
   0) step=$((step+1));;
   10) ((step>1)) && step=$((step-1)); if ((step==4)) && { ! profile_heavy || [ "$ipregion_mode" = 1 ]; }; then step=3; fi; if ((step==3)) && [ "$ai_only" = 1 ]; then step=2; fi;;
   *) return "$rc";;
  esac
 done
 exec 9>&-
}
profile_name(){
 if [ "$ai_only" = 1 ]; then say 'VI  ✦✦✦✦  AI Audit' 'VI  ✦✦✦✦  AI Audit'; return; fi
 if [ "$ipregion_mode" = 1 ]; then say 'V   ◈◈◈◈  IPRegion' 'V   ◈◈◈◈  IPRegion'; return; fi
 case "$mode" in quick) say 'I   ■□□□  Быстрый' 'I   ■□□□  Quick';; standard) say 'II  ■■□□  Обычный' 'II  ■■□□  Standard';; full) say 'III ■■■□  Полный' 'III ■■■□  Full';; max) say 'IV  ■■■■  Максимальный' 'IV  ■■■■  Maximum';; esac
}
services_name(){
 case "$services_level" in basic) say 'Базовые' 'Basic';; popular) say 'Популярные' 'Popular';; all) say 'Все' 'All';; none) say 'Отключены' 'Disabled';; *) say 'По профилю' 'Profile default';; esac
}

if [ "$interactive" = yes ] || { [ "$interactive" = auto ] && [ "$argv_count" -eq 0 ] && [ -t 1 ] && [ -r /dev/tty ]; }; then
 run_wizard
 wizard_rc=$?
 if [ "$wizard_rc" -ne 0 ]; then
  printf '%s\n' "$(say 'Отменено.' 'Cancelled.')" >&2
  exit "$wizard_rc"
 fi
fi
if [ "$services_level" = auto ]; then
 if [ "$ipregion_mode" = 1 ]; then services_level=popular
 else case "$mode" in quick) services_level=basic;;standard) services_level=popular;;*) services_level=all;; esac
 fi
fi
if [ -n "$proxy" ] && [[ "$proxy" != socks5h://* && "$proxy" != socks5://* ]]; then
 echo "Поддерживаются только адреса SOCKS5" >&2; exit 2
fi
if [[ "$proxy" == *"@"* ]]; then echo "Не передавайте логин и пароль прокси в аргументах CLI" >&2; exit 2; fi
if [ "$json" = "-" ] && ! command -v python3 >/dev/null 2>&1; then
 echo "Для --json нужен Python 3" >&2; exit 3
fi
if [ "$json" = "-" ]; then exec 3>&1; exec 1>&2; fi
families=(4 6); [ -n "$family_filter" ] && families=("$family_filter")
curlopts=(--noproxy "*" --proxy "")
[ -n "$bind" ] && curlopts+=(--interface "$bind")
[ -n "$proxy" ] && curlopts+=(--noproxy "" --proxy "$proxy")
auto_bind6=
curl_probe(){
 local extra=() arg
 if [ -n "$auto_bind6" ]; then
  for arg in "$@"; do [ "$arg" != -6 ] || extra=(--interface "$auto_bind6"); done
 fi
 command curl "${curlopts[@]}" "${extra[@]}" "$@"
}
selected(){ [ -z "$family_filter" ] || [ "$family_filter" = "$1" ]; }
ui_columns
ui_colors

sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){
 local address
 address=$(curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true)
 if ! valid "$1" "$address"; then
  address=$(curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | sed -n 's/^ip=//p' | head -1)
 fi
 printf '%s' "$address"
}
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp" "${ui_file:-}" "${probe_file:-}"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
fio_size=128M; fio_seconds=6; fio_min_kib=300000; bench_seconds=4; crypto_seconds=2; dl_bytes=25000000; up_mib=10
if [ "$mode" = max ]; then
 fio_size=256M; fio_seconds=10; fio_min_kib=450000; bench_seconds=8; crypto_seconds=4; dl_bytes=100000000; up_mib=20
fi
if [ "$ipregion_mode" = 0 ]; then
 ui_banner
 case "$mode" in quick) profile_color=$GN;; standard) profile_color=$CN;; full) profile_color=$MG;; max) profile_color=$YL;; esac
 if [ "$verbose" = 1 ]; then
  ui_heading "$(say 'ПОДГОТОВКА' 'SETUP')"
  ui_kv
  ui_cells "$(say 'Режим' 'Profile')" "" "$(profile_name)" "$profile_color"
  row IP "IPv${family_filter:-4 + IPv6}"
  row "$(say 'Сервисы' 'Services')" "$(services_name)"
  row "$(say 'Время UTC' 'UTC time')" "$(date -u '+%F %T UTC')"
 else
  printf '%s┃%s  %s%s%s\n' "$CN" "$R" "$profile_color" "$(profile_name) · IPv${family_filter:-4 + IPv6} · $(say 'Сервисы' 'Services'): $(services_name)" "$R"
  printf '%s┃%s  %s%s%s\n' "$CN" "$R" "$DM" "$(date -u '+%F %T UTC')" "$R"
 fi
 headr 01 'HARDWARE / HYPERVISOR'
os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -1)
cpu=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -1)
if [ -z "$cpu" ] && has lscpu; then cpu=$(lscpu 2>/dev/null | awk -F: '/^Model name:/{sub(/^ +/,"",$2);print $2;exit}'); fi
virt=$(systemd-detect-virt 2>/dev/null || true)
[ -n "$virt" ] || virt=unknown
vcpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
ram=$(awk '/MemTotal:/ {printf "%.1f GiB",$2/1048576}' /proc/meminfo)
row OS "$os"; row Kernel "$(uname -r)"; row Hypervisor "$virt"
row CPU "$cpu"; row vCPU "$vcpu"; row RAM "$ram"
rec os "$os"; rec kernel "$(uname -r)"; rec cpu "$cpu"; rec virt "$virt"; rec vcpu "$vcpu"; rec ram "$ram"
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
rec cpu_flags_all "$(echo "$flags" | xargs)"
rec cpu_flags_entropy "$(cpu_group 'rdrand rdseed vmx svm hypervisor')"
if [ "$verbose" = 1 ]; then row 'CPU vector features' "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"
row 'CPU entropy & virtualization' "$(cpu_group 'rdrand rdseed vmx svm hypervisor')"; fi
rec cpu_flags_crypto "$(cpu_group 'aes pclmulqdq vpclmulqdq vaes sha_ni sha1 sha2 sha3 sha512 pmull crc32')"
rec cpu_flags_vector "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"

if has lscpu; then
 freq=$(lscpu 2>/dev/null | awk -F: '/^CPU max MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}')
 if [ -z "$freq" ]; then freq=$(lscpu 2>/dev/null | awk -F: '/^CPU MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}'); fi
 if [ -n "$freq" ]; then row "$(say 'Частота CPU' 'CPU frequency')" "$freq $(say МГц MHz)"; rec cpu_frequency_mhz "$freq"; fi
 while IFS=: read -r cache size; do
  size=$(echo "$size" | xargs)
  row "$cache" "$size"; rec "cpu_cache_${cache%% *}" "$size"
 done < <(lscpu 2>/dev/null | grep -E '^L[123][id]? cache:')

fi
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
 ddr=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Type: (DDR[345]|LPDDR[345])/ {gsub(/^ +/,"",$2);print $2;exit}')
 speed=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Configured Memory Speed:/ {gsub(/^ +/,"",$2);print $2;exit}')
 if [ -n "$ddr" ]; then row 'Память (данные DMI)' "$ddr / $speed ($(say "видимые данные DMI" "visible DMI data"))"; fi
fi
up=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
if [[ "$up" =~ ^[0-9]+$ ]]; then
 row 'Uptime' "$((up/86400)) $(say 'д' 'd') $((up%86400/3600)) $(say 'ч' 'h') $((up%3600/60)) $(say 'мин' 'min')"
else row 'Uptime' unknown; fi
row 'Architecture' "$(uname -m)"
swap_usage=$(awk '/SwapTotal:/ {total=$2} /SwapFree:/ {free=$2} END {printf "%.1f / %.1f GiB",(total-free)/1048576,total/1048576}' /proc/meminfo)
row "$(say 'Подкачка (Swap)' 'Swap (used / total)')" "$swap_usage"; rec swap_usage "$swap_usage"
steal_pct=$(LC_ALL=C vmstat 1 2 2>/dev/null | awk 'NR==2 {for(i=1;i<=NF;i++) if($i=="st") col=i} NR>2 && col {v=$col} END {print v}' || true)
if [[ "$steal_pct" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
 row 'CPU steal (sample)' "$steal_pct%"
 rec cpu_steal_pct "$steal_pct"
else row 'CPU steal (sample)' 'unknown'; fi
if [ -r /sys/fs/cgroup/cpu.max ]; then val=$(cat /sys/fs/cgroup/cpu.max); rec cgroup_cpu_max "$val"; [ "$verbose" = 0 ] || row 'cgroup CPU max' "$val"; fi
if [ -r /sys/fs/cgroup/memory.max ]; then val=$(cat /sys/fs/cgroup/memory.max); rec cgroup_memory_max "$val"; [ "$verbose" = 0 ] || row 'cgroup memory max' "$val"; fi
if [ -r /proc/self/status ]; then val=$(awk '/^CapEff:/ {print $2}' /proc/self/status); rec effective_capabilities "$val"; [ "$verbose" = 0 ] || row 'Effective capabilities' "$val"; fi
headr 02 'DISK / MEMORY'
if has lsblk; then
 while read -r kind dev; do
  [ -n "$dev" ] || continue
  rec storage_device "$kind $dev"
  if [ "$verbose" = 1 ] || { [ "$kind" = disk ] && [[ "$dev" != zram* ]]; }; then
   row "$(say 'Накопитель' 'Disk')" "$dev"
  fi
 done < <(lsblk -dn -o TYPE,NAME,SIZE,ROTA,MODEL 2>/dev/null | head -20)
fi
row "$(say 'Файловая система' 'Filesystem')" "$(df -hT / 2>/dev/null | tail -1 | awk '{printf "%s / %s", $2,$5}')"
disk_usage=$(df -hP / 2>/dev/null | awk 'END {print $3 " / " $2 " (" $5 ")"}')
row "$(say 'Корневой раздел' 'Root filesystem (used / total)')" "$disk_usage"; rec root_usage "$disk_usage"
mem_usage=$(awk '/MemTotal:/ {total=$2} /MemAvailable:/ {avail=$2} END {if(avail!="") printf "%.1f / %.1f GiB",(total-avail)/1048576,total/1048576}' /proc/meminfo)
row "$(say 'ОЗУ (занято / всего)' 'RAM (used / total)')" "$mem_usage"; rec mem_usage "$mem_usage"

if has ip && has ethtool; then
 nic=$(ip -4 route show default 2>/dev/null | awk 'NR==1 {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1);exit}}')
 if [ -n "$nic" ]; then
  driver=$(ethtool -i "$nic" 2>/dev/null | awk -F: '/^driver:/ {gsub(/^ +/,"",$2);print $2}')
  [ -n "$driver" ] || driver=unknown
  row 'Сетевой адаптер' "$nic / $driver"
  rec nic_driver "$driver"
 fi
fi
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
fi
headr 03 'VPN / KERNEL FEATURES'
[ "$verbose" = 0 ] || ui_note "$(say '✓ загружен · ○ доступен · — не обнаружен' '✓ loaded · ○ available · — not detected')" "$DM"
ui_inventory module 'wireguard amneziawg tun udp_tunnel ip6_udp_tunnel chacha20poly1305 libchacha20poly1305 nf_tables nf_conntrack nf_nat nf_tproxy_ipv4 nf_tproxy_ipv6 xt_TPROXY xt_socket xt_MASQUERADE tcp_bbr sch_fq sch_cake tls xfrm_user af_key esp4 esp6 ah4 ah6 ip6_tunnel ip_tunnel sit vxlan ip_set br_netfilter veth'
row 'TUN character device' "$(test -c /dev/net/tun && echo present || echo unavailable)"
for f in 4 6; do
 if [ "$f" = 4 ]; then forwarding=$(sys net.ipv4.ip_forward); else forwarding=$(sys net.ipv6.conf.all.forwarding); fi
 case "$forwarding" in 1) state=enabled;;0) state=$(say 'выключена (0)' 'disabled (0)');;*) state=unknown;;esac
 row "IPv$f forwarding" "$state"
 rec "forwarding_$f" "$forwarding"
done
row BBR "$(sys net.ipv4.tcp_congestion_control)"
row 'Socket max RX/TX' "$(sys net.core.rmem_max) / $(sys net.core.wmem_max) bytes"
row 'TUN access (current UID)' "$(test -r /dev/net/tun && test -w /dev/net/tun && echo device_accessible || echo unknown_or_denied)"
ui_inventory tool 'wg wg-quick awg openvpn ipsec strongswan xray sing-box hysteria nft iptables ip6tables ip'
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
kernel_data=
if [ -r "$kernel_conf" ]; then kernel_data=$(cat "$kernel_conf")
elif [ -r /proc/config.gz ] && has gzip; then kernel_data=$(gzip -dc /proc/config.gz 2>/dev/null || true); fi
if [ -n "$kernel_data" ]; then
 for flag in CONFIG_WIREGUARD CONFIG_CRYPTO_CHACHA20 CONFIG_CRYPTO_POLY1305 CONFIG_TUN CONFIG_NF_TABLES CONFIG_NF_CONNTRACK CONFIG_NETFILTER_XT_TARGET_TPROXY CONFIG_XFRM CONFIG_INET_ESP CONFIG_IPV6 CONFIG_TCP_CONG_BBR CONFIG_NET_SCH_FQ CONFIG_NET_SCH_CAKE CONFIG_TLS CONFIG_VIRTIO_NET CONFIG_XFRM_USER CONFIG_INET6_ESP CONFIG_NFT_TPROXY CONFIG_NFT_SOCKET CONFIG_NF_NAT CONFIG_NETFILTER_XT_MATCH_SOCKET CONFIG_NETFILTER_XT_TARGET_MASQUERADE CONFIG_IP_MULTIPLE_TABLES CONFIG_IPV6_MULTIPLE_TABLES CONFIG_IP_ADVANCED_ROUTER CONFIG_NET_NS CONFIG_BPF_SYSCALL CONFIG_CGROUP_BPF CONFIG_CRYPTO_AES CONFIG_CRYPTO_GCM CONFIG_CRYPTO_CURVE25519 CONFIG_CRYPTO_CHACHA20POLY1305 CONFIG_CRYPTO_USER_API_AEAD CONFIG_NET_UDP_TUNNEL; do
  setting=$(grep -m1 "^$flag=" <<< "$kernel_data" | cut -d= -f2)
  if grep -qx "# $flag is not set" <<< "$kernel_data"; then setting=n; fi
  [ -n "$setting" ] || setting=unknown
  [ "$verbose" = 0 ] || row "$flag" "$setting"
  rec "config_$flag" "$setting"
 done
else rec kernel_config unknown; fi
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
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed $(say "МБ/с" "MB/s")"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else [ "$verbose" = 0 ] || row "$algo" 'skipped (--full)'; fi
done
if ! profile_heavy && [ "$verbose" = 0 ]; then
 ui_close
fi
if profile_heavy && has sysbench; then
 cpu_threads=(1); [ "$vcpu" != 1 ] && cpu_threads+=("$vcpu")
 for n in "${cpu_threads[@]}"; do
  eps=$(sysbench cpu --threads="$n" --time="$bench_seconds" --cpu-max-prime=20000 run 2>/dev/null | awk -F: '/events per second/ {gsub(/^ +/,"",$2);print $2}')
  row "Sysbench $n thread(s)" "$eps $(say "событ./с" "events/s")"; rec "sysbench_$n" "$eps"
 done
fi
headr 05 'IPv4 / IPv6 / GEO'
for family in "${families[@]}"; do
 addr=$(ipcheck "$family")
 if [ "$family" = 6 ] && ! valid 6 "$addr" && [ -z "$bind$proxy" ] && has ip && has curl; then
  # Only try another global address on the kernel-selected egress interface.
  # Never change routes, firewall, sysctl, or switch to another interface.
  route6=$(ip -6 route get 2606:4700:4700::1111 2>/dev/null | head -1)
  dev6=$(awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}' <<< "$route6")
  default6=$(awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1);exit}}' <<< "$route6")
  if [ -n "$dev6" ]; then
   while IFS= read -r candidate; do
    if [ -z "$candidate" ] || [ "$candidate" = "$default6" ]; then continue; fi
    auto_bind6=$candidate
    addr=$(ipcheck 6)
    if valid 6 "$addr"; then
     row "IPv6 source" "$candidate ($dev6; $(say 'резервный исходящий адрес' 'alternate source address'))"
     rec ipv6_source_fallback "$candidate"
     break
    fi
    auto_bind6=
   done < <(ip -6 -o addr show dev "$dev6" scope global 2>/dev/null | awk '$0 !~ /tentative|dadfailed|deprecated/ && $4 !~ /^(fc|fd)/ {sub(/\/.*/,"",$4);print $4}' | head -6)
  fi
 fi
 if valid "$family" "$addr"; then
  disp_addr=$(mask_ip_shell "$addr")
  row "IPv$family outbound" "$disp_addr$([ -z "$proxy" ] || printf ' (proxy family unverified)')"; rec "ipv$family" "$addr"
  if has getent; then
   ptr=$(getent hosts "$addr" 2>/dev/null | awk 'NR==1{print $2}')
   [ -n "$ptr" ] || ptr=unknown
   disp_ptr=$ptr; [ "$mask_ip" = 1 ] && [ "$ptr" != unknown ] && disp_ptr='masked'
   row "IPv$family reverse DNS (PTR)" "$disp_ptr"
   rec "rdns_$family" "$ptr"
  fi
  geo_url=https://ipinfo.io/country
  [ "$family" = 6 ] && geo_url=https://v6.ipinfo.io/country
  geo=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 6 "$geo_url" 2>/dev/null | tr -d '\r\n' || true)
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo=unknown
  row "IPv$family IPinfo country" "$(fmt_cc_shell "$geo")"; rec "country_$family" "$geo"
  if has python3; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   IFS=$'\t' read -r cc asn org < <(printf '%s' "$info" | python3 -c 'import json,sys
try:
 d=json.load(sys.stdin)
 c=d.get("connection") or {}
 if d.get("success") is True: print(d.get("country_code") or "unknown", c.get("asn") or "unknown", (c.get("org") or c.get("isp") or "").replace("\t"," "), sep="\t")
 else: print("unknown\tunknown\t")
except (ValueError,TypeError,AttributeError): print("unknown\tunknown\t")')
   [[ "$cc" =~ ^[A-Z]{2}$ ]] || cc=unknown
   [[ "$asn" =~ ^[0-9]+$ ]] || asn=unknown
   row "IPv$family ipwho.is country" "$(fmt_cc_shell "$cc")"; row "IPv$family ASN" "$asn${org:+ · $org}"
   rec "asn_$family" "$asn"; rec "org_$family" "$org"; rec "country_ipwho_$family" "$cc"
   if profile_heavy && has jq; then
    rdap=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://rdap.org/ip/$addr" 2>/dev/null || true)
    registry=$(printf %s "$rdap" | jq -r '.country // empty' 2>/dev/null)
    network=$(printf %s "$rdap" | jq -r '.name // empty' 2>/dev/null)
    startip=$(printf %s "$rdap" | jq -r '.startAddress // empty' 2>/dev/null)
    endip=$(printf %s "$rdap" | jq -r '.endAddress // empty' 2>/dev/null)
    [ -n "$registry" ] || registry=unknown
    [ -n "$network" ] || network=unknown
    [ -n "$startip" ] || startip=unknown
    [ -n "$endip" ] || endip=unknown
    row "IPv$family RDAP registry" "$(fmt_cc_shell "$registry") / $network"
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
      row "IPv$family PeeringDB" "$info_type ($(say "самоописание оператора" "operator self-description"))"
      rec "peeringdb_type_$family" "$info_type"
     fi
    fi
    if profile_heavy && has jq; then
     # Public, unauthenticated external classifiers: results are source claims, not facts.
     intel=$(curl_probe "-$family" -fsSL --connect-timeout 3 --max-time 8 "https://api.ipapi.is/?q=$addr" 2>/dev/null || true)
     for property in is_datacenter is_vpn is_proxy is_tor is_abuser; do
      state=$(printf '%s' "$intel" | jq -r --arg k "$property" 'if has($k) and .[$k] != null then (.[$k] | tostring) else "unknown" end' 2>/dev/null)
      [ -n "$state" ] || state=unknown
      case "$property" in
       is_datacenter) title=datacenter;; is_vpn) title=VPN;;
       is_proxy) title=proxy;; is_tor) title=Tor;;
       is_abuser) title=abuser;; esac
      row "IPv$family ipapi.is $title" "$state ($(say "заявление источника" "source claim"))"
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
     row "IPv$family proxycheck.io" "proxy=$proxy_flag, $(say "тип" "type")=$proxy_type, $(say "риск" "risk")=$proxy_risk"
     rec "proxycheck_$family" "$pstatus:$proxy_flag:$proxy_type:$proxy_risk"
    fi
  fi
 else
  row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable
  if [ "$family" = 6 ]; then
   ui_note "$(say 'IPv6: наличие маршрута не подтверждает внешний доступ; проверьте исходный адрес и маршрутизацию.' 'IPv6: route presence does not establish external connectivity; check source selection and routing.')" "$YL"
  fi
 fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  [ "$verbose" = 0 ] || row "IPv$family route" "$route"
  rec "ipv${family}_route" "$route"
 fi
done
if selected 6 && [ -z "$proxy$bind" ] && has ip && has curl; then
 sources=$(ip -6 -o addr show scope global 2>/dev/null | awk '$2 != "lo" && $4 !~ /^fc|^fd/ {sub(/\/.*/,"",$4);print $4}' | head -6)
 if [ -n "$sources" ]; then
  row 'IPv6 sources' 'checking each address separately'
  while IFS= read -r src; do
   observed=$(command curl --noproxy "*" --proxy "" -6 --interface "$src" -fsSL --connect-timeout 2 --max-time 4 https://api6.ipify.org 2>/dev/null || true)
   verdict="failed_or_unknown"; [ "$observed" = "$src" ] && verdict=reachable
   row "$src" "$verdict"; rec ipv6_source "$src:$verdict"
  done <<< "$sources"
 fi
fi
headr 06 'NETWORK / THROUGHPUT'
if has ping; then
 ui_start IP 7 4 "$(say 'Адрес / DNS' 'Address / DNS')" 32 14 "$(say 'RTT, мс' 'RTT (ms)')" 13 7 "$(say 'Потери' 'Loss')" 11 6
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind"); if [ "$fam" = 6 ] && [ -n "$auto_bind6" ]; then pingbind=(-I "$auto_bind6"); fi
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  ui_cells "IPv$fam" "" "$host" "" "${avg:-—}" "$([ -n "$avg" ] || printf '%s' "$YL")" "${loss:-—}" "$([ -n "$loss" ] || printf '%s' "$YL")"
  rec "ping_rtt_$fam-$host" "${avg:-unknown}"
  rec "ping_loss_$fam-$host" "${loss:-unknown}"
 done
 ui_close
fi
if profile_at_least_standard && has dig && [ -z "$proxy" ]; then
 ui_heading "$(say 'DNS · КОНТРОЛЬНЫЕ РЕЗОЛВЕРЫ' 'DNS · RESOLVER QUERIES')"
 ui_start "$(say 'Резолвер' 'Resolver')" 25 14 "$(say 'Протокол' 'Protocol')" 10 5 "$(say 'Ответ' 'Response')" 40 14
 for entry in '4 8.8.8.8 id.server CH TXT' '4 208.67.222.222 which.opendns.com IN TXT' '6 2001:4860:4860::8888 id.server CH TXT'; do
  read -r fam host qname class qtype <<< "$entry"
  selected "$fam" || continue
  for proto in UDP TCP; do
   args=(); [ "$proto" != TCP ] || args+=(+tcp)
   # A named bind interface cannot be passed to dig -b; skip rather than leak via default route.
   [ -z "$bind" ] || continue
   answer=$(dig "-$fam" "@$host" "$qname" "$qtype" "$class" +time=2 +tries=1 +short "${args[@]}" 2>/dev/null | grep -v '^;;' | head -3 | paste -sd ' ' -)
   ui_cells "$host" "" "$proto" "" "${answer:-—}" "$([ -n "$answer" ] || printf '%s' "$YL")"
   rec "dns_control_${fam}_${proto}_$host" "${answer:-unknown}"
  done
 done
 ui_close
fi
if profile_heavy && has curl; then
 declare -A dl=() ul=()
 for fam in "${families[@]}"; do
  ui_progress "$(say 'Приём' 'Download') · IPv$fam"
  result=$(curl_probe "-$fam" -fsS --max-time 15 -o /dev/null -w '%{http_code} %{speed_download}' "https://speed.cloudflare.com/__down?bytes=$dl_bytes" 2>/dev/null) || result=
  ui_clear
  read -r status speed <<< "$result"
  if [ "$status" = 200 ] && [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
   mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
   dl[$fam]=$mbps; rec "download_$fam" "$mbps"
  else dl[$fam]='—'; fi
 done
 payload=$(mktemp /var/tmp/vps-audit-upload.XXXXXXXX) || payload=
 if [ -n "$payload" ]; then
  if dd if=/dev/urandom of="$payload" bs=1M count="$up_mib" status=none 2>/dev/null; then
   for fam in "${families[@]}"; do
    ui_progress "$(say 'Отдача' 'Upload') · IPv$fam"
    answer=$(curl_probe "-$fam" -sS --connect-timeout 4 --max-time 20 -o /dev/null \
        -H 'Content-Type: application/octet-stream' --data-binary @"$payload" \
        -w '%{http_code} %{speed_upload} %{size_upload}' \
        'https://speed.cloudflare.com/__up' 2>/dev/null) || answer=
    ui_clear
    read -r status speed _ <<< "$answer"
    if [[ "$status" =~ ^2[0-9][0-9]$ ]] && [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
     mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
     ul[$fam]=$mbps; rec "upload_$fam" "$mbps"
    else ul[$fam]='—'; fi
   done
  fi
  rm -f -- "$payload"
 fi
 ui_heading "$(say 'СКОРОСТЬ КАНАЛА · CLOUDFLARE' 'HTTP THROUGHPUT · CLOUDFLARE')"
 ui_start IP 7 4 "$(say '↑ Мбит/с' '↑ Mbps')" 12 8 "$(say '↓ Мбит/с' '↓ Mbps')" 12 8 "$(say 'Лимит ↑ / ↓' 'Limit ↑ / ↓')" 23 12
 for fam in "${families[@]}"; do
  upload=${ul[$fam]:-—}; download=${dl[$fam]:-—}
  up_color=$GN; down_color=$CN
  [ "$upload" != '—' ] || up_color=$YL
  [ "$download" != '—' ] || down_color=$YL
  ui_cells "IPv$fam" "" "$upload" "$up_color" "$download" "$down_color" "$up_mib MiB / $((dl_bytes/1000000)) MB" ""
 done
 ui_close
 [ "$verbose" = 0 ] || ui_note "$(say 'HTTP: Cloudflare, короткий тест, не эквивалент iPerf3.' 'HTTP: Cloudflare, short burst, not equivalent to iPerf3.')" "$DM"
fi
if [ -n "$iperf_target" ]; then
 [ "$ui_table" -eq 1 ] || [ -n "$ui_card_title" ] || ui_heading "$(say 'ПРОВЕРКА ИНТЕРНЕТ-СВЯЗНОСТИ' 'CONNECTIVITY CHECKS')"
 if ! profile_heavy; then
  row iperf3 'skipped (--full)'
 elif ! has iperf3 || ! has jq; then
  row iperf3 'iperf3/jq missing'
 else
  iperf_host=$(printf '%s' "$iperf_target" | sed -E 's/:[0-9]+$//')
  iperf_port=$(printf '%s' "$iperf_target" | sed -nE 's/^.*:([0-9]+)$/\1/p')
  if [[ ! "$iperf_host" =~ ^[A-Za-z0-9.-]+$ ]] || [[ ! "$iperf_port" =~ ^[0-9]+$ ]] || [ "$iperf_port" -lt 1 ] || [ "$iperf_port" -gt 65535 ]; then
   row iperf3 "$(say 'некорректный HOST:PORT, тест пропущен' 'invalid HOST:PORT, test skipped')"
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
      row "$title" "$speed $(say "Мбит/с" "Mbps") (iperf3, 5 $(say "с" "s"))"
      rec "iperf_$fam-$direction" "$speed"
      if [ "$direction" = udp ]; then
       loss=$(printf '%s' "$result" | jq -r '.end.sum.lost_percent // empty' 2>/dev/null)
       [ -n "$loss" ] && row "IPv$fam потери UDP" "$loss%"
      fi
     else row "IPv$fam iperf3 $direction" "$(say 'недоступно / сервер занят / ошибка' 'unavailable / busy / error')"; fi
    done
   done
  fi
 fi
fi
if has curl && profile_at_least_standard && [ "$services_level" != none ]; then
  [ "$ui_table" -eq 1 ] || [ -n "$ui_card_title" ] || ui_heading "$(say 'ПРОВЕРКА ИНТЕРНЕТ-СВЯЗНОСТИ' 'CONNECTIVITY CHECKS')"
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
  row "$(say 'Контрольные точки HTTP' 'Connectivity endpoints')" "$healthy/$checked $(say "ожидаемых HTTP-ответов" "expected HTTP responses")"
fi
if [ -n "$speedtest_region" ]; then
 ui_close
 ui_heading "$(say 'Ookla / региональные узлы' 'Ookla / regional servers')"
 ui_start IP 7 4 "$(say 'Узел' 'Server')" 26 12 "↓ Mbps" 12 7 "↑ Mbps" 12 7 "RTT ms" 9 6 "$(say 'Джиттер / потери' 'Jitter / loss')" 17 10
 while IFS= read -r record; do
  rec speedtest_json "$record"
  IFS=$'\t' read -r fam server down up ping quality < <(python3 -c '
import json,sys
r=json.loads(sys.argv[1])
def value(k): return str(r[k]) if r.get(k) is not None else "—"
def clean(x): return " ".join(str(x).split())
server=" · ".join(filter(None,[r.get("server"),r.get("city"),r.get("country")])) or ("#"+str(r["server_id"]) if r.get("server_id") else "Ookla")
if r["status"]!="measured": server+=" · "+r["error"]
print("\t".join(["IPv"+str(r["ip_version"]) if r.get("ip_version") else "—",clean(server),value("download_mbps"),value("upload_mbps"),value("ping_ms"),value("jitter_ms")+" ms / "+value("packet_loss_pct")+"%"]))
' "$record")
  ui_cells "$fam" "" "$server" "" "$down" "" "$up" "" "$ping" "" "$quality" ""
 done < <(python3 - "$speedtest_region" "${families[*]}" "$bind" "$proxy" "$((1-no_live))" <<'PYSPEED'
# BEGIN GENERATED SPEEDTEST PROBE
"""Optional, sequential measurements with an already installed Ookla CLI."""
import ipaddress
import json
import math
import subprocess
import sys
import shutil

# Public server IDs from regional benchmark references; operators may change.
RU = (1907, 2699, 4744, 2660, 6389, 6616, 1325)
WORLD = (64420, 61933, 41423, 32155, 13623, 48463)

def call(args, timeout):
    return subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                          text=True, timeout=timeout, check=False)

def source_address(family):
    target = '1.1.1.1' if family == 4 else '2606:4700:4700::1111'
    try:
        result = call(['ip', '-j', '-'+str(family), 'route', 'get', target], 5)
        route = json.loads(result.stdout)[0]
        address = ipaddress.ip_address(route.get('prefsrc') or route.get('src'))
        return str(address) if address.version == family else None
    except (OSError, ValueError, TypeError, IndexError, KeyError, subprocess.TimeoutExpired):
        return None

def metric(value, factor=1):
    if type(value) not in (int,float) or not math.isfinite(value) or value < 0:
        return None
    return round(value*factor, 2)

def parse_result(raw, server_id, family):
    item = json.loads(raw)
    server = item['server']
    interface = item['interface']
    if str(server['id']) != str(server_id):
        raise ValueError('server_mismatch')
    if ipaddress.ip_address(interface['externalIp']).version != family:
        raise ValueError('family_mismatch')
    result = dict(status='measured', server_id=server_id, ip_version=family,
                  server=str(server.get('name') or ''), city=str(server.get('location') or ''),
                  country=str(server.get('country') or ''),
                  download_mbps=metric(item.get('download',{}).get('bandwidth'),8/1e6),
                  upload_mbps=metric(item.get('upload',{}).get('bandwidth'),8/1e6),
                  ping_ms=metric(item.get('ping',{}).get('latency')),
                  jitter_ms=metric(item.get('ping',{}).get('jitter')),
                  packet_loss_pct=metric(item.get('packetLoss')))
    if result['download_mbps'] is None or result['upload_mbps'] is None:
        raise ValueError('missing_measurement')
    if result['packet_loss_pct'] is not None and result['packet_loss_pct'] > 100:
        result['packet_loss_pct']=None
    return result

def run(region, families, bind='', proxy='', progress=False):
    if bind or proxy:
        yield dict(status='skipped',error='custom_route_not_supported')
        return
    cli=shutil.which('speedtest')
    try:
        version=call([cli,'--version'],5) if cli else None
    except (OSError, subprocess.TimeoutExpired):
        version=None
    if not version or version.returncode or 'Ookla' not in version.stdout:
        yield dict(status='skipped',error='ookla_cli_required')
        return
    ids=RU if region=='ru' else WORLD if region=='world' else RU+WORLD
    for family in families:
        address=source_address(family)
        if not address:
            yield dict(status='skipped',ip_version=family,error='no_source_address')
            continue
        for server_id in ids:
            base=dict(server_id=server_id,ip_version=family)
            if progress:
                print(f'Ookla · IPv{family} · #{server_id}',file=sys.stderr,flush=True)
            try:
                response=call([cli,'--format=json','--progress=no',
                               '--server-id='+str(server_id),'--ip='+address],60)
                if response.returncode:
                    # Never accept terms on behalf of the user or expose raw output.
                    error='cli_failed'
                    if 'license' in (response.stdout+response.stderr).lower() or 'gdpr' in (response.stdout+response.stderr).lower():
                        error='license_or_consent_required'
                    yield dict(base,status='unknown',error=error)
                    if error=='license_or_consent_required': return
                    continue
                yield parse_result(response.stdout,server_id,family)
            except subprocess.TimeoutExpired:
                yield dict(base,status='unknown',error='timeout')
            except (OSError,ValueError,TypeError,KeyError,AttributeError):
                yield dict(base,status='unknown',error='invalid_result')

if __name__=='__main__':
    for record in run(sys.argv[1],list(map(int,sys.argv[2].split())),sys.argv[3],sys.argv[4],len(sys.argv)>5 and sys.argv[5]=='1' and sys.stderr.isatty()):
        print(json.dumps(record,ensure_ascii=True),flush=True)
# END GENERATED SPEEDTEST PROBE
PYSPEED
 )
 ui_close
fi
else
 # Fast egress + ASN discovery for --ipregion mode without hardware/network load.
 for family in "${families[@]}"; do
  addr=$(ipcheck "$family")
  if valid "$family" "$addr"; then
   rec "ipv$family" "$addr"
   if has python3; then
    info=$(curl_probe "-$family" -fsSL --max-time 6 "https://stat.ripe.net/data/prefix-overview/data.json?resource=$addr" 2>/dev/null || true)
    IFS=$'\t' read -r asn org < <(printf '%s' "$info" | python3 -c 'import json,re,sys
try:
 d=json.load(sys.stdin).get("data",{}).get("asns") or []
 if d:
  a=d[0].get("asn") or ""
  h=re.sub(r"^\S+\s*(?:-\s*)?","",str(d[0].get("holder") or "")).replace("\t"," ")
  print(a,h,sep="\t")
 else: print("\t")
except (ValueError,TypeError,AttributeError): print("\t")')
    [ -z "$asn" ] || rec "asn_$family" "$asn"
    [ -z "$org" ] || rec "org_$family" "$org"
   fi
  fi
 done
fi
if [ "$ipregion_mode" = 0 ]; then
 ui_close
 if [ "$verbose" = 1 ] || [ "$services_level" = none ] || [ -n "$proxy$bind" ] || { profile_heavy && has dig && selected 4; }; then
  headr 07 'IP REPUTATION / SERVICES'
 else
  printf '\n'
 fi
fi
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
ui_close
if [ "$ipregion_mode" = 0 ] && profile_heavy && has dig && selected 4 && [ -z "$proxy" ] && [ -z "$bind" ]; then
 addr=$(ipcheck 4)
 if valid 4 "$addr"; then
  reverse=$(awk -F. '{print $4"."$3"."$2"."$1}' <<< "$addr")
  for zone in zen.spamhaus.org bl.spamcop.net; do
   reply=$(dig "$reverse.$zone" A +time=2 +tries=1 +noall +comments +answer 2>/dev/null || true)
   dns_status=$(sed -n 's/.*status: \([A-Z]*\),.*/\1/p' <<< "$reply" | head -1)
   answer=$(awk '$4=="A" {print $5}' <<< "$reply" | sort -u | paste -sd, -)
   verdict=unknown
   if [[ "$answer" == *127.255.255.* ]]; then verdict=resolver_error
   elif [ "$dns_status" = NXDOMAIN ]; then verdict=not_listed_in_reply
   elif [ "$dns_status" = NOERROR ] && [[ "$answer" == 127.0.0.* ]]; then verdict=listed
   elif [ "$dns_status" = SERVFAIL ] || [ "$dns_status" = REFUSED ]; then verdict=resolver_error
   fi
   row "DNSBL $zone" "$verdict (${answer:-no DNS answer})"
   rec "dnsbl_$zone" "$verdict:$answer:$dns_status"
  done
 fi
fi
# Every observation stays independent; the native backend never guesses a region.
if [ "$services_level" != none ] && has python3; then
 case "$services_level" in basic) level=1;; popular) level=2;; all) level=3;; esac
 service_timeout=10
 [ "$mode" != max ] || service_timeout=15
 [ -z "$custom_timeout" ] || service_timeout=$custom_timeout
 addr4=$(awk -F '\t' '$1=="ipv4"{print $2;exit}' "$tmp")
 addr6=$(awk -F '\t' '$1=="ipv6"{print $2;exit}' "$tmp")
 live=0
 if [ -t 2 ] && [ "$no_live" = 0 ] && [ "${TERM:-}" != dumb ]; then live=1; fi
 probe_file=$(mktemp) || exit 1
 trap 'rm -f -- "$tmp" "${ui_file:-}" "${probe_file:-}"' EXIT
 probe_rc=0
 PYTHONIOENCODING=utf-8 VPS_AUDIT_GROUPS="$req_groups" VPS_AUDIT_SERVICES="$req_services" VPS_AUDIT_YT_LANG="$yt_lang" VPS_AUDIT_GOOGLE_MAPS_KEY="$google_maps_key" \
  python3 - "$level" "${families[*]}" "$bind" "$proxy" "$service_timeout" "$addr4" "$addr6" "$live" "$auto_bind6" > "$probe_file" <<'PYPROBES' || probe_rc=$?
# BEGIN GENERATED SERVICE PROBES
"""Independent, unauthenticated service observations; no remote code execution."""
import ctypes as C
import ctypes.util
import datetime as dt
import ipaddress
import json
import os
import re
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, replace
from html.parser import HTMLParser
from urllib.parse import urlsplit, urlunsplit, parse_qs

# Generated ISO 3166-1 pairs and English names, not a GeoIP database.
ISO_DATA = [('AW', 'ABW', 'Aruba'), ('AF', 'AFG', 'Afghanistan', 'Islamic Republic of Afghanistan'), ('AO', 'AGO', 'Angola', 'Republic of Angola'), ('AI', 'AIA', 'Anguilla'), ('AX', 'ALA', 'Åland Islands'), ('AL', 'ALB', 'Albania', 'Republic of Albania'), ('AD', 'AND', 'Andorra', 'Principality of Andorra'), ('AE', 'ARE', 'United Arab Emirates'), ('AR', 'ARG', 'Argentina', 'Argentine Republic'), ('AM', 'ARM', 'Armenia', 'Republic of Armenia'), ('AS', 'ASM', 'American Samoa'), ('AQ', 'ATA', 'Antarctica'), ('TF', 'ATF', 'French Southern Territories'), ('AG', 'ATG', 'Antigua and Barbuda'), ('AU', 'AUS', 'Australia'), ('AT', 'AUT', 'Austria', 'Republic of Austria'), ('AZ', 'AZE', 'Azerbaijan', 'Republic of Azerbaijan'), ('BI', 'BDI', 'Burundi', 'Republic of Burundi'), ('BE', 'BEL', 'Belgium', 'Kingdom of Belgium'), ('BJ', 'BEN', 'Benin', 'Republic of Benin'), ('BQ', 'BES', 'Bonaire, Sint Eustatius and Saba'), ('BF', 'BFA', 'Burkina Faso'), ('BD', 'BGD', 'Bangladesh', "People's Republic of Bangladesh"), ('BG', 'BGR', 'Bulgaria', 'Republic of Bulgaria'), ('BH', 'BHR', 'Bahrain', 'Kingdom of Bahrain'), ('BS', 'BHS', 'Bahamas', 'Commonwealth of the Bahamas'), ('BA', 'BIH', 'Bosnia and Herzegovina', 'Republic of Bosnia and Herzegovina'), ('BL', 'BLM', 'Saint Barthélemy'), ('BY', 'BLR', 'Belarus', 'Republic of Belarus'), ('BZ', 'BLZ', 'Belize'), ('BM', 'BMU', 'Bermuda'), ('BO', 'BOL', 'Bolivia, Plurinational State of', 'Bolivia', 'Plurinational State of Bolivia'), ('BR', 'BRA', 'Brazil', 'Federative Republic of Brazil'), ('BB', 'BRB', 'Barbados'), ('BN', 'BRN', 'Brunei Darussalam'), ('BT', 'BTN', 'Bhutan', 'Kingdom of Bhutan'), ('BV', 'BVT', 'Bouvet Island'), ('BW', 'BWA', 'Botswana', 'Republic of Botswana'), ('CF', 'CAF', 'Central African Republic'), ('CA', 'CAN', 'Canada'), ('CC', 'CCK', 'Cocos (Keeling) Islands'), ('CH', 'CHE', 'Switzerland', 'Swiss Confederation'), ('CL', 'CHL', 'Chile', 'Republic of Chile'), ('CN', 'CHN', 'China', "People's Republic of China"), ('CI', 'CIV', "Côte d'Ivoire", "Republic of Côte d'Ivoire"), ('CM', 'CMR', 'Cameroon', 'Republic of Cameroon'), ('CD', 'COD', 'Congo, The Democratic Republic of the'), ('CG', 'COG', 'Congo', 'Republic of the Congo'), ('CK', 'COK', 'Cook Islands'), ('CO', 'COL', 'Colombia', 'Republic of Colombia'), ('KM', 'COM', 'Comoros', 'Union of the Comoros'), ('CV', 'CPV', 'Cabo Verde', 'Republic of Cabo Verde'), ('CR', 'CRI', 'Costa Rica', 'Republic of Costa Rica'), ('CU', 'CUB', 'Cuba', 'Republic of Cuba'), ('CW', 'CUW', 'Curaçao'), ('CX', 'CXR', 'Christmas Island'), ('KY', 'CYM', 'Cayman Islands'), ('CY', 'CYP', 'Cyprus', 'Republic of Cyprus'), ('CZ', 'CZE', 'Czechia', 'Czech Republic'), ('DE', 'DEU', 'Germany', 'Federal Republic of Germany'), ('DJ', 'DJI', 'Djibouti', 'Republic of Djibouti'), ('DM', 'DMA', 'Dominica', 'Commonwealth of Dominica'), ('DK', 'DNK', 'Denmark', 'Kingdom of Denmark'), ('DO', 'DOM', 'Dominican Republic'), ('DZ', 'DZA', 'Algeria', "People's Democratic Republic of Algeria"), ('EC', 'ECU', 'Ecuador', 'Republic of Ecuador'), ('EG', 'EGY', 'Egypt', 'Arab Republic of Egypt'), ('ER', 'ERI', 'Eritrea', 'the State of Eritrea'), ('EH', 'ESH', 'Western Sahara'), ('ES', 'ESP', 'Spain', 'Kingdom of Spain'), ('EE', 'EST', 'Estonia', 'Republic of Estonia'), ('ET', 'ETH', 'Ethiopia', 'Federal Democratic Republic of Ethiopia'), ('FI', 'FIN', 'Finland', 'Republic of Finland'), ('FJ', 'FJI', 'Fiji', 'Republic of Fiji'), ('FK', 'FLK', 'Falkland Islands (Malvinas)'), ('FR', 'FRA', 'France', 'French Republic'), ('FO', 'FRO', 'Faroe Islands'), ('FM', 'FSM', 'Micronesia, Federated States of', 'Federated States of Micronesia'), ('GA', 'GAB', 'Gabon', 'Gabonese Republic'), ('GB', 'GBR', 'United Kingdom', 'United Kingdom of Great Britain and Northern Ireland'), ('GE', 'GEO', 'Georgia'), ('GG', 'GGY', 'Guernsey'), ('GH', 'GHA', 'Ghana', 'Republic of Ghana'), ('GI', 'GIB', 'Gibraltar'), ('GN', 'GIN', 'Guinea', 'Republic of Guinea'), ('GP', 'GLP', 'Guadeloupe'), ('GM', 'GMB', 'Gambia', 'Republic of the Gambia'), ('GW', 'GNB', 'Guinea-Bissau', 'Republic of Guinea-Bissau'), ('GQ', 'GNQ', 'Equatorial Guinea', 'Republic of Equatorial Guinea'), ('GR', 'GRC', 'Greece', 'Hellenic Republic'), ('GD', 'GRD', 'Grenada'), ('GL', 'GRL', 'Greenland'), ('GT', 'GTM', 'Guatemala', 'Republic of Guatemala'), ('GF', 'GUF', 'French Guiana'), ('GU', 'GUM', 'Guam'), ('GY', 'GUY', 'Guyana', 'Republic of Guyana'), ('HK', 'HKG', 'Hong Kong', 'Hong Kong Special Administrative Region of China'), ('HM', 'HMD', 'Heard Island and McDonald Islands'), ('HN', 'HND', 'Honduras', 'Republic of Honduras'), ('HR', 'HRV', 'Croatia', 'Republic of Croatia'), ('HT', 'HTI', 'Haiti', 'Republic of Haiti'), ('HU', 'HUN', 'Hungary'), ('ID', 'IDN', 'Indonesia', 'Republic of Indonesia'), ('IM', 'IMN', 'Isle of Man'), ('IN', 'IND', 'India', 'Republic of India'), ('IO', 'IOT', 'British Indian Ocean Territory'), ('IE', 'IRL', 'Ireland'), ('IR', 'IRN', 'Iran, Islamic Republic of', 'Iran', 'Islamic Republic of Iran'), ('IQ', 'IRQ', 'Iraq', 'Republic of Iraq'), ('IS', 'ISL', 'Iceland', 'Republic of Iceland'), ('IL', 'ISR', 'Israel', 'State of Israel'), ('IT', 'ITA', 'Italy', 'Italian Republic'), ('JM', 'JAM', 'Jamaica'), ('JE', 'JEY', 'Jersey'), ('JO', 'JOR', 'Jordan', 'Hashemite Kingdom of Jordan'), ('JP', 'JPN', 'Japan'), ('KZ', 'KAZ', 'Kazakhstan', 'Republic of Kazakhstan'), ('KE', 'KEN', 'Kenya', 'Republic of Kenya'), ('KG', 'KGZ', 'Kyrgyzstan', 'Kyrgyz Republic'), ('KH', 'KHM', 'Cambodia', 'Kingdom of Cambodia'), ('KI', 'KIR', 'Kiribati', 'Republic of Kiribati'), ('KN', 'KNA', 'Saint Kitts and Nevis'), ('KR', 'KOR', 'Korea, Republic of', 'South Korea'), ('KW', 'KWT', 'Kuwait', 'State of Kuwait'), ('LA', 'LAO', "Lao People's Democratic Republic", 'Laos'), ('LB', 'LBN', 'Lebanon', 'Lebanese Republic'), ('LR', 'LBR', 'Liberia', 'Republic of Liberia'), ('LY', 'LBY', 'Libya'), ('LC', 'LCA', 'Saint Lucia'), ('LI', 'LIE', 'Liechtenstein', 'Principality of Liechtenstein'), ('LK', 'LKA', 'Sri Lanka', 'Democratic Socialist Republic of Sri Lanka'), ('LS', 'LSO', 'Lesotho', 'Kingdom of Lesotho'), ('LT', 'LTU', 'Lithuania', 'Republic of Lithuania'), ('LU', 'LUX', 'Luxembourg', 'Grand Duchy of Luxembourg'), ('LV', 'LVA', 'Latvia', 'Republic of Latvia'), ('MO', 'MAC', 'Macao', 'Macao Special Administrative Region of China'), ('MF', 'MAF', 'Saint Martin (French part)'), ('MA', 'MAR', 'Morocco', 'Kingdom of Morocco'), ('MC', 'MCO', 'Monaco', 'Principality of Monaco'), ('MD', 'MDA', 'Moldova, Republic of', 'Moldova', 'Republic of Moldova'), ('MG', 'MDG', 'Madagascar', 'Republic of Madagascar'), ('MV', 'MDV', 'Maldives', 'Republic of Maldives'), ('MX', 'MEX', 'Mexico', 'United Mexican States'), ('MH', 'MHL', 'Marshall Islands', 'Republic of the Marshall Islands'), ('MK', 'MKD', 'North Macedonia', 'Republic of North Macedonia'), ('ML', 'MLI', 'Mali', 'Republic of Mali'), ('MT', 'MLT', 'Malta', 'Republic of Malta'), ('MM', 'MMR', 'Myanmar', 'Republic of Myanmar'), ('ME', 'MNE', 'Montenegro'), ('MN', 'MNG', 'Mongolia'), ('MP', 'MNP', 'Northern Mariana Islands', 'Commonwealth of the Northern Mariana Islands'), ('MZ', 'MOZ', 'Mozambique', 'Republic of Mozambique'), ('MR', 'MRT', 'Mauritania', 'Islamic Republic of Mauritania'), ('MS', 'MSR', 'Montserrat'), ('MQ', 'MTQ', 'Martinique'), ('MU', 'MUS', 'Mauritius', 'Republic of Mauritius'), ('MW', 'MWI', 'Malawi', 'Republic of Malawi'), ('MY', 'MYS', 'Malaysia'), ('YT', 'MYT', 'Mayotte'), ('NA', 'NAM', 'Namibia', 'Republic of Namibia'), ('NC', 'NCL', 'New Caledonia'), ('NE', 'NER', 'Niger', 'Republic of the Niger'), ('NF', 'NFK', 'Norfolk Island'), ('NG', 'NGA', 'Nigeria', 'Federal Republic of Nigeria'), ('NI', 'NIC', 'Nicaragua', 'Republic of Nicaragua'), ('NU', 'NIU', 'Niue'), ('NL', 'NLD', 'Netherlands', 'Kingdom of the Netherlands'), ('NO', 'NOR', 'Norway', 'Kingdom of Norway'), ('NP', 'NPL', 'Nepal', 'Federal Democratic Republic of Nepal'), ('NR', 'NRU', 'Nauru', 'Republic of Nauru'), ('NZ', 'NZL', 'New Zealand'), ('OM', 'OMN', 'Oman', 'Sultanate of Oman'), ('PK', 'PAK', 'Pakistan', 'Islamic Republic of Pakistan'), ('PA', 'PAN', 'Panama', 'Republic of Panama'), ('PN', 'PCN', 'Pitcairn'), ('PE', 'PER', 'Peru', 'Republic of Peru'), ('PH', 'PHL', 'Philippines', 'Republic of the Philippines'), ('PW', 'PLW', 'Palau', 'Republic of Palau'), ('PG', 'PNG', 'Papua New Guinea', 'Independent State of Papua New Guinea'), ('PL', 'POL', 'Poland', 'Republic of Poland'), ('PR', 'PRI', 'Puerto Rico'), ('KP', 'PRK', "Korea, Democratic People's Republic of", 'North Korea', "Democratic People's Republic of Korea"), ('PT', 'PRT', 'Portugal', 'Portuguese Republic'), ('PY', 'PRY', 'Paraguay', 'Republic of Paraguay'), ('PS', 'PSE', 'Palestine, State of', 'the State of Palestine'), ('PF', 'PYF', 'French Polynesia'), ('QA', 'QAT', 'Qatar', 'State of Qatar'), ('RE', 'REU', 'Réunion'), ('RO', 'ROU', 'Romania'), ('RU', 'RUS', 'Russian Federation'), ('RW', 'RWA', 'Rwanda', 'Rwandese Republic'), ('SA', 'SAU', 'Saudi Arabia', 'Kingdom of Saudi Arabia'), ('SD', 'SDN', 'Sudan', 'Republic of the Sudan'), ('SN', 'SEN', 'Senegal', 'Republic of Senegal'), ('SG', 'SGP', 'Singapore', 'Republic of Singapore'), ('GS', 'SGS', 'South Georgia and the South Sandwich Islands'), ('SH', 'SHN', 'Saint Helena, Ascension and Tristan da Cunha'), ('SJ', 'SJM', 'Svalbard and Jan Mayen'), ('SB', 'SLB', 'Solomon Islands'), ('SL', 'SLE', 'Sierra Leone', 'Republic of Sierra Leone'), ('SV', 'SLV', 'El Salvador', 'Republic of El Salvador'), ('SM', 'SMR', 'San Marino', 'Republic of San Marino'), ('SO', 'SOM', 'Somalia', 'Federal Republic of Somalia'), ('PM', 'SPM', 'Saint Pierre and Miquelon'), ('RS', 'SRB', 'Serbia', 'Republic of Serbia'), ('SS', 'SSD', 'South Sudan', 'Republic of South Sudan'), ('ST', 'STP', 'Sao Tome and Principe', 'Democratic Republic of Sao Tome and Principe'), ('SR', 'SUR', 'Suriname', 'Republic of Suriname'), ('SK', 'SVK', 'Slovakia', 'Slovak Republic'), ('SI', 'SVN', 'Slovenia', 'Republic of Slovenia'), ('SE', 'SWE', 'Sweden', 'Kingdom of Sweden'), ('SZ', 'SWZ', 'Eswatini', 'Kingdom of Eswatini'), ('SX', 'SXM', 'Sint Maarten (Dutch part)'), ('SC', 'SYC', 'Seychelles', 'Republic of Seychelles'), ('SY', 'SYR', 'Syrian Arab Republic', 'Syria'), ('TC', 'TCA', 'Turks and Caicos Islands'), ('TD', 'TCD', 'Chad', 'Republic of Chad'), ('TG', 'TGO', 'Togo', 'Togolese Republic'), ('TH', 'THA', 'Thailand', 'Kingdom of Thailand'), ('TJ', 'TJK', 'Tajikistan', 'Republic of Tajikistan'), ('TK', 'TKL', 'Tokelau'), ('TM', 'TKM', 'Turkmenistan'), ('TL', 'TLS', 'Timor-Leste', 'Democratic Republic of Timor-Leste'), ('TO', 'TON', 'Tonga', 'Kingdom of Tonga'), ('TT', 'TTO', 'Trinidad and Tobago', 'Republic of Trinidad and Tobago'), ('TN', 'TUN', 'Tunisia', 'Republic of Tunisia'), ('TR', 'TUR', 'Türkiye', 'Republic of Türkiye'), ('TV', 'TUV', 'Tuvalu'), ('TW', 'TWN', 'Taiwan, Province of China', 'Taiwan'), ('TZ', 'TZA', 'Tanzania, United Republic of', 'Tanzania', 'United Republic of Tanzania'), ('UG', 'UGA', 'Uganda', 'Republic of Uganda'), ('UA', 'UKR', 'Ukraine'), ('UM', 'UMI', 'United States Minor Outlying Islands'), ('UY', 'URY', 'Uruguay', 'Eastern Republic of Uruguay'), ('US', 'USA', 'United States', 'United States of America'), ('UZ', 'UZB', 'Uzbekistan', 'Republic of Uzbekistan'), ('VA', 'VAT', 'Holy See (Vatican City State)'), ('VC', 'VCT', 'Saint Vincent and the Grenadines'), ('VE', 'VEN', 'Venezuela, Bolivarian Republic of', 'Venezuela', 'Bolivarian Republic of Venezuela'), ('VG', 'VGB', 'Virgin Islands, British', 'British Virgin Islands'), ('VI', 'VIR', 'Virgin Islands, U.S.', 'Virgin Islands of the United States'), ('VN', 'VNM', 'Viet Nam', 'Vietnam', 'Socialist Republic of Viet Nam'), ('VU', 'VUT', 'Vanuatu', 'Republic of Vanuatu'), ('WF', 'WLF', 'Wallis and Futuna'), ('WS', 'WSM', 'Samoa', 'Independent State of Samoa'), ('YE', 'YEM', 'Yemen', 'Republic of Yemen'), ('ZA', 'ZAF', 'South Africa', 'Republic of South Africa'), ('ZM', 'ZMB', 'Zambia', 'Republic of Zambia'), ('ZW', 'ZWE', 'Zimbabwe', 'Republic of Zimbabwe')]
COUNTRIES = {token.casefold(): row[0] for row in ISO_DATA for token in row}
COUNTRIES.update({
    'united states of america': 'US', 'usa': 'US', 'uk': 'GB', 'united kingdom': 'GB',
    'great britain': 'GB', 'russia': 'RU', 'south korea': 'KR', 'republic of korea': 'KR',
    'north korea': 'KP', 'vietnam': 'VN', 'taiwan': 'TW', 'iran': 'IR',
    'czech republic': 'CZ', 'turkey': 'TR', 'turkiye': 'TR', 'bolivia': 'BO',
    'macau': 'MO', 'hong kong sar': 'HK', 'uae': 'AE', 'ivory coast': 'CI',
    'democratic republic of the congo': 'CD', 'dr congo': 'CD', 'netherlands': 'NL',
})
COUNTRY_NAMES_EN = {row[0]: row[2] for row in ISO_DATA}
COUNTRY_NAMES_EN.update({'RU': 'Russia', 'KR': 'South Korea', 'TW': 'Taiwan', 'VN': 'Vietnam', 'TR': 'Turkey', 'MD': 'Moldova', 'CZ': 'Czechia'})
COUNTRY_NAMES_RU = {
    'DE': 'Германия', 'NL': 'Нидерланды', 'US': 'США', 'GB': 'Великобритания', 'FR': 'Франция',
    'RU': 'Россия', 'FI': 'Финляндия', 'SE': 'Швеция', 'NO': 'Норвегия', 'DK': 'Дания',
    'PL': 'Польша', 'CZ': 'Чехия', 'AT': 'Австрия', 'CH': 'Швейцария', 'IT': 'Италия',
    'ES': 'Испания', 'PT': 'Португалия', 'BE': 'Бельгия', 'IE': 'Ирландия', 'LU': 'Люксембург',
    'EE': 'Эстония', 'LV': 'Латвия', 'LT': 'Литва', 'RO': 'Румыния', 'BG': 'Болгария',
    'HU': 'Венгрия', 'GR': 'Греция', 'TR': 'Турция', 'UA': 'Украина', 'BY': 'Беларусь',
    'KZ': 'Казахстан', 'GE': 'Грузия', 'AM': 'Армения', 'AZ': 'Азербайджан', 'UZ': 'Узбекистан',
    'KG': 'Кыргызстан', 'MD': 'Молдова', 'RS': 'Сербия', 'HR': 'Хорватия', 'SI': 'Словения',
    'SK': 'Словакия', 'IS': 'Исландия', 'CY': 'Кипр', 'MT': 'Мальта', 'IL': 'Израиль',
    'AE': 'ОАЭ', 'SA': 'Саудовская Аравия', 'QA': 'Катар', 'IN': 'Индия', 'SG': 'Сингапур',
    'HK': 'Гонконг', 'TW': 'Тайвань', 'CN': 'Китай', 'JP': 'Япония', 'KR': 'Южная Корея',
    'VN': 'Вьетнам', 'TH': 'Таиланд', 'MY': 'Малайзия', 'ID': 'Индонезия', 'PH': 'Филиппины',
    'AU': 'Австралия', 'NZ': 'Новая Зеландия', 'CA': 'Канада', 'MX': 'Мексика', 'BR': 'Бразилия',
    'AR': 'Аргентина', 'CL': 'Чили', 'CO': 'Колумбия', 'PE': 'Перу', 'ZA': 'ЮАР', 'EG': 'Египет',
    'AL': 'Албания', 'BA': 'Босния и Герцеговина', 'ME': 'Черногория', 'MK': 'Северная Македония',
    'MO': 'Макао', 'MN': 'Монголия', 'PK': 'Пакистан', 'BD': 'Бангладеш', 'LK': 'Шри-Ланка',
}

BILIBILI_CN_MAP = {
    '中国': 'CN', '中国大陆': 'CN', '中国台湾': 'TW', '台湾': 'TW', '中国香港': 'HK', '香港': 'HK',
    '中国澳门': 'MO', '澳门': 'MO', '荷兰': 'NL', '德国': 'DE', '美国': 'US', '英国': 'GB',
    '法国': 'FR', '俄罗斯': 'RU', '日本': 'JP', '韩国': 'KR', '新加坡': 'SG', '加拿大': 'CA',
    '澳大利亚': 'AU', '新西兰': 'NZ', '印度': 'IN', '巴西': 'BR', '意大利': 'IT', '西班牙': 'ES',
    '葡萄牙': 'PT', '瑞士': 'CH', '瑞典': 'SE', '挪威': 'NO', '丹麦': 'DK', '芬兰': 'FI',
    '波兰': 'PL', '捷克': 'CZ', '奥地利': 'AT', '比利时': 'BE', '爱尔兰': 'IE', '罗马尼亚': 'RO',
    '保加利亚': 'BG', '匈牙利': 'HU', '希腊': 'GR', '乌克兰': 'UA', '白俄罗斯': 'BY', '哈萨克斯坦': 'KZ',
    '土耳其': 'TR', '以色列': 'IL', '阿联酋': 'AE', '阿拉伯联合酋长国': 'AE', '沙特阿拉伯': 'SA',
    '卡塔尔': 'QA', '南非': 'ZA', '埃及': 'EG', '越南': 'VN', '泰国': 'TH', '马来西亚': 'MY',
    '印度尼西亚': 'ID', '印尼': 'ID', '菲律宾': 'PH', '墨西哥': 'MX', '阿根廷': 'AR', '智利': 'CL',
    '哥伦比亚': 'CO', '秘鲁': 'PE', '卢森堡': 'LU', '冰岛': 'IS', '爱沙尼亚': 'EE', '拉脱维亚': 'LV',
    '立陶宛': 'LT', '斯洛伐克': 'SK', '斯洛文尼亚': 'SI', '克罗地亚': 'HR', '塞尔维亚': 'RS',
    '摩尔多瓦': 'MD', '格鲁吉亚': 'GE', '亚美尼亚': 'AM', '阿塞拜疆': 'AZ', '乌兹别克斯坦': 'UZ',
    '吉尔吉斯斯坦': 'KG', '塞浦路斯': 'CY', '马耳他': 'MT', '阿尔巴尼亚': 'AL', '黑山': 'ME',
    '北马其顿': 'MK', '波黑': 'BA', '巴基斯坦': 'PK', '孟加拉国': 'BD', '斯里兰卡': 'LK',
    '柬埔寨': 'KH', '老挝': 'LA', '缅甸': 'MM', '蒙古': 'MN', '摩洛哥': 'MA', '尼日利亚': 'NG',
    '肯尼亚': 'KE', '伊朗': 'IR', '伊拉克': 'IQ', '约旦': 'JO', '阿曼': 'OM', '科威特': 'KW',
    '巴林': 'BH', '黎巴嫩': 'LB', '委内瑞拉': 'VE', '厄瓜多尔': 'EC', '乌拉圭': 'UY', '巴拉圭': 'PY',
    '玻利维亚': 'BO', '巴拿马': 'PA', '哥斯达黎加': 'CR', '多米尼加': 'DO', '波多黎各': 'PR',
}
BILIBILI_CALLING_CODES = {
    86: 'CN', 886: 'TW', 852: 'HK', 853: 'MO', 31: 'NL', 49: 'DE', 33: 'FR', 44: 'GB',
    81: 'JP', 82: 'KR', 65: 'SG', 39: 'IT', 34: 'ES', 41: 'CH', 46: 'SE', 47: 'NO',
    45: 'DK', 358: 'FI', 48: 'PL', 43: 'AT', 32: 'BE', 353: 'IE', 351: 'PT', 420: 'CZ',
    40: 'RO', 36: 'HU', 30: 'GR', 380: 'UA', 375: 'BY', 90: 'TR', 972: 'IL', 971: 'AE',
    84: 'VN', 66: 'TH', 60: 'MY', 62: 'ID', 63: 'PH', 91: 'IN', 55: 'BR', 52: 'MX',
    54: 'AR', 56: 'CL', 27: 'ZA', 61: 'AU', 64: 'NZ', 352: 'LU', 354: 'IS', 372: 'EE',
    371: 'LV', 370: 'LT', 421: 'SK', 386: 'SI', 385: 'HR', 381: 'RS', 373: 'MD',
    995: 'GE', 374: 'AM', 994: 'AZ', 998: 'UZ', 357: 'CY', 356: 'MT', 359: 'BG',
}

# Major global airport / IXP IATA codes -> ISO 3166-1 alpha-2 for CDN edge PoP display.
IATA_COUNTRIES = {
    'AMS': 'NL', 'RTM': 'NL', 'GRQ': 'NL', 'FRA': 'DE', 'MUC': 'DE', 'BER': 'DE', 'TXL': 'DE',
    'DUS': 'DE', 'HAM': 'DE', 'STR': 'DE', 'CGN': 'DE', 'NUE': 'DE', 'LHR': 'GB', 'LGW': 'GB',
    'MAN': 'GB', 'EDI': 'GB', 'BHX': 'GB', 'CDG': 'FR', 'ORY': 'FR', 'MRS': 'FR', 'LYS': 'FR',
    'BOD': 'FR', 'MAD': 'ES', 'BCN': 'ES', 'LIS': 'PT', 'OPO': 'PT', 'MXP': 'IT', 'FCO': 'IT',
    'MIL': 'IT', 'PMO': 'IT', 'VCE': 'IT', 'ZRH': 'CH', 'GVA': 'CH', 'VIE': 'AT', 'BRU': 'BE',
    'LUX': 'LU', 'DUB': 'IE', 'ORK': 'IE', 'CPH': 'DK', 'ARN': 'SE', 'GOT': 'SE', 'OSL': 'NO',
    'HEL': 'FI', 'TLL': 'EE', 'RIX': 'LV', 'VNO': 'LT', 'WAW': 'PL', 'KRK': 'PL', 'GDN': 'PL',
    'PRG': 'CZ', 'BTS': 'SK', 'BUD': 'HU', 'OTP': 'RO', 'SOF': 'BG', 'ATH': 'GR', 'SKG': 'GR',
    'BEG': 'RS', 'ZAG': 'HR', 'LJU': 'SI', 'KIV': 'MD', 'KBP': 'UA', 'IEV': 'UA', 'MSQ': 'BY',
    'SVO': 'RU', 'DME': 'RU', 'VKO': 'RU', 'LED': 'RU', 'KZN': 'RU', 'SVX': 'RU', 'OVB': 'RU',
    'VVO': 'RU', 'KHV': 'RU', 'IST': 'TR', 'SAW': 'TR', 'ESB': 'TR', 'IZM': 'TR', 'TBS': 'GE',
    'EVN': 'AM', 'GYD': 'AZ', 'ALA': 'KZ', 'NQZ': 'KZ', 'TAS': 'UZ', 'FRU': 'KG', 'TLV': 'IL',
    'LCA': 'CY', 'MLA': 'MT', 'KEF': 'IS', 'DXB': 'AE', 'AUH': 'AE', 'DOH': 'QA', 'RUH': 'SA',
    'JED': 'SA', 'DMM': 'SA', 'MCT': 'OM', 'KWI': 'KW', 'BAH': 'BH', 'AMM': 'JO', 'CAI': 'EG',
    'JNB': 'ZA', 'CPT': 'ZA', 'DUR': 'ZA', 'LOS': 'NG', 'NBO': 'KE', 'CMN': 'MA',
    'SIN': 'SG', 'HKG': 'HK', 'TPE': 'TW', 'KHH': 'TW', 'MFM': 'MO', 'NRT': 'JP', 'HND': 'JP',
    'KIX': 'JP', 'FUK': 'JP', 'OKA': 'JP', 'ICN': 'KR', 'GMP': 'KR', 'PUS': 'KR', 'BOM': 'IN',
    'DEL': 'IN', 'BLR': 'IN', 'MAA': 'IN', 'HYD': 'IN', 'CCU': 'IN', 'PNQ': 'IN', 'BKK': 'TH',
    'DMK': 'TH', 'CNX': 'TH', 'KUL': 'MY', 'JHB': 'MY', 'PEN': 'MY', 'CGK': 'ID', 'SUB': 'ID',
    'DPS': 'ID', 'MNL': 'PH', 'CEB': 'PH', 'SGN': 'VN', 'HAN': 'VN', 'DAD': 'VN', 'PNH': 'KH',
    'VTE': 'LA', 'RGN': 'MM', 'CMB': 'LK', 'DAC': 'BD', 'KHI': 'PK', 'LHE': 'PK', 'ISB': 'PK',
    'PEK': 'CN', 'PVG': 'CN', 'SHA': 'CN', 'CAN': 'CN', 'SZX': 'CN', 'CTU': 'CN', 'SYD': 'AU',
    'MEL': 'AU', 'BNE': 'AU', 'PER': 'AU', 'ADL': 'AU', 'AKL': 'NZ', 'CHC': 'NZ', 'WLG': 'NZ',
    'IAD': 'US', 'EWR': 'US', 'JFK': 'US', 'LGA': 'US', 'BOS': 'US', 'PHL': 'US', 'ATL': 'US',
    'MIA': 'US', 'TPA': 'US', 'MCO': 'US', 'CLT': 'US', 'ORD': 'US', 'DTW': 'US', 'MSP': 'US',
    'DFW': 'US', 'IAH': 'US', 'AUS': 'US', 'DEN': 'US', 'SLC': 'US', 'PHX': 'US', 'LAS': 'US',
    'LAX': 'US', 'SAN': 'US', 'SJC': 'US', 'SFO': 'US', 'SMF': 'US', 'SEA': 'US', 'PDX': 'US',
    'HNL': 'US', 'ANC': 'US', 'YYZ': 'CA', 'YUL': 'CA', 'YVR': 'CA', 'YYC': 'CA', 'YOW': 'CA',
    'MEX': 'MX', 'GDL': 'MX', 'MTY': 'MX', 'QRO': 'MX', 'GRU': 'BR', 'GIG': 'BR', 'FOR': 'BR',
    'BSB': 'BR', 'POA': 'BR', 'CWB': 'BR', 'EZE': 'AR', 'SCL': 'CL', 'BOG': 'CO', 'MDE': 'CO',
    'LIM': 'PE', 'UIO': 'EC', 'PTY': 'PA', 'SJO': 'CR', 'MVD': 'UY', 'ASU': 'PY', 'CCS': 'VE',
}

DISNEY_PLUS_KEY = 'ZGlzbmV5JmFuZHJvaWQmMS4wLjA.bkeb0m230uUhv8qrAXuNu39tbE_mD5EEhM_NAcohjyA'
DISNEY_PLUS_QUERY = '{"query":"mutation registerDevice($registerDevice: RegisterDeviceInput!) { registerDevice(registerDevice: $registerDevice) { __typename } }","variables":{"registerDevice":{"applicationRuntime":"android","attributes":{"operatingSystem":"Android","operatingSystemVersion":"13"},"deviceFamily":"android","deviceLanguage":"en","deviceProfile":"phone","devicePlatformId":"android"}},"operationName":"registerDevice"}'
YOUTUBE_PREMIUM_QUERY = '{"context":{"client":{"clientName":"MWEB","clientVersion":"2.20261020.00.00","hl":"en","gl":"US"}},"browseId":"SPunlimited"}'

def country(value):
    if not isinstance(value, str):
        return None
    norm = value.strip().casefold()
    res = COUNTRIES.get(norm)
    if res:
        return res
    if norm.startswith('the '):
        return COUNTRIES.get(norm[4:])
    return None

def country_name(code, lang='ru'):
    if not code:
        return ''
    if lang == 'ru':
        return COUNTRY_NAMES_RU.get(code, COUNTRY_NAMES_EN.get(code, code))
    return COUNTRY_NAMES_EN.get(code, code)

def at(obj, path):
    try:
        for key in path.split('.'):
            obj = obj[int(key)] if isinstance(obj, list) else obj[key]
        return obj
    except (KeyError, IndexError, TypeError, ValueError):
        return None

def decode(body):
    try:
        return json.loads((body[4:] if body.startswith(")]}'") else body).strip())
    except (ValueError, TypeError):
        return None

def match(pattern, body):
    values = set(re.findall(pattern, body, re.I))
    return next(iter(values)) if len(values) == 1 else None

class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.regions = []
        self.footer = []
        self.footer_depth = 0
        self.text = []
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'input' and attrs.get('name') == 'region':
            self.regions.append(attrs.get('value', ''))
        if self.footer_depth:
            if tag not in ('area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'):
                self.footer_depth += 1
        elif 'uU7dJb' in attrs.get('class', '').split():
            self.footer_depth = 1
    def handle_endtag(self, tag):
        if self.footer_depth:
            self.footer_depth -= 1
    def handle_data(self, data):
        self.text.append(data)
        if self.footer_depth:
            self.footer.append(data)

@dataclass(frozen=True)
class Probe:
    service: str
    label: str
    method: str
    url: str
    parser: str = 'http'
    kind: str = 'service_region'
    level: int = 2
    data: str = ''
    headers: tuple = ()
    path: str = ''
    follow: bool = True

def P(s, l, m, u, p='http', k='service_region', n=2, **kw):
    return Probe(s, l, m, u, p, k, n, **kw)

CATALOG = [
 P('ipify', 'ipify', 'observed_ip', 'https://api64.ipify.org?format=json', 'http', 'egress', 1),
 P('ifconfig', 'ifconfig.co', 'observed_ip', 'https://ifconfig.co/json', 'http', 'egress', 2),
 P('ipinfo_exit', 'IPinfo', 'observed_ip', 'https://ipinfo.io/json', 'http', 'egress', 2),
 P('cloudflare_exit', 'Cloudflare', 'observed_ip', 'https://www.cloudflare.com/cdn-cgi/trace', 'http', 'egress', 1),
 P('google', 'Google Accounts', 'accounts_region', 'https://accounts.google.com/v3/signin/identifier?flowName=GlifSetupAndroid', 'accounts', n=1, headers=('User-Agent: Mozilla/5.0',)),
 P('youtube', 'YouTube', 'sw_data', 'https://www.youtube.com/sw.js_data', 'json', n=1, path='0.2.0.0.1'),
 P('youtube', 'YouTube', 'html_region', 'https://www.youtube.com/', 'regex', n=1, path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"', headers=('User-Agent: Mozilla/5.0',)),
 P('gemini', 'Gemini', 'rpc_location', 'https://gemini.google.com/_/BardChatUi/data/batchexecute', 'rpc', n=1,
   data='f.req=' + json.dumps([[["K4WWud", json.dumps([[0], ["en-US"]], separators=(',', ':')), None, "generic"]]], separators=(',', ':')),
   headers=('Content-Type: application/x-www-form-urlencoded;charset=UTF-8', 'Accept-Language: en-US', 'User-Agent: Mozilla/5.0')),
 P('gemini', 'Gemini', 'html_alpha3', 'https://gemini.google.com/', 'regex', n=1, path=r',2,1,200,"([A-Z]{3})"', headers=('User-Agent: Mozilla/5.0',)),
 P('google_terms', 'Google Terms', 'country_version', 'https://policies.google.com/terms?hl=en', 'terms', 'service_region', 1),
 P('google_search', 'Google Search', 'homepage_footer', 'https://www.google.com/?hl=en', 'footer', n=2, headers=('User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36', 'Cookie: SOCS=CAI', 'Accept-Language: en-US')),
 P('google_search', 'Google Search', 'serp_ip_location', 'https://www.google.com/search?q=weather&hl=en&pws=0', 'serp', n=2, headers=('User-Agent: Mozilla/5.0', 'Accept-Language: en-US')),
 P('google_play', 'Google Play', 'footer', 'https://play.google.com/store?hl=en', 'play', n=2, headers=('Cookie: SOCS=CAI',)),
 P('chatgpt', 'ChatGPT', 'bootstrap_region', 'https://ab.chatgpt.com/v1/initialize', 'json', n=1, path='derived_fields.country', data='{}', headers=('Content-Type: application/json', 'Statsig-Api-Key: client-zUdXdSTygXJdzoE0sWTkP8GKTVsUMF2IRM7ShVO2JAG')),
 P('chatgpt', 'ChatGPT', 'html_ssr_country', 'https://chatgpt.com/', 'regex', n=1, path=r'"ip"\s*:\s*"[^"]+"\s*,\s*"country"\s*:\s*"([A-Z]{2})"'),
 P('chatgpt', 'ChatGPT', 'web', 'https://chatgpt.com/', 'http', 'availability', 1),
 P('claude', 'Claude', 'bootstrap', 'https://claude.ai/api/bootstrap', 'json', n=1, path='statsig.user.country', headers=('Anthropic-Client-Platform: android', 'User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('claude', 'Claude', 'web', 'https://claude.ai/', 'http', 'availability', 1),
 P('netflix', 'Netflix', 'title_region', 'https://www.netflix.com/title/81280792', 'regex', path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('netflix', 'Netflix / Fast', 'client_location', 'https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1', 'json', path='client.location.country', n=1),
 P('spotify', 'Spotify', 'accounts_status', 'https://accounts.spotify.com/status', 'regex', path=r'"geoLocationCountryCode"\s*:\s*"([A-Z]{2})"', n=1),
 P('spotify', 'Spotify', 'signup_region', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'json', path='country', headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 # Public frontend application identifiers, not account/session credentials.
 P('twitch', 'Twitch', 'graphql_region', 'https://gql.twitch.tv/gql', 'json', path='0.data.requestInfo.countryCode', n=1,
   headers=('Content-Type: application/json', 'Client-Id: kimne78kx3ncx6brgo4mv6wki5h1ko'),
   data='[{"operationName":"VerifyEmail_CurrentUser","variables":{},"extensions":{"persistedQuery":{"version":1,"sha256Hash":"f9e7dcdf7e99c314c82d8f7f725fab5f99d1df3d7359b53c9ae122deec590198"}}}]'),
 P('reddit', 'Reddit', 'chat_widget', 'https://www.reddit.com/svc/shreddit/reddit-chat', 'regex', path=r'country="([A-Z]{2})"'),
 P('twitch', 'Twitch', 'page_region', 'https://www.twitch.tv/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('reddit', 'Reddit', 'not_found_region', 'https://www.reddit.com/api/v1/not-found', 'regex', path=r'country code:\s*([A-Z]{2})'),
 P('tiktok', 'TikTok', 'privacy_region', 'https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988', 'json', path='body.appProps.region'),
 P('apple', 'Apple', 'gcc', 'https://gspe1-ssl.ls.apple.com/pep/gcc', 'plain'),
 P('steam', 'Steam', 'country_cookie', 'https://store.steampowered.com/', 'cookie', path=r'(?im)^set-cookie:\s*steamCountry=([A-Z]{2})(?:%|;|$)'),
 P('microsoft', 'Microsoft', 'login_country', 'https://login.live.com/', 'regex', path=r'"sRequestCountry"\s*:\s*"([A-Z]{2})"'),
 P('bing', 'Bing', 'page_region', 'https://www.bing.com/search?q=weather', 'regex', path=r'\bRegion\s*:\s*"([A-Z]{2})"'),
 P('jetbrains', 'JetBrains', 'geo', 'https://data.services.jetbrains.com/geo', 'json', path='code'),
 P('ookla', 'Ookla', 'sdk_location', 'https://www.speedtest.net/api/js/config-sdk', 'json', path='location.countryCode'),
 P('playstation', 'PlayStation', 'country_cookie', 'https://www.playstation.com/', 'cookie', path=r'(?im)^set-cookie:\s*country=([A-Z]{2})(?:;|$)'),
 P('primevideo', 'Prime Video', 'territory', 'https://www.primevideo.com/', 'regex', path=r'"currentTerritory"\s*:\s*"([A-Z]{2})"'),
 P('deezer', 'Deezer', 'offers_region', 'https://www.deezer.com/en/offers', 'regex', path=r"'country':\s*'([A-Z]{2})'"),
 P('paramount', 'Paramount+', 'redirect_territory', 'https://www.paramountplus.com/', 'redirect_country', n=3),
 P('disney', 'Disney+', 'physical_location_hdr', 'https://www.disneyplus.com/', 'header', n=2, path=r'(?im)^physical-location:\s*([A-Z]{2})\r?$'),
 P('disney', 'Disney+', 'bamgrid_region', 'https://disney.api.edge.bamgrid.com/graph/v1/device/graphql', 'json', n=2,
   path='extensions.sdk.session.location.countryCode', data=DISNEY_PLUS_QUERY,
   headers=('Content-Type: application/json', 'Authorization: Bearer ' + DISNEY_PLUS_KEY)),
 P('disney', 'Disney+', 'bamgrid_access', 'https://disney.api.edge.bamgrid.com/graph/v1/device/graphql', 'disney_access', 'availability', 2,
   data=DISNEY_PLUS_QUERY, headers=('Content-Type: application/json', 'Authorization: Bearer ' + DISNEY_PLUS_KEY)),
 P('disney', 'Disney+', 'page_country', 'https://www.disneyplus.com/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('max', 'HBO Max', 'page_territory', 'https://www.max.com/', 'regex', n=3, path=r'"currentLocationTerritory"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'innertube_browse', 'https://www.youtube.com/youtubei/v1/browse', 'yt_premium', 'availability', 1,
   data=YOUTUBE_PREMIUM_QUERY, headers=('Content-Type: application/json',)),
 P('youtube_premium', 'YouTube Premium', 'landing', 'https://www.youtube.com/premium', 'http', 'availability'),
 P('youtube_noads', 'YouTube No Ads', 'watch_ads', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ', 'yt_noads', 'availability', 2),
 P('youtube_music', 'YouTube Music', 'landing', 'https://music.youtube.com/', 'http', 'availability'),
 P('spotify_signup', 'Spotify Signup', 'signup_access', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'spotify_access', 'availability', 2,
   headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('google_search', 'Google Search', 'search_http', 'https://www.google.com/search?q=cats', 'google_search_access', 'availability', 2,
   headers=('Cookie: SOCS=CAI', 'Accept-Language: en-US,en;q=0.9')),
 P('gemini', 'Gemini', 'web', 'https://gemini.google.com/', 'http', 'availability', 1),
 P('aistudio', 'Google AI Studio', 'web', 'https://aistudio.google.com/', 'http', 'availability'),
 P('notebooklm', 'NotebookLM', 'web', 'https://notebooklm.google.com/', 'http', 'availability'),
 P('youtube_cdn', 'YouTube CDN', 'mapping', 'https://redirector.googlevideo.com/report_mapping?di=no', 'cdn_node', 'cdn', 2),
 P('netflix_cdn', 'Netflix CDN', 'fast_targets', 'https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1', 'netflix_cdn', 'cdn', 2),
 P('cloudflare_geo', 'Cloudflare GeoIP', 'trace_country', 'https://www.cloudflare.com/cdn-cgi/trace', 'regex', 'geoip', 2, path=r'(?m)^loc=([A-Z]{2})$'),
 P('cloudflare_cdn', 'Cloudflare CDN', 'speed_meta', 'https://speed.cloudflare.com/meta', 'cf_meta_cdn', 'cdn', 2, headers=('Referer: https://speed.cloudflare.com',)),
 P('cloudflare_cdn', 'Cloudflare CDN', 'trace', 'https://www.cloudflare.com/cdn-cgi/trace', 'trace_cdn', 'cdn', 2),
]

for s, l, u in [
 ('gemini_api', 'Gemini API', 'https://generativelanguage.googleapis.com/v1beta/models'),
 ('openai_api', 'OpenAI API', 'https://api.openai.com/v1/models'),
 ('anthropic_api', 'Anthropic API', 'https://api.anthropic.com/v1/models'),
 ('grok_api', 'Grok API', 'https://api.x.ai/v1/models'),
 ('openrouter_api', 'OpenRouter API', 'https://openrouter.ai/api/v1/auth/key'),
 ('groq_api', 'Groq API', 'https://api.groq.com/openai/v1/models'),
 ('together_api', 'Together API', 'https://api.together.xyz/v1/models'),
 ('fireworks_api', 'Fireworks API', 'https://api.fireworks.ai/inference/v1/models'),
 ('cohere_api', 'Cohere API', 'https://api.cohere.com/v1/models'),
 ('cerebras_api', 'Cerebras API', 'https://api.cerebras.ai/v1/models'),
 ('replicate_api', 'Replicate API', 'https://api.replicate.com/v1/models'),
 ('deepseek_api', 'DeepSeek API', 'https://api.deepseek.com/models'),
 ('mistral_api', 'Mistral API', 'https://api.mistral.ai/v1/models'),
 ('perplexity_api', 'Perplexity API', 'https://api.perplexity.ai/chat/completions'),
 ('hf_api', 'Hugging Face API', 'https://huggingface.co/api/whoami-v2'),
 ('elevenlabs_api', 'ElevenLabs API', 'https://api.elevenlabs.io/v1/user'),
 ('nvidia_api', 'NVIDIA NIM API', 'https://integrate.api.nvidia.com/v1/models'),
 ('sambanova_api', 'SambaNova API', 'https://api.sambanova.ai/v1/models'),
 ('github_copilot_api', 'GitHub Copilot API', 'https://api.githubcopilot.com/models'),
 ('cursor_api', 'Cursor API', 'https://api2.cursor.sh/'),
 ('qwen_api', 'Qwen API', 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1/models'),
 ('qwen_cn', 'Qwen CN API', 'https://dashscope.aliyuncs.com/compatible-mode/v1/models'),
 ('kimi_api', 'Kimi API', 'https://api.moonshot.ai/v1/models'),
 ('kimi_cn', 'Kimi CN API', 'https://api.moonshot.cn/v1/models'),
 ('glm_api', 'GLM API', 'https://api.z.ai/api/paas/v4/models'),
 ('glm_cn', 'GLM CN API', 'https://open.bigmodel.cn/api/paas/v4/models'),
 ('minimax_api', 'MiniMax API', 'https://api.minimax.io/v1/models'),
 ('minimax_cn', 'MiniMax CN API', 'https://api.minimaxi.com/v1/models'),
 ('doubao_api', 'Doubao API', 'https://ark.cn-beijing.volces.com/api/v3/models'),
 ('siliconflow_api', 'SiliconFlow API', 'https://api.siliconflow.cn/v1/models'),
]:
    extra_hdrs = ('anthropic-version: 2023-06-01',) if s == 'anthropic_api' else (('Content-Type: application/json',) if s == 'perplexity_api' else ())
    extra_data = '{}' if s == 'perplexity_api' else ''
    CATALOG.append(P(s, l, 'api_http', u, 'http', 'availability', 2, headers=extra_hdrs, data=extra_data))

for s, l, u, n in [
 ('disney', 'Disney+', 'https://www.disneyplus.com/', 2), ('netflix', 'Netflix', 'https://www.netflix.com/', 2),
 ('spotify', 'Spotify', 'https://open.spotify.com/', 2), ('spotify_signup', 'Spotify Signup', 'https://www.spotify.com/signup', 2),
 ('reddit_guest', 'Reddit Guest', 'https://www.reddit.com/', 2), ('hulu', 'Hulu', 'https://www.hulu.com/', 3),
 ('max', 'HBO Max', 'https://www.max.com/', 3), ('amazon', 'Amazon', 'https://www.amazon.com/', 3),
 ('grok', 'Grok', 'https://grok.com/', 2), ('qwen', 'Qwen', 'https://chat.qwen.ai/', 2),
 ('perplexity', 'Perplexity', 'https://www.perplexity.ai/', 2), ('deepseek', 'DeepSeek', 'https://chat.deepseek.com/', 2),
 ('mistral', 'Le Chat', 'https://chat.mistral.ai/', 2), ('copilot', 'Copilot', 'https://copilot.microsoft.com/', 2),
 ('cursor', 'Cursor', 'https://cursor.com/', 2), ('windsurf', 'Windsurf', 'https://windsurf.com/', 2),
 ('midjourney', 'Midjourney', 'https://www.midjourney.com/', 2), ('elevenlabs', 'ElevenLabs', 'https://elevenlabs.io/', 2),
 ('suno', 'Suno', 'https://suno.com/', 2), ('runway', 'Runway', 'https://runwayml.com/', 2),
 ('manus', 'Manus', 'https://manus.im/', 2), ('v0', 'v0', 'https://v0.dev/', 2),
 ('lovable', 'Lovable', 'https://lovable.dev/', 2), ('character_ai', 'Character.AI', 'https://character.ai/', 2),
 ('dazn', 'DAZN', 'https://www.dazn.com/', 3), ('paramount', 'Paramount+', 'https://www.paramountplus.com/', 3),
 ('bbc', 'BBC iPlayer', 'https://www.bbc.co.uk/iplayer', 3), ('itvx', 'ITVX', 'https://www.itv.com/', 3),
 ('peacock', 'Peacock', 'https://www.peacocktv.com/', 3), ('crunchyroll', 'Crunchyroll', 'https://www.crunchyroll.com/', 3),
 ('apple_tv', 'Apple TV', 'https://tv.apple.com/', 2), ('discovery', 'Discovery+', 'https://www.discoveryplus.com/', 3),
 ('bilibili', 'Bilibili', 'https://www.bilibili.com/', 3), ('iqiyi', 'iQIYI', 'https://www.iq.com/', 3),
 ('abema', 'ABEMA', 'https://abema.tv/', 3), ('tver', 'TVer', 'https://tver.jp/', 3),
 ('niconico', 'Niconico', 'https://www.nicovideo.jp/', 3), ('viu', 'Viu', 'https://www.viu.com/', 3),
 ('hotstar', 'JioHotstar', 'https://www.hotstar.com/', 3), ('sonyliv', 'SonyLIV', 'https://www.sonyliv.com/', 3),
 ('ivi', 'Ivi', 'https://www.ivi.ru/', 3), ('kinopoisk', 'Kinopoisk', 'https://www.kinopoisk.ru/', 3),
 ('vk', 'VK', 'https://m.vk.com/', 3), ('rutube', 'Rutube', 'https://rutube.ru/', 3),
 ('pandora', 'Pandora', 'https://www.pandora.com/', 3), ('tidal', 'Tidal', 'https://tidal.com/', 3),
 ('soundcloud', 'SoundCloud', 'https://soundcloud.com/', 3), ('bandcamp', 'Bandcamp', 'https://bandcamp.com/', 3),
 ('espn', 'ESPN', 'https://www.espn.com/', 3), ('nba', 'NBA', 'https://www.nba.com/', 3),
 ('f1', 'F1 TV', 'https://f1tv.formula1.com/', 3), ('fubo', 'Fubo', 'https://www.fubo.tv/', 3),
 ('crave', 'Crave', 'https://www.crave.ca/', 3), ('stan', 'Stan', 'https://www.stan.com.au/', 3),
 ('tvnz', 'TVNZ', 'https://www.tvnz.co.nz/', 3),
 ('wavve', 'Wavve', 'https://www.wavve.com/', 3), ('tving', 'TVING', 'https://www.tving.com/', 3),
 ('coupang', 'Coupang Play', 'https://www.coupangplay.com/', 3), ('mytv', 'myTV SUPER', 'https://www.mytvsuper.com/', 3),
 ('now', 'NOW', 'https://www.nowtv.com/', 3), ('sky', 'Sky', 'https://www.sky.com/', 3),
 ('joyn', 'Joyn', 'https://www.joyn.de/', 3), ('rtl', 'RTL+', 'https://plus.rtl.de/', 3),
 ('arte', 'ARTE', 'https://www.arte.tv/', 3), ('canal', 'CANAL+', 'https://www.canalplus.com/', 3),
]:
    CATALOG.append(P(s, l, 'landing', u, 'http', 'availability', n))


# Only public, read-only provider metadata endpoints. Do not copy credential,
# playback token or login attempts from upstream scripts.
CATALOG += [
 P('abema', 'ABEMA', 'ip_check', 'https://api.abema.io/v1/ip/check?device=android', 'field', n=3, path='isoCountryCode'),
 P('dazn', 'DAZN', 'startup', 'https://startup.core.indazn.com/misl/v5/Startup', 'json', n=3, path='Region.GeolocatedCountry',
   data=json.dumps({'LandingPageKey': 'generic', 'Languages': 'en', 'Platform': 'web', 'PlatformAttributes': {}, 'Manufacturer': '', 'PromoCode': '', 'Version': '2'}),
   headers=('Content-Type: application/json',)),
 P('sling', 'Sling TV', 'geo', 'https://p-geo.movetv.com/geo', 'json', n=3, path='country'),
 P('iqiyi', 'iQIYI', 'client_header', 'https://www.iq.com/', 'header', n=3, path=r'(?im)^x-custom-client-ip:[^\r\n]*:([A-Z]{2})\s*$'),
 P('catchplay', 'Catchplay+', 'geo', 'https://sunapi.catchplay.com/geo', 'field', n=3, path='isoCode'),
 P('francetv', 'France TV', 'edge_geo', 'https://geo-info.ftven.fr/ws/edgescape.json', 'json', n=3, path='reponse.geo_info.country_code'),
 P('tvb', 'TVBAnywhere', 'geoip', 'https://uapisfm.tvbanywhere.com.sg/geoip/check/platform/android', 'json', n=3, path='country'),
 P('sbs', 'SBS on Demand', 'network', 'https://www.sbs.com.au/api/v3/network', 'field', n=3, path='country_code'),
 P('nhk', 'NHK+', 'geoip', 'https://location-plus.nhk.jp/geoip/area.json', 'field', n=3, path='country_code'),
 P('bilibili', 'Bilibili', 'zone', 'https://api.bilibili.com/x/web-interface/zone', 'bilibili', n=2),
 P('fubo', 'Fubo', 'location', 'https://api.fubo.tv/v3/location', 'field', n=3, path='country_code2', headers=('Origin: https://www.fubo.tv', 'Referer: https://www.fubo.tv/')),
 P('rakuten', 'Rakuten TV', 'market', 'https://gizmo.rakuten.tv/v3/me/start?classification_id=5&device_identifier=web&locale=en&market_code=uk', 'field', n=3, path='iso3166_code',
   data='{"device_metadata":{"brand":"web","model":"web","os":"linux","os_version":"1","serial_number":"1","uid":"1","app_version":"1","trusted_uid":false,"year":2025}}',
   headers=('Content-Type: application/json',)),
 P('mytv', 'myTV SUPER', 'session_region', 'https://www.mytvsuper.com/api/auth/getSession/self/', 'field', n=3, path='country_code'),
 P('hotstar', 'JioHotstar', 'geo_cookie', 'https://www.hotstar.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bgeo=([A-Z]{2})(?:[,;\s]|$)'),
 P('zee5', 'ZEE5', 'country_cookie', 'https://www.zee5.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('eurosport', 'Eurosport', 'country_cookie', 'https://www.eurosport.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\beurosport_country_code=([A-Z]{2})(?:[;,\s]|$)'),
 P('skyshowtime', 'SkyShowtime', 'active_territory', 'https://www.skyshowtime.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bactiveTerritory=([A-Z]{2})(?:[;,\s]|$)'),
 P('discovery', 'Discovery+', 'territory', 'https://global-prod.disco-api.com/bootstrapInfo', 'field', n=3, path='mainTerritoryCode',
   headers=('X-Disco-Client: WEB:UNKNOWN:dplus_us:25.2.0', 'X-Disco-Params: realm=go,bid=dplus,features=ar')),
 P('sonyliv', 'SonyLIV', 'user_location', 'https://apiv2.sonyliv.com/AGL/1.4/A/ENG/WEB/ALL/USER/ULD', 'field', n=3, path='country_code'),
 P('youtube_music', 'YouTube Music', 'page_region', 'https://music.youtube.com/', 'regex', path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'page_region', 'https://www.youtube.com/premium', 'regex', path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('sora', 'Sora', 'web', 'https://sora.chatgpt.com/', 'http', 'availability', 2),
 P('chatgpt', 'ChatGPT', 'edge_client_location', 'https://chatgpt.com/cdn-cgi/trace', 'regex', 'service_edge_geo', 1, path=r'(?m)^loc=([A-Z]{2})$'),
 P('claude', 'Claude', 'edge_client_location', 'https://claude.ai/cdn-cgi/trace', 'regex', 'service_edge_geo', 1, path=r'(?m)^loc=([A-Z]{2})$'),
 P('sora', 'Sora', 'edge_client_location', 'https://sora.chatgpt.com/cdn-cgi/trace', 'regex', 'service_edge_geo', 2, path=r'(?m)^loc=([A-Z]{2})$'),
 P('chatgpt', 'ChatGPT', 'compliance', 'https://api.openai.com/compliance/cookie_requirements', 'http', 'availability', 2),
 P('grok', 'Grok', 'web_region', 'https://grok.com/', 'response_region', n=2),
 P('claude', 'Claude', 'bootstrap_country', 'https://claude.ai/api/bootstrap', 'response_region', n=2, headers=('Anthropic-Client-Platform: android', 'User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('copilot', 'Copilot', 'user_region', 'https://copilot.microsoft.com/c/api/user', 'json', 'service_region', 2, path='regionCode'),
 P('cursor', 'Cursor', 'country_cookie', 'https://cursor.com/', 'cookie', 'service_region', 2, path=r'(?im)^set-cookie:[^\r\n]*?\blogoCountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('elevenlabs', 'ElevenLabs', 'country_cookie', 'https://elevenlabs.io/', 'cookie', 'service_region', 2, path=r'(?im)^set-cookie:[^\r\n]*?\bgeo_country=([A-Z]{2})(?:[;,\s]|$)'),
 P('midjourney', 'Midjourney', 'initial_geo', 'https://www.midjourney.com/', 'regex', 'service_region', 2, path=r'"initialGeo"\s*:\s*\{\s*"country"\s*:\s*"([A-Z]{2})"'),
]

# Geographic breadth from the regional references; country parsing is attempted
# for each actual service response, not inferred from its brand, domain or market.
for s, l, u in [
 ('britbox', 'BritBox', 'https://www.britbox.com/'), ('channel4', 'Channel 4', 'https://www.channel4.com/'),
 ('rai', 'RaiPlay', 'https://www.raiplay.it/'), ('skygo', 'Sky Go', 'https://www.sky.com/watch/sky-go'),
 ('dmm', 'DMM TV', 'https://tv.dmm.com/'), ('unext', 'U-NEXT', 'https://video.unext.jp/'),
 ('hulu_jp', 'Hulu Japan', 'https://www.hulu.jp/'), ('radiko', 'Radiko', 'https://radiko.jp/'),
 ('wowow', 'WOWOW', 'https://www.wowow.co.jp/'), ('fod', 'FOD', 'https://fod.fujitv.co.jp/'),
 ('lemino', 'Lemino', 'https://lemino.docomo.ne.jp/'), ('kktv', 'KKTV', 'https://www.kktv.me/'),
 ('litv', 'LiTV', 'https://www.litv.tv/'), ('hami', 'Hami Video', 'https://hamivideo.hinet.net/'),
 ('bahamut', 'Bahamut Anime', 'https://ani.gamer.com.tw/'), ('linetv', 'LINE TV', 'https://www.linetv.tw/'),
 ('viutv', 'ViuTV', 'https://viu.tv/'), ('nowe', 'Now E', 'https://www.nowe.com/'),
 ('naver', 'Naver TV', 'https://tv.naver.com/'), ('soop', 'SOOP / Afreeca', 'https://www.sooplive.co.kr/'),
 ('kocowa', 'KOCOWA', 'https://www.kocowa.com/'), ('watcha', 'Watcha', 'https://watcha.com/'),
 ('binge', 'Binge', 'https://binge.com.au/'), ('abciview', 'ABC iview', 'https://iview.abc.net.au/'),
 ('7plus', '7plus', 'https://7plus.com.au/'), ('neon', 'Neon', 'https://www.neontv.co.nz/'),
 ('skynz', 'Sky NZ', 'https://www.sky.co.nz/'), ('threenow', 'ThreeNow', 'https://www.threenow.co.nz/'),
 ('kayo', 'Kayo Sports', 'https://kayosports.com.au/'), ('directvgo', 'DGO', 'https://www.directvgo.com/'),
 ('mewatch', 'meWATCH', 'https://www.mewatch.sg/'), ('vidio', 'Vidio', 'https://www.vidio.com/'),
 ('trueid', 'TrueID', 'https://www.trueid.net/'), ('aisplay', 'AIS PLAY', 'https://aisplay.ais.co.th/'),
 ('tv360', 'TV360', 'https://tv360.vn/'), ('myvideo', 'MyVideo', 'https://www.myvideo.net.tw/'),
 ('viaplay', 'Viaplay', 'https://viaplay.com/'), ('molotov', 'Molotov', 'https://www.molotov.tv/'),
 ('zdf', 'ZDF', 'https://www.zdf.de/'), ('nlziet', 'NLZIET', 'https://www.nlziet.nl/'),
 ('videoland', 'Videoland', 'https://www.videoland.com/'), ('npo', 'NPO Start', 'https://npo.nl/start'),
 ('movistar', 'Movistar Plus+', 'https://www.movistarplus.es/'), ('tubi', 'Tubi', 'https://tubitv.com/'),
 ('pluto', 'Pluto TV', 'https://pluto.tv/'), ('philo', 'Philo', 'https://www.philo.com/'),
 ('starz', 'Starz', 'https://www.starz.com/'), ('shudder', 'Shudder', 'https://www.shudder.com/'),
 ('amcplus', 'AMC+', 'https://www.amcplus.com/'), ('fox', 'FOX', 'https://www.fox.com/'),
 ('cbcg', 'CBC Gem', 'https://gem.cbc.ca/'), ('acorn', 'Acorn TV', 'https://acorn.tv/'),
 ('dstv', 'DStv', 'https://www.dstv.com/'), ('bein', 'beIN Sports', 'https://www.beinsports.com/'),
 ('setanta', 'Setanta Sports', 'https://setantasports.com/'), ('nfl', 'NFL+', 'https://www.nfl.com/plus'),
 ('megogo', 'MEGOGO', 'https://megogo.net/'), ('amediateka', 'Amediateka', 'https://www.amediateka.ru/'),
 ('yandex_music', 'Yandex Music', 'https://music.yandex.ru/'), ('sound', 'Zvuk', 'https://zvuk.com/'),
 ('vk_music', 'VK Music', 'https://music.vk.com/'), ('telegram', 'Telegram Web', 'https://web.telegram.org/'),
 ('discord', 'Discord', 'https://discord.com/'), ('x', 'X', 'https://x.com/'),
 ('instagram', 'Instagram', 'https://www.instagram.com/'), ('facebook', 'Facebook', 'https://www.facebook.com/'),
 ('threads', 'Threads', 'https://www.threads.net/'), ('github', 'GitHub', 'https://github.com/'),
 ('google_drive', 'Google Drive', 'https://drive.google.com/'), ('google_maps', 'Google Maps', 'https://www.google.com/maps?hl=en'),
 ('gmail', 'Gmail', 'https://mail.google.com/'), ('google_news', 'Google News', 'https://news.google.com/'),
 ('google_shopping', 'Google Shopping', 'https://shopping.google.com/'), ('google_translate', 'Google Translate', 'https://translate.google.com/'),
 ('huggingface', 'Hugging Face', 'https://huggingface.co/'), ('poe', 'Poe', 'https://poe.com/'),
 ('meta_ai', 'Meta AI', 'https://www.meta.ai/'), ('kimi', 'Kimi', 'https://www.kimi.com/'),
 ('glm', 'GLM', 'https://chat.z.ai/'), ('minimax', 'MiniMax', 'https://www.minimax.io/'),
 ('doubao', 'Doubao', 'https://www.doubao.com/'),
]:
    lvl = 2 if s in ('instagram', 'google_maps', 'huggingface', 'poe', 'meta_ai', 'kimi', 'glm', 'minimax', 'doubao') else 3
    if s == 'facebook':
        hdrs = ('Sec-Fetch-Mode: navigate', 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8')
    elif s == 'google_maps':
        hdrs = ('Cookie: SOCS=CAI', 'Accept-Language: en-US')
    else:
        hdrs = ()
    CATALOG.append(P(s, l, 'landing', u, 'http', 'availability', lvl, headers=hdrs))

# Direct product metadata, not language selectors or third-party GeoIP.
CATALOG += [
 P('disney', 'Disney+', 'request_location', 'https://www.disneyplus.com/', 'response_region', n=2),
 P('disney', 'Disney+', 'market_redirect', 'https://www.disneyplus.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})-([a-z]{2})(?:/|$)'),
 P('max', 'HBO Max', 'country_cookie', 'https://www.max.com/', 'cookie', n=2, follow=False, path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max', 'HBO Max', 'country_cookie_new', 'https://www.hbomax.com/', 'cookie', n=2, follow=False, path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max', 'HBO Max', 'market_redirect', 'https://www.hbomax.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})/([a-z]{2})(?:/|$)'),
 P('paramount', 'Paramount+', 'market_redirect', 'https://www.paramountplus.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})(?:/|$)'),
 P('instagram', 'Instagram', 'polaris_country', 'https://www.instagram.com/', 'regex', n=2, path=r'"PolarisSiteData",\s*\[\],\s*\{\s*"country_code"\s*:\s*"([A-Z]{2})"'),
 P('apple_tv', 'Apple TV', 'geo_cookie', 'https://tv.apple.com/', 'cookie', n=2, path=r'(?im)^set-cookie:\s*geo=([A-Z]{2})(?:[;,\s]|$)'),
 P('google_news', 'Google News', 'redirect_gl', 'https://news.google.com/', 'news_redirect', 'storefront_region', 2),
 P('spotify_signup', 'Spotify Signup', 'signup_region', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'json', path='country', headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('reddit_guest', 'Reddit Guest', 'chat_widget', 'https://www.reddit.com/svc/shreddit/reddit-chat', 'regex', path=r'country="([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'purchase_country', 'https://www.youtube.com/premium', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('youtube_music', 'YouTube Music', 'settings_country', 'https://music.youtube.com/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('ookla', 'Ookla', 'client_config_xml', 'https://www.speedtest.net/speedtest-config.php', 'xml_client_country'),
 P('bing', 'Bing', 'redirect_market', 'https://www.bing.com/search?q=weather', 'bing_redirect'),
 P('playstation', 'PlayStation', 'store_country_cookie', 'https://store.playstation.com/', 'cookie', path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:;|$)'),
 P('primevideo', 'Prime Video', 'current_country', 'https://www.primevideo.com/', 'field', path='currentCountryCode'),
 P('netflix', 'Netflix', 'request_country', 'https://www.netflix.com/', 'regex', path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('google_search', 'Google Search', 'search_context', 'https://www.google.com/search?q=weather&hl=en&pws=0', 'country_context', n=2, headers=('Cookie: SOCS=CAI',)),
 P('google_maps', 'Google Maps', 'app_options', 'https://www.google.com/maps?hl=en', 'maps_options', 'service_region', 2, headers=('Cookie: SOCS=CAI', 'Accept-Language: en-US')),
 P('aistudio', 'Google AI Studio', 'request_context', 'https://aistudio.google.com/', 'country_context', n=2),
 P('notebooklm', 'NotebookLM', 'request_context', 'https://notebooklm.google.com/', 'country_context', n=2),
 P('sbs', 'SBS on Demand', 'network_context', 'https://www.sbs.com.au/api/v3/network?context=odwebsite', 'field', n=3, path='country_code'),
]

# An edge observation is not the application's region. Only accept genuine
# trace replies from the service's own host, with an IP and valid PoP marker.
known_edge = {q.service for q in CATALOG if q.kind == 'service_edge_geo'}
for q in tuple(CATALOG):
    if q.kind not in ('availability', 'service_region', 'storefront_region') or q.service in known_edge:
        continue
    primary = next((x for x in CATALOG if x.service == q.service and x.kind == 'availability'), q)
    host = urlsplit(primary.url).hostname
    if not host or host.endswith(('.google.com', '.youtube.com', '.googleapis.com')):
        continue
    CATALOG.append(P(q.service, primary.label, 'host_edge_trace', 'https://' + host + '/cdn-cgi/trace',
                     'trace_country', 'service_edge_geo', primary.level))
    known_edge.add(q.service)

AI_EGRESS = {'chatgpt', 'claude', 'sora', 'openai_api', 'anthropic_api', 'grok', 'grok_api'}
CATALOG = [replace(q, parser='trace_country', method='edge_client_location' if q.service in AI_EGRESS else q.method)
           if q.kind == 'service_edge_geo' else q for q in CATALOG]

def reputation_probe(addr, label, provider):
    if provider == 'netcoffee':
        return P(provider, label, 'explicit_ip', 'https://ip.net.coffee/api/iprisk/' + str(addr), 'reputation', 'ip_reputation')
    if provider == 'ipnet':
        return P(provider, label, 'explicit_ip', 'https://ipnet.coffee/api/v1/ip/' + str(addr) + '?scenarios=claude,gpt,grok', 'reputation', 'ip_reputation')
    return P(provider, label, 'explicit_ip', 'https://api.ipquery.io/' + str(addr), 'reputation', 'ip_reputation')

REGION_JSON_PATHS = (
    'client.country', 'client.countryCode', 'client.country_code',
    'client.location.country', 'client.location.country_code', 'request.country', 'request.countryCode',
    'request.country_code', 'request.geolocation.country', 'geo.countryCode', 'geo.country_code',
    'geolocation.country', 'geolocation.countryCode', 'visitor.country', 'visitor.countryCode',
    'session.countryCode', 'session.location.countryCode', 'user.countryCode',
    'clientCountry', 'clientCountryCode', 'client_country', 'client_country_code', 'requestCountry',
    'requestCountryCode', 'request_country', 'request_country_code', 'currentRequestCountry', 'visitorCountry',
    'visitorCountryCode', 'visitor_country', 'userCountry', 'userCountryCode', 'ipCountry',
    'ipCountryCode', 'ip_country', 'ip_country_code', 'geoLocationCountryCode', 'geolocatedCountry',
    'GeolocatedCountry', 'currentLocationTerritory', 'extensions.sdk.session.location.countryCode',
    'data.attributes.currentLocationTerritory',
)
REGION_CONTEXT_FIELDS = (
    'clientCountry', 'clientCountryCode', 'client_country', 'client_country_code',
    'requestCountry', 'requestCountryCode', 'request_country', 'request_country_code',
    'visitorCountry', 'visitorCountryCode', 'visitor_country', 'ipCountry', 'ipCountryCode',
    'ip_country', 'ip_country_code', 'geoLocationCountryCode', 'geolocatedCountry',
    'GeolocatedCountry', 'currentLocationTerritory',
)
REGION_HEADERS = (
    'x-client-country', 'x-client-country-code', 'x-visitor-country',
    'x-visitor-country-code', 'x-request-country', 'x-request-country-code',
    'x-ip-country', 'x-ip-country-code', 'x-country-code', 'physical-location',
)

# Explicit-IP databases (never substitute for service country markers).
# Tuple: (service_id, label, url_template, path, parser, kind, headers, force_v4)
GEO = [
 ('country_is', 'country.is', 'https://api.country.is/{ip}', 'country', 'json', 'geoip', (), False),
 ('geojs', 'geojs.io', 'https://get.geojs.io/v1/ip/country.json?ip={ip}', '0.country', 'json', 'geoip', (), False),
 ('ipapi_co', 'ipapi.co', 'https://ipapi.co/{ip}/json/', 'country_code', 'json', 'geoip', ('Referer: https://ipapi.co/',), False),
 ('ipapi_is', 'ipapi.is', 'https://api.ipapi.is/?q={ip}', 'location.country_code', 'json', 'geoip', (), False),
 ('ipinfo', 'ipinfo.io', 'https://ipinfo.io/widget/demo/{ip}', 'data.country', 'json', 'geoip', (), False),
 ('ipquery', 'ipquery.io', 'https://api.ipquery.io/{ip}', 'location.country_code', 'json', 'geoip', (), False),
 ('ipwho', 'ipwho.is', 'https://ipwho.is/{ip}', 'country_code', 'json', 'geoip', (), False),
 ('ip2location', 'ip2location.io', 'https://api.ip2location.io/?ip={ip}', 'country_code', 'json', 'geoip', (), False),
 ('ipapi_demo', 'ip-api.com', 'https://demo.ip-api.com/json/{ip}?fields=status,countryCode,city', 'countryCode', 'json', 'geoip', ('Origin: https://ip-api.com',), True),
 ('ipregistry', 'ipregistry.co', 'https://api.ipregistry.co/{ip}?hostname=true&key=sb69ksjcajfs4c', 'location.country.code', 'json', 'geoip', ('Origin: https://ipregistry.co',), False),
 ('geoapify', 'geoapify.com', 'https://api.geoapify.com/v1/ipinfo?ip={ip}&apiKey=b8568cb9afc64fad861a69edbddb2658', 'country.iso_code', 'json', 'geoip', (), False),
 ('ifconfig_geo', 'ifconfig.co', 'https://ifconfig.co/country-iso?ip={ip}', '', 'plain', 'geoip', (), False),
 ('ipbase', 'ipbase.com', 'https://api.ipbase.com/v2/info?ip={ip}', 'data.location.country.alpha2', 'json', 'geoip', (), False),
 ('ripe', 'RIPE RIR', 'https://stat.ripe.net/data/rir-stats-country/data.json?resource={ip}', 'data.located_resources.0.location', 'json', 'registry', (), False),
 ('rdap', 'RDAP registry', 'https://rdap.org/ip/{ip}', 'country', 'json', 'registry', (), False),
]

def youtube_node_iata(node):
    if not node:
        return None
    for pat in (r'^([a-z]{3})[0-9]', r'^[a-z]+-([a-z]{3})[0-9]', r'^[a-z]{2}([a-z]{3})[a-z]-[a-z0-9]+$'):
        m = re.match(pat, node, re.I)
        if m:
            return m.group(1).upper()
    return None

def _maps_options_info(body):
    m = re.search(r'window\.APP_OPTIONS\s*=\s*(\[.+?\]);\s*window\.APP_INITIALIZATION_STATE\s*=', body, re.S)
    if m:
        arr = decode(m.group(1))
        if isinstance(arr, list) and len(arr) > 8 and isinstance(arr[8], list) and len(arr[8]) >= 2:
            code_raw = arr[8][1]
            name_raw = arr[8][2] if len(arr[8]) >= 3 else None
            if isinstance(code_raw, str) and country(code_raw):
                return country(code_raw), False
            if isinstance(name_raw, str) and country(name_raw):
                return country(name_raw), False
            if code_raw is None and isinstance(name_raw, str) and name_raw.strip().casefold() in ('global', 'weltweit', 'мир', 'world'):
                return None, True
    m2 = re.search(r'APP_OPTIONS\s*=\s*\[.{0,12000}?\["[a-zA-Z-]+",\s*(null|"[A-Za-z]{2}"),\s*"([^"]{2,60})"\]', body, re.S)
    if m2:
        code_tok, name_tok = m2.group(1), m2.group(2)
        if code_tok != 'null':
            cc = country(code_tok.strip('"'))
            if cc:
                return cc, False
        cc = country(name_tok)
        if cc:
            return cc, False
        if code_tok == 'null' and name_tok.strip().casefold() in ('global', 'weltweit', 'мир', 'world'):
            return None, True
    return None, False

def extract(p, body, headers, effective=None):
    val = city = node = iata = edge_country = None
    obj = decode(body)
    if p.parser == 'json':
        val = at(obj, p.path)
        if p.kind in ('geoip', 'registry') and isinstance(obj, dict) and (obj.get('success') is False or obj.get('error')):
            return None, None, None, None, None
        if p.service == 'ipapi_is':
            val = val or at(obj, 'location.country_code') or at(obj, 'country')
        if p.service == 'ipinfo':
            val = val or at(obj, 'country')
        if p.service == 'claude':
            val = val or at(obj, 'country') or at(obj, 'region.country')
        if p.service == 'rdap' and not val and isinstance(obj, dict):
            for ent in (obj.get('entities') or []):
                vc = ent.get('vcardArray') if isinstance(ent, dict) else None
                if isinstance(vc, list) and len(vc) > 1 and isinstance(vc[1], list):
                    for item in vc[1]:
                        if isinstance(item, list) and len(item) >= 4 and item[0] == 'adr':
                            lbl = item[1].get('label') if isinstance(item[1], dict) else None
                            if isinstance(lbl, str):
                                last_ln = lbl.strip().splitlines()[-1].strip()
                                if country(last_ln):
                                    val = last_ln
                                    break
                            if isinstance(item[3], list) and len(item[3]) >= 7 and country(item[3][6]):
                                val = item[3][6]
                                break
                if val:
                    break
        city = at(obj, 'city') or at(obj, 'location.city') or at(obj, 'data.city')
        if isinstance(city, dict):
            city = city.get('name') or at(city, 'names.en')
    elif p.parser == 'country_context':
        values = []
        for key in ('requestCountry', 'clientCountry', 'geoCountryCode', 'ipCountryCode', 'visitorCountry'):
            values += re.findall(r'"' + key + r'"\s*:\s*"([A-Z]{2,3})"', body)
        vals = {country(v) for v in values if country(v)}
        val = next(iter(vals)) if len(vals) == 1 else None
    elif p.parser == 'field':
        val = match(r'"' + re.escape(p.path) + r'"\s*:\s*"([^"]{1,80})"', body)
    elif p.parser == 'header':
        val = match(p.path, headers)
    elif p.parser == 'bilibili':
        cn_name = at(obj, 'data.country')
        if isinstance(cn_name, str):
            val = BILIBILI_CN_MAP.get(cn_name.strip()) or country(cn_name)
        if not val:
            cc = at(obj, 'data.country_code')
            if isinstance(cc, str) and cc.isdigit():
                cc = int(cc)
            val = BILIBILI_CALLING_CODES.get(cc)
    elif p.parser == 'response_region':
        values = []
        for path in REGION_JSON_PATHS:
            v = at(obj, path)
            if isinstance(v, dict):
                v = v.get('id') or v.get('code')
            values.append(v)
        for key in REGION_CONTEXT_FIELDS:
            values.extend(re.findall(r'"' + re.escape(key) + r'"\s*:\s*"([^"]{1,80})"', body))
        for key in REGION_HEADERS:
            values.extend(re.findall(r'(?im)^' + re.escape(key) + r':\s*([^\r\n]+)', headers))
        codes = {country(x) for x in values if country(x)}
        val = next(iter(codes)) if len(codes) == 1 else None
    elif p.parser == 'regex':
        val = match(p.path, body)
    elif p.parser == 'cookie':
        val = match(p.path, headers)
    elif p.parser == 'plain':
        val = body.strip()
    elif p.parser == 'maps_options':
        val, _ = _maps_options_info(body)
    elif p.parser == 'rpc':
        locations = set()
        for line in body.splitlines():
            if 'K4WWud' not in line:
                continue
            rows = decode(line)
            if not isinstance(rows, list):
                continue
            for row in rows:
                if isinstance(row, list) and len(row) > 2 and row[1] == 'K4WWud':
                    loc = at(decode(row[2]), '0.0')
                    if isinstance(loc, str):
                        bits = loc.rsplit(',', 1)
                        locations.add((country(bits[-1]), bits[0].strip() if len(bits) > 1 else None))
        locations = {x for x in locations if x[0]}
        if len(locations) == 1:
            val, city = next(iter(locations))
    elif p.parser in ('accounts', 'footer', 'terms', 'serp', 'play'):
        page = Page()
        page.feed(body)
        txt = ' '.join(' '.join(page.text).split())
        if p.parser == 'accounts':
            vals = {country(v) for v in page.regions if country(v)}
            val = next(iter(vals)) if len(vals) == 1 else None
        elif p.parser == 'footer':
            val = ' '.join(' '.join(page.footer).split())
            if not country(val):
                m_ci = re.search(
                    r'role=["\']contentinfo["\'][^>]*>(?:\s*<style\b[^>]*>.*?</style>)*\s*<div(?![^>]*\bjscontroller=)[^>]*>\s*([^<>]{2,80}?)\s*</div>',
                    body, re.I | re.S,
                )
                if m_ci and country(m_ci.group(1)):
                    val = m_ci.group(1)
            if not country(val):
                val = match(r'<(?:div|span)[^>]*class=["\'][^"\']*\b(?:O3yKUb|uU7dJb)\b[^"\']*["\'][^>]*>\s*([^<>]+)', body)
            if not country(val):
                utm_cc = match(r'utm_source=google-([A-Za-z]{2})\b', body)
                if utm_cc and utm_cc.upper() != 'ZZ':
                    val = utm_cc.upper()
        elif p.parser == 'terms':
            candidates = set()
            for near in re.split(r'Country version:\s*', txt, flags=re.I)[1:]:
                direct = country(near.strip())
                if direct:
                    candidates.add(direct)
                    continue
                names = [token for token in COUNTRIES if len(token) > 3 and
                         (near.casefold() == token or near.casefold().startswith(token + ' '))]
                if names:
                    candidates.add(COUNTRIES[max(names, key=len)])
                else:
                    first = near.split(' ', 1)[0].strip()
                    if country(first):
                        candidates.add(country(first))
            val = next(iter(candidates)) if len(candidates) == 1 else None
        elif p.parser == 'serp':
            loc = match(r'>([^<>]{2,100})</[^>]+>(?:\s*[-·•|]\s*|\s*<[^>]+>\s*){0,4}From your (?:internet|IP) address', body)
            if not loc:
                parts = [' '.join(x.split()) for x in page.text if x.strip()]
                for i, x in enumerate(parts):
                    if 'from your internet address' in x.casefold() or 'from your ip address' in x.casefold():
                        for back in range(1, min(4, i + 1)):
                            cand = parts[i - back].strip(' -·•|')
                            if not cand:
                                continue
                            if country(cand.rsplit(',', 1)[-1]):
                                loc = cand
                                break
                        if loc:
                            break
            if loc:
                bits = loc.rsplit(',', 1)
                val = bits[-1]
                city = bits[0].strip() if len(bits) > 1 else None
        elif p.parser == 'play':
            val = match(r'<div class="yVZQTb">([^<(]+)', body)
    elif p.parser == 'xml_client_country':
        import xml.etree.ElementTree as ET
        try:
            root = ET.fromstring(body)
            client = root.find('.//client')
            if client is not None:
                val = client.get('country')
        except ET.ParseError:
            pass
    elif p.parser == 'market_redirect':
        dest = urlsplit(effective or '')
        origin = urlsplit(p.url)
        if dest.hostname == origin.hostname and dest.path != origin.path:
            m = re.match(p.path, dest.path, re.I)
            if m:
                val = m.group(2) if p.service == 'disney' else m.group(1)
    elif p.parser == 'news_redirect':
        dest = urlsplit(effective or '')
        if dest.hostname == 'news.google.com':
            gls = parse_qs(dest.query).get('gl') or []
            if gls and len(gls[0]) == 2:
                val = gls[0]
    elif p.parser == 'bing_redirect':
        if urlsplit(effective or '').hostname == 'cn.bing.com':
            val = 'CN'
    elif p.parser == 'trace_country':
        if urlsplit(effective or p.url).hostname == urlsplit(p.url).hostname:
            ip = match(r'(?m)^ip=([^\r\n]+)\r?$', body)
            pop = match(r'(?m)^colo=([A-Z]{3})\r?$', body)
            try:
                ipaddress.ip_address(ip)
                if pop:
                    val = match(r'(?m)^loc=([A-Z]{2})\r?$', body)
            except (TypeError, ValueError):
                pass
    elif p.parser == 'redirect_country':
        dest = urlsplit(effective or '')
        if dest.hostname in ('www.paramountplus.com', 'paramountplus.com'):
            prefix = dest.path.strip('/').split('/')[0]
            val = prefix if len(prefix) == 2 else None
    elif p.parser == 'cdn_node':
        node = match(r'=>\s*([a-z0-9._-]+)', body)
        iata = youtube_node_iata(node)
        edge_country = IATA_COUNTRIES.get(iata) if iata else None
    elif p.parser == 'trace_cdn':
        node = match(r'(?m)^colo=([A-Z]{3})$', body)
        iata = node
        edge_country = IATA_COUNTRIES.get(iata) if iata else None
    elif p.parser == 'cf_meta_cdn':
        iata = at(obj, 'colo.iata')
        node = iata
        edge_country = country(at(obj, 'colo.cca2')) or (IATA_COUNTRIES.get(iata) if iata else None)
    elif p.parser == 'netflix_cdn':
        t_url = at(obj, 'targets.0.url') or ''
        m = re.match(r'^https://ipv[46]-([a-z0-9]+-([a-z]{3})[0-9]+[a-z0-9-]*)\.', t_url, re.I)
        if m:
            node = m.group(1)
            iata = m.group(2).upper()
        edge_country = country(at(obj, 'targets.0.location.country')) or (IATA_COUNTRIES.get(iata) if iata else None)
    resolved = country(val)
    return resolved, city if isinstance(city, str) and resolved else None, node, iata, edge_country

CHALLENGE = ('cf_chl_opt', 'cf-browser-verification', '<title>just a moment', 'unusual traffic from your computer network', 'id="captcha-form"', 'executechallenge()', '/__rd_verify_')
BLOCK = (
    'unsupported_country_region_territory', 'country, region, or territory not supported',
    'not available in your country', 'not available in your region', 'not offered in your country',
    'not available in your area', 'forbidden location', 'user location is not supported',
    'location is not supported', 'request not allowed',
)
AUTH_REQUIRED_403 = (
    'permission denied on the service', 'unregistered callers',
    'not authenticated', 'missing authentication', 'invalid api key',
)

def classify(p, family, code, body, headers, error=None, ms=None, effective=None, proxy=False, transport='native'):
    r = dict(
        service=p.service, label=p.label, method=p.method, kind=p.kind, source=p.url,
        http_method='POST' if p.data else 'GET', country=None, city=None, node=None, iata=None,
        edge_country=None, ip_version=family, family='IPv' + str(family), http_status=code,
        latency_ms=ms, status='unknown', error=error, parser_version='7', effective_url=effective,
        family_verified=not proxy, transport_family=family,
        signal_scope=(
            'service_edge_client_location' if p.kind == 'service_edge_geo'
            else 'storefront_redirect_market' if p.kind == 'storefront_region'
            else 'edge' if p.kind == 'cdn'
            else ('explicit_ip_database' if p.method == 'explicit_ip' else 'provider_observed_location') if p.kind == 'geoip'
            else 'registration' if p.kind == 'registry'
            else 'observed_exit' if p.kind == 'egress'
            else 'http_only' if p.kind == 'availability'
            else 'service_signaled_region'
        ),
        transport=transport, checked_at_utc=dt.datetime.now(dt.timezone.utc).isoformat(),
    )
    if effective:
        u = urlsplit(effective)
        r['effective_url'] = urlunsplit((u.scheme, u.netloc, u.path, '', ''))
    obj = decode(body)
    observed = at(obj, 'ip') or at(obj, 'query') or at(obj, 'client.ip') or at(obj, 'location.ip') or at(obj, 'data.ip')
    if p.service.startswith('cloudflare_') or p.kind == 'service_edge_geo':
        observed = match(r'(?m)^ip=([^\r\n]+)\r?$', body) or observed
    try:
        r['observed_ip'] = str(ipaddress.ip_address(observed))
    except (ValueError, TypeError):
        r['observed_ip'] = None
    if p.method == 'explicit_ip':
        r['queried_ip'] = None
        for part in re.split(r'[/=?&]', p.url):
            try:
                r['queried_ip'] = str(ipaddress.ip_address(part))
                break
            except ValueError:
                pass
        if r['observed_ip'] and r['queried_ip'] and r['observed_ip'] != r['queried_ip']:
            r['error'] = 'provider_ip_mismatch'
            return r
    lower = body.lower()
    lower_hdrs = (headers or '').lower()
    if error:
        return r
    if (
        any(x in lower for x in CHALLENGE)
        or (effective and urlsplit(effective).path.startswith('/sorry/'))
        or ('x-amzn-waf-action:' in lower_hdrs and ('challenge' in lower_hdrs or 'captcha' in lower_hdrs))
    ):
        if p.parser == 'google_search_access':
            r.update(status='ip_blocked', error='challenge')
        else:
            r['error'] = 'challenge'
        return r
    if effective and urlsplit(effective).hostname in ('consent.google.com', 'consent.youtube.com'):
        r['error'] = 'consent_required'
        return r
    if p.kind == 'egress':
        if code == 200 and r['observed_ip']:
            observed_family = ipaddress.ip_address(r['observed_ip']).version
            r.update(status='ip_observed', error=None, family_verified=observed_family == family)
        else:
            r['error'] = 'observed_ip_unavailable'
        return r
    if code == 200 and isinstance(obj, dict) and obj.get('success') is not False and not obj.get('error'):
        traits = {}
        if p.service == 'ipapi_is':
            traits = {name: obj[key] for name, key in (
                ('hosting', 'is_datacenter'), ('vpn', 'is_vpn'), ('proxy', 'is_proxy'),
                ('tor', 'is_tor'), ('abuser', 'is_abuser'), ('mobile', 'is_mobile'))
                if type(obj.get(key)) is bool}
        elif p.service == 'ipquery':
            traits = {name: at(obj, 'risk.' + key) for name, key in (
                ('hosting', 'is_datacenter'), ('vpn', 'is_vpn'), ('proxy', 'is_proxy'),
                ('tor', 'is_tor'), ('abuser', 'is_abuser'))
                if type(at(obj, 'risk.' + key)) is bool}
        if traits:
            r['ip_traits'] = traits
    if p.kind == 'ip_reputation':
        if code != 200 or not isinstance(obj, dict) or obj.get('success') is False or obj.get('error'):
            r['error'] = 'http_' + str(code) if code != 200 else 'reputation_unavailable'
            return r
        if p.service == 'netcoffee':
            score = at(obj, 'trust_score')
            if score is None:
                score = at(obj, 'trustScore')
        elif p.service == 'ipnet':
            score = at(obj, 'score')
        else:
            score = at(obj, 'risk.risk_score')
        if type(score) not in (int, float) or not 0 <= score <= 100:
            r['error'] = 'reputation_score_unavailable'
            return r
        flags_src = at(obj, 'risk' if p.service == 'ipquery' else 'flags')
        flags = {k: v for k, v in flags_src.items() if type(v) is bool} if isinstance(flags_src, dict) else {}
        if p.service == 'netcoffee' and not flags:
            flags = {k: obj[k] for k in ('is_datacenter', 'is_vpn', 'is_proxy', 'is_tor', 'is_abuser') if type(obj.get(k)) is bool}
        rep_type = at(obj, 'type') or at(obj, 'company_type') or at(obj, 'asn_kind')
        r.update(
            status='reputation_observed', error=None, reputation_score=score,
            score_direction='higher_risk' if p.service == 'ipquery' else 'higher_trust',
            trust_score=100 - score if p.service == 'ipquery' else score,
            reputation_complete=at(obj, 'data_complete') if p.service == 'ipnet' else None,
            reputation_flags=flags,
            reputation_scenarios={k: v.get('verdict') for k, v in (at(obj, 'scenarios') or {}).items() if isinstance(v, dict) and isinstance(v.get('verdict'), str)} if isinstance(at(obj, 'scenarios'), dict) else {},
            reputation_type=rep_type if isinstance(rep_type, str) else None,
            signal_scope='third_party_ip_reputation', country=None,
        )
        return r
    if p.kind == 'availability':
        dest = urlsplit(effective or '')
        path = dest.path.casefold()
        if p.parser == 'yt_premium':
            if code == 200:
                if 'premiumPurchaseButtonRenderer' in body:
                    r.update(status='http_reachable', feature_verified=True, error=None)
                else:
                    r.update(status='region_rejected', error='explicit_region_message')
            else:
                r['error'] = 'http_' + str(code)
            return r
        if p.parser == 'yt_noads':
            if code == 200 and 'ytInitialPlayerResponse' in body:
                if 'SLOT_TYPE_PLAYER_BYTES' in body:
                    r.update(status='region_rejected', error='video_ads')
                else:
                    r.update(status='http_reachable', feature_verified=True, error=None)
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'spotify_access':
            st = at(obj, 'status')
            launched = at(obj, 'is_country_launched')
            if st in (120, 320, '120', '320') or launched is False:
                r.update(status='region_rejected', error='explicit_region_message')
            elif launched is True:
                r.update(status='http_reachable', feature_verified=True, error=None)
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'disney_access':
            supported = at(obj, 'extensions.sdk.session.inSupportedLocation')
            err_msg = str(at(obj, 'errors.0.message') or '').lower()
            if supported is True:
                r.update(status='http_reachable', feature_verified=True, error=None)
            elif supported is False or 'forbidden location' in err_msg:
                r.update(status='region_rejected', error='explicit_region_message')
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'google_search_access':
            if code == 429 or '/sorry/' in path:
                r.update(status='ip_blocked', error='challenge')
            elif code == 200 and 'enablejs' in lower:
                r.update(status='http_reachable', feature_verified=True, error=None)
            elif code and 200 <= code < 300:
                r.update(status='http_reachable', error='account_or_playback_not_verified')
            else:
                r['error'] = 'http_' + str(code)
            return r
        if p.service == 'notebooklm' and 'unsupported' in parse_qs(dest.query).get('location', []):
            r.update(status='region_rejected', error='restriction_redirect')
            return r
        if p.service in ('notebooklm', 'aistudio') and dest.hostname == 'accounts.google.com':
            r.update(status='auth_required', error='sign_in_required')
            return r
        if any(x in path for x in ('/servicerestricted', '/unavailable', '/geo-blocked', '/region-restricted', '/unsupported-country', '/unsupported_country')):
            r.update(status='region_rejected', error='restriction_redirect')
            return r
        if any(x in lower for x in BLOCK):
            r.update(status='region_rejected', error='explicit_region_message')
        elif code == 401 or (code in (400, 403) and p.service.endswith(('_api', '_cn')) and any(x in lower for x in AUTH_REQUIRED_403 + ('missing required authorization header', 'missing authorization'))):
            r.update(status='auth_required', error='credentials_not_supplied')
        elif code == 403 and (p.service == 'reddit_guest' or p.service.endswith(('_api', '_cn'))):
            r.update(status='ip_blocked', error='http_403_ip_blocked')
        elif code and 200 <= code < 300:
            r.update(status='http_reachable', error='account_or_playback_not_verified')
        else:
            r['error'] = 'http_' + str(code)
        return r
    if code == 402 and p.service == 'maxmind':
        r['error'] = 'daily_limit'
        return r
    if code == 400 and p.service == 'catchplay':
        cp_cc = country(match(r'The location ([A-Z]{2}) is not allowed', body))
        if cp_cc:
            r.update(country=cp_cc, status='marker_observed', error='region_rejected_location')
            return r
    if code == 403 and (
        p.service == 'reddit'
        or (p.service == 'abema' and 'anonymous_ip' in lower)
        or (p.service == 'sonyliv' and 'epdblocked' in lower)
        or (p.service == 'rakuten' and 'forbidden_vpn' in lower)
    ):
        r['error'] = 'ip_blocked'
        return r
    if code in (401, 403, 429) or not code or not (200 <= code < 300 or (p.service == 'reddit' and code == 404) or (not p.follow and p.parser == 'cookie' and 300 <= code < 400)):
        r['error'] = 'http_' + str(code)
        return r
    if p.parser in ('response_region', 'country_context') and effective:
        original = urlsplit(p.url).hostname or ''
        final = urlsplit(effective).hostname or ''
        if re.sub(r'^www\.', '', original) != re.sub(r'^www\.', '', final):
            r['error'] = 'cross_origin_redirect'
            return r
    try:
        c, city, node, iata, edge_country = extract(p, body, headers, effective)
    except (ValueError, TypeError, AttributeError, IndexError):
        c = city = node = iata = edge_country = None
    if p.kind == 'service_edge_geo' and r['observed_ip']:
        r['family_verified'] = ipaddress.ip_address(r['observed_ip']).version == family
        if not proxy and not r['family_verified']:
            r['error'] = 'observed_family_mismatch'
            return r
    if c or node or edge_country:
        r.update(
            country=None if p.kind == 'cdn' else c,
            city=city, node=node, iata=iata, edge_country=edge_country,
            status='marker_observed', error=None,
        )
        if p.service == 'gemini' and p.method == 'html_alpha3':
            raw_m = match(p.path, body)
            if raw_m:
                r['raw_marker'] = raw_m.upper()
    else:
        if p.service.startswith('google') and (
            'value="ZZ"' in body or "value='ZZ'" in body
            or 'Unknown Region' in body
            or (p.parser == 'footer' and bool(re.search(r'utm_source=google-ZZ\b', body, re.I)))
            or (p.parser == 'maps_options' and _maps_options_info(body)[1])
        ):
            r['unrecognized_region'] = 'ZZ'
            r['error'] = 'google_unknown_region_zz'
        elif p.service == 'gemini' and p.method == 'rpc_location' and 'K4WWud' in body and '"[[]]"' in body:
            r['error'] = 'google_empty_location'
        elif p.service == 'google_search' and p.method == 'serp_ip_location' and ('enablejs' in lower or 'sg_trbl' in lower):
            r['error'] = 'js_required'
        else:
            r['error'] = 'marker_unavailable'
    return r

class NativeHTTP:
    """libcurl easy API. Each request starts with a fresh handle, no cookie jar."""
    def __init__(self, ca_file=None):
        self.ca_file = ca_file
        lib = ctypes.util.find_library('curl')
        if not lib:
            raise RuntimeError('libcurl unavailable')
        self.lib = C.CDLL(lib)
        self.lib.curl_global_init.argtypes = [C.c_long]
        if self.lib.curl_global_init(3):
            raise RuntimeError('libcurl initialization failed')
        self.lib.curl_easy_init.restype = C.c_void_p
        self.lib.curl_easy_setopt.argtypes = [C.c_void_p, C.c_int]
        self.lib.curl_easy_getinfo.argtypes = [C.c_void_p, C.c_int]
        self.lib.curl_easy_perform.argtypes = [C.c_void_p]
        self.lib.curl_easy_cleanup.argtypes = [C.c_void_p]
        self.lib.curl_slist_append.argtypes = [C.c_void_p, C.c_char_p]
        self.lib.curl_slist_append.restype = C.c_void_p
        self.lib.curl_slist_free_all.argtypes = [C.c_void_p]
        self.lib.curl_easy_strerror.argtypes = [C.c_int]
        self.lib.curl_easy_strerror.restype = C.c_char_p

    def request(self, p, family, bind, proxy, timeout):
        start = time.monotonic()
        lib = self.lib
        handle = lib.curl_easy_init()
        if not handle:
            return None, '', '', 'init_failed', 0, None
        body = bytearray()
        headers = bytearray()
        slist = None
        keepalive = []
        CALLBACK = C.CFUNCTYPE(C.c_size_t, C.c_void_p, C.c_size_t, C.c_size_t, C.c_void_p)
        @CALLBACK
        def on_body(ptr, size, n, _):
            count = size * n
            if len(body) + count > 12_000_000:
                return 0
            body.extend(C.string_at(ptr, count))
            return count
        @CALLBACK
        def on_header(ptr, size, n, _):
            count = size * n
            data = C.string_at(ptr, count)
            if data.startswith(b'HTTP/'):
                headers.clear()
                body.clear()
            if len(headers) + count > 100_000:
                return 0
            headers.extend(data)
            return count
        def opt(key, value):
            if isinstance(value, str):
                value = C.c_char_p(value.encode())
                keepalive.append(value)
            if isinstance(value, int):
                value = C.c_long(value)
            if lib.curl_easy_setopt(handle, key, value):
                raise RuntimeError('libcurl_setopt_' + str(key))
        try:
            for k, v in [
                (10002, p.url), (10004, proxy or ''), (10177, ''), (113, 1 if family == 4 else 2),
                (99, 1), (155, timeout * 1000), (156, min(7, timeout) * 1000), (52, int(p.follow)), (68, 8),
                (181, 2), (182, 2), (10018, 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'),
                (10102, ''), (20011, on_body), (20079, on_header),
            ]:
                opt(k, v)
            if self.ca_file:
                opt(10065, self.ca_file)
            if bind:
                opt(10062, bind)
            has_lang = any(h.lower().startswith('accept-language:') for h in p.headers)
            hdrs = p.headers if has_lang else ('Accept-Language: en-US', *p.headers)
            for h in hdrs:
                new = lib.curl_slist_append(slist, h.encode())
                if not new:
                    raise RuntimeError('header_allocation_failed')
                slist = new
            opt(10023, C.c_void_p(slist))
            if p.data:
                opt(10015, p.data)
                opt(60, len(p.data.encode()))
            rc = lib.curl_easy_perform(handle)
            code = C.c_long()
            url = C.c_char_p()
            lib.curl_easy_getinfo(handle, 0x200002, C.byref(code))
            lib.curl_easy_getinfo(handle, 0x100001, C.byref(url))
            error = lib.curl_easy_strerror(rc).decode(errors='replace') if rc else None
            return code.value or None, body.decode(errors='replace'), headers.decode(errors='replace'), error, round((time.monotonic() - start) * 1000), url.value.decode(errors='replace') if url.value else None
        except RuntimeError as e:
            return None, '', '', str(e), round((time.monotonic() - start) * 1000), None
        finally:
            lib.curl_easy_cleanup(handle)
            if slist:
                lib.curl_slist_free_all(slist)

def _extract_cookies(headers):
    pairs = {}
    for m in re.finditer(r'(?im)^set-cookie:\s*([^=;\r\n]+)=([^;\r\n]*)', headers):
        pairs[m.group(1).strip()] = m.group(2).strip()
    return pairs

def _yt_noads_request(p, family, http, bind, proxy, timeout, yt_lang):
    base_cookies = {'SOCS': 'CAI', 'PREF': 'hl=' + yt_lang}
    hdrs = ('Accept-Language: ' + yt_lang, 'Cookie: ' + '; '.join(f'{k}={v}' for k, v in base_cookies.items()))
    args = http.request(replace(p, headers=hdrs), family, bind, proxy, timeout)
    if args[3] or args[0] != 200:
        return args
    jar = dict(base_cookies)
    jar.update(_extract_cookies(args[2]))
    for _ in range(2):
        hdrs = ('Accept-Language: ' + yt_lang, 'Cookie: ' + '; '.join(f'{k}={v}' for k, v in jar.items()))
        args = http.request(replace(p, headers=hdrs), family, bind, proxy, timeout)
        if args[3] or args[0] != 200:
            return args
        jar.update(_extract_cookies(args[2]))
        if 'ytInitialPlayerResponse' in args[1] and 'SLOT_TYPE_PLAYER_BYTES' in args[1]:
            return args
    return args

def execute(p, family, http, bind='', proxy='', timeout=8, fixture=None, allow_db_v4=False, force_v4=False, cache=None, cache_lock=None, yt_lang='ru'):
    transport_family = family
    if fixture is not None:
        data = fixture.get(p.service + '/' + p.method + '/' + str(family), fixture.get(p.service + '/' + p.method, {}))
        args = (data.get('code'), data.get('body', ''), data.get('headers', ''), data.get('error', 'fixture_missing' if not data else None), 0, data.get('effective_url', p.url))
    elif http is None:
        args = (None, '', '', 'libcurl_unavailable', None, None)
    elif p.parser == 'yt_noads':
        args = _yt_noads_request(p, family, http, bind, proxy, timeout, yt_lang)
    else:
        req_family = 4 if (force_v4 and family == 6 and not proxy and (not bind or allow_db_v4)) else family
        req_bind = '' if req_family != family else bind
        key = (req_family, req_bind, proxy, p.url, p.data, p.headers, p.follow)
        cached = None
        if cache is not None and cache_lock is not None:
            with cache_lock:
                cached = cache.get(key)
        if cached is not None:
            args = cached
            transport_family = req_family
        else:
            args = http.request(p, req_family, req_bind, proxy, timeout)
            transport_family = req_family
            if p.method == 'explicit_ip' and req_family == 6 and (not bind or allow_db_v4) and not proxy and args[3]:
                args = http.request(p, 4, '', '', timeout)
                transport_family = 4
            if cache is not None and cache_lock is not None:
                with cache_lock:
                    cache[key] = args
    opts = dict(proxy=bool(proxy), transport='fixture' if fixture is not None else 'native')
    primary = classify(p, family, *args, **opts)
    primary['transport_family'] = transport_family
    if transport_family != family:
        primary['family_verified'] = False
    if p.kind == 'availability':
        regional = replace(p, kind='service_region', method=p.method + '_region', parser='response_region')
        return [primary, classify(regional, family, *args, **opts)]
    return [primary]

_WORD_STOP = {'the', 'of', 'and', 'republic', 'island', 'islands', 'saint', 'st'}

def _region_words(name):
    return frozenset(w for w in re.findall(r'[a-z]+', name.casefold()) if w and w not in _WORD_STOP)

def _country_word_sets(code):
    sets = []
    for row in ISO_DATA:
        if row[0] == code:
            for item in row[2:]:
                w = _region_words(item)
                if w:
                    sets.append(w)
    extra = {'CD': ['Democratic Republic of the Congo'], 'MO': ['Macau'], 'US': ['United States'], 'GB': ['United Kingdom'], 'KR': ['South Korea'], 'VN': ['Vietnam'], 'TR': ['Turkey'], 'CZ': ['Czechia', 'Czech Republic'], 'TW': ['Taiwan']}.get(code, [])
    for item in extra:
        sets.append(_region_words(item))
    return sets

def _check_gemini_official_lists(http, family, bind, proxy, timeout, country_code):
    out = []
    if not country_code or http is None:
        return out
    target_sets = _country_word_sets(country_code)
    for svc, label, url, is_md in (
        ('gemini_web_support', 'Gemini Web', 'https://support.google.com/gemini/answer/13575153?hl=en', False),
        ('gemini_api_support', 'Gemini API', 'https://aistudio.google.com/docs/available-regions.md', True),
    ):
        probe = P(svc, label, 'official_regions', url, 'http', 'availability', 1)
        code, body, _, err, ms, eff = http.request(probe, family, bind, proxy, timeout)
        r = classify(probe, family, code, '', '', error=err, ms=ms, effective=eff, proxy=bool(proxy), transport='native')
        if not err and code == 200:
            if is_md:
                names = [ln[2:].strip() for ln in body.splitlines() if ln.startswith('* ')]
            else:
                part = body.split('Supported countries', 1)[1] if 'Supported countries' in body else ''
                names = [re.sub(r'&[a-z]+;', ' ', x).strip() for x in re.findall(r'<li>([^<]+)</li>', part)]
            if names:
                listed = {_region_words(n) for n in names if n}
                if any(ts in listed for ts in target_sets):
                    r.update(status='http_reachable', feature_verified=True, error=None)
                else:
                    r.update(status='region_rejected', error='not_in_official_regions')
            else:
                r['error'] = 'region_list_unavailable'
        r['source_bind'] = bind or None
        out.append(r)
    return out

def _fetch_maxmind_token(http, family, bind, proxy, timeout):
    if http is None:
        return None, 'libcurl_unavailable'
    p1 = P('maxmind', 'MaxMind', 'demo_page', 'https://www.maxmind.com/en/geoip-web-services-demo', 'http', 'geoip', 2)
    c1, b1, h1, e1, _, _ = http.request(p1, family, bind, proxy, timeout)
    if e1 or c1 != 200:
        return None, e1 or ('http_' + str(c1))
    m = re.search(r'value="([0-9a-f]+)"\s+name="csrf_token"|name="csrf_token"\s+value="([0-9a-f]+)"', b1)
    cookies = '; '.join(f'{k}={v}' for k, v in _extract_cookies(h1).items())
    if not m or not cookies:
        return None, 'no_demo_token'
    csrf = m.group(1) or m.group(2)
    p2 = P('maxmind', 'MaxMind', 'demo_token', 'https://www.maxmind.com/en/geoip2/demo/token', 'http', 'geoip', 2,
           data=' ', headers=('Cookie: ' + cookies, 'X-CSRF-Token: ' + csrf))
    c2, b2, _, e2, _, _ = http.request(p2, family, bind, proxy, timeout)
    if e2 or c2 not in (200, 201):
        return None, e2 or ('http_' + str(c2))
    tok = at(decode(b2), 'token')
    return (tok, None) if tok else (None, 'no_demo_token')

def _check_google_maps_geolocation(http, family, bind, proxy, timeout, api_key):
    if not api_key or http is None:
        return []
    base_url = 'https://www.googleapis.com/geolocation/v1/geolocate'
    p1 = P('google_maps', 'Google Maps', 'geolocation_api', f'{base_url}?key={api_key}',
           'json', 'service_region', 2, data='{"considerIp":true}', headers=('Content-Type: application/json',))
    c1, b1, _, e1, ms1, _ = http.request(p1, family, bind, proxy, timeout)
    r = classify(replace(p1, url=base_url), family, c1, '', '', error=e1, ms=ms1, effective=None, proxy=bool(proxy), transport='native')
    r['source'] = base_url
    r['effective_url'] = None
    r['source_bind'] = bind or None
    if e1 or c1 != 200:
        if not e1:
            r['error'] = 'http_' + str(c1)
        return [r]
    obj = decode(b1)
    lat = at(obj, 'location.lat')
    lng = at(obj, 'location.lng')
    acc = at(obj, 'accuracy')
    if isinstance(acc, (int, float)):
        r['accuracy_m'] = round(acc)
    if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
        r['error'] = 'coordinates_unavailable'
        return [r]
    p2 = P('google_maps', 'Google Maps', 'reverse_geocode',
           f'https://maps.googleapis.com/maps/api/geocode/json?latlng={lat},{lng}&language=en&key={api_key}',
           'json', 'service_region', 2)
    c2, b2, _, e2, _, _ = http.request(p2, family, bind, proxy, timeout)
    if not e2 and c2 == 200:
        g = decode(b2)
        cc = city = None
        for res in (at(g, 'results') or []):
            for comp in (res.get('address_components') or []):
                types = comp.get('types') or []
                if 'country' in types and not cc:
                    cc = country(comp.get('short_name')) or country(comp.get('long_name'))
                if ('locality' in types or 'administrative_area_level_1' in types) and not city:
                    city = comp.get('long_name')
            if cc and city:
                break
        if cc:
            r.update(country=cc, city=city, status='marker_observed', error=None)
            return [r]
    r['error'] = 'geocode_unavailable'
    return [r]

AI_GROUP_SERVICES = frozenset((
    'chatgpt', 'claude', 'sora', 'gemini', 'aistudio', 'notebooklm', 'grok', 'mistral',
    'copilot', 'qwen', 'perplexity', 'deepseek', 'cursor', 'windsurf', 'midjourney',
    'elevenlabs', 'suno', 'runway', 'manus', 'v0', 'lovable', 'character_ai',
    'huggingface', 'poe', 'meta_ai', 'kimi', 'glm', 'minimax', 'doubao',
))

def run(level, families, bind, proxy, timeout, addresses, emit, progress=None, fixture=None, bind6='', yt_lang='ru', groups=None, services=None, google_maps_key=''):
    if progress is None:
        progress = lambda done, total: None
    selected = [(p, f) for p in CATALOG if p.level <= level for f in families]
    if groups or services:
        gset = set(groups or ())
        sset = set(services or ())
        def keep(p):
            if p.kind == 'egress':
                return True
            if sset and p.service in sset:
                return True
            if not gset:
                return False
            if 'all' in gset:
                return True
            if 'cdn' in gset and p.kind == 'cdn':
                return True
            if 'geoip' in gset and p.kind in ('geoip', 'registry'):
                return True
            if 'ai' in gset and (p.service in AI_GROUP_SERVICES or p.service.endswith(('_api', '_cn'))):
                return True
            if 'availability' in gset and p.kind == 'availability':
                return True
            if 'platforms' in gset and p.kind in ('service_region', 'storefront_region', 'service_edge_geo'):
                return True
            return False
        selected = [(p, f) for p, f in selected if keep(p)]

    egress = [(p, f) for p, f in selected if p.kind == 'egress']
    remaining = [(p, f) for p, f in selected if p.kind != 'egress' and p.method != 'host_edge_trace']
    fallbacks = [(p, f) for p, f in selected if p.method == 'host_edge_trace']
    try:
        http = NativeHTTP() if fixture is None else None
    except (OSError, RuntimeError):
        http = None

    req_cache = {}
    req_lock = threading.Lock()
    force_v4_map = {}

    def safe_execute(p, f):
        try:
            chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
            if f == 6 and p.service == 'ipinfo_exit':
                p = replace(p, url='https://v6.ipinfo.io/json')
            if f == 6 and p.service == 'ipinfo' and p.method == 'explicit_ip':
                p = replace(p, url=p.url.replace('https://ipinfo.io/', 'https://v6.ipinfo.io/'))
            records = execute(
                p, f, http, chosen_bind, proxy, timeout, fixture,
                allow_db_v4=bool(bind6 and not bind),
                force_v4=force_v4_map.get((p.service, p.method), False),
                cache=req_cache, cache_lock=req_lock, yt_lang=yt_lang,
            )
            for r in records:
                r['source_bind'] = chosen_bind or None if r['transport_family'] == f else None
                if r['transport_family'] != f:
                    r['requested_source_bind'] = chosen_bind or None
            return records
        except Exception:
            records = execute(p, f, None, bind, proxy, timeout, fixture={})
            for r in records:
                r.update(error='probe_internal_error', transport='native' if fixture is None else 'fixture')
            return records

    with ThreadPoolExecutor(max_workers=12) as pool:
        initial = list(pool.map(lambda job: safe_execute(*job), egress))
        active_families = {r['ip_version'] for group in initial for r in group if r['status'] == 'ip_observed'}
        if not active_families:
            active_families = {f for f in families if addresses.get(f)}

        allow_geo = not groups or 'all' in groups or 'geoip' in groups
        maxmind_token = None
        if level >= 2 and not proxy and allow_geo:
            if fixture is None and active_families:
                first_fam = 4 if 4 in active_families else next(iter(active_families))
                first_bind = bind or (bind6 if first_fam == 6 else '')
                maxmind_token, _ = _fetch_maxmind_token(http, first_fam, first_bind, proxy, timeout)
            for f in families:
                candidates = [addresses.get(f, '')] + [r['observed_ip'] for group in initial for r in group
                    if r['ip_version'] == f and r['status'] == 'ip_observed' and r['family_verified']]
                valid = []
                for candidate in candidates:
                    try:
                        addr = ipaddress.ip_address(candidate)
                    except (ValueError, TypeError):
                        continue
                    if addr.version == f and addr not in valid:
                        valid.append(addr)
                for addr in valid[:2]:
                    for s, l, u, path, parser, kind, hdrs, fv4 in GEO:
                        label = l + (' · ' + str(addr) if len(valid) > 1 else '')
                        p = P(s, label, 'explicit_ip', u.format(ip=addr), parser, kind, path=path, headers=hdrs)
                        if fv4:
                            force_v4_map[(s, 'explicit_ip')] = True
                        remaining.append((p, f))
                    if maxmind_token:
                        label = 'MaxMind' + (' · ' + str(addr) if len(valid) > 1 else '')
                        p = P('maxmind', label, 'explicit_ip', f'https://geoip.maxmind.com/geoip/v2.1/city/{addr}?demo=1',
                              'json', 'geoip', path='country.iso_code', headers=('Authorization: Bearer ' + maxmind_token,))
                        remaining.append((p, f))

        total = len(egress) + len(remaining) + len(fallbacks)
        progress(len(egress), total)
        results = [None] * len(remaining)
        pending = {pool.submit(safe_execute, p, f): i for i, (p, f) in enumerate(remaining)}
        for done, job in enumerate(as_completed(pending), len(egress) + 1):
            results[pending[job]] = job.result()
            progress(done, total)

        own = {(r['service'], r['ip_version']) for group in results for r in group
               if r['kind'] == 'service_region' and r['country']}
        responding = {(r['service'], r['ip_version']) for group in results for r in group
                      if r['http_status']}
        edge_pending = {}
        edge_results = [None] * len(fallbacks)
        completed = len(egress) + len(remaining)
        for i, (p, f) in enumerate(fallbacks):
            if (p.service, f) in own or (p.service, f) not in responding:
                why = 'own_region_observed' if (p.service, f) in own else 'service_no_http_response'
                edge_results[i] = [classify(p, f, None, '', '', error=why, proxy=bool(proxy), transport='fixture' if fixture is not None else 'native')]
                edge_results[i][0]['source_bind'] = bind or (bind6 if f == 6 and not proxy else None)
                completed += 1
                continue
            edge_pending[pool.submit(safe_execute, p, f)] = i
        progress(completed, total)
        for done, job in enumerate(as_completed(edge_pending), completed + 1):
            edge_results[edge_pending[job]] = job.result()
            progress(done, total)

        extra_records = []
        if fixture is None and http is not None and (not groups or 'all' in groups or 'ai' in groups):
            for f in sorted(active_families):
                g_country = next((r['country'] for group in results for r in group
                                  if r['ip_version'] == f and r['service'] in ('google', 'gemini', 'youtube') and r['kind'] == 'service_region' and r['country']), None)
                if g_country:
                    chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
                    extra_records.extend(_check_gemini_official_lists(http, f, chosen_bind, proxy, timeout, g_country))
        if fixture is None and http is not None and google_maps_key and (not groups or 'all' in groups or 'platforms' in groups):
            for f in sorted(active_families):
                chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
                extra_records.extend(_check_google_maps_geolocation(http, f, chosen_bind, proxy, timeout, google_maps_key))

        intelligence = []
        if level >= 1 and (not groups or 'all' in groups or 'ai' in groups or 'geoip' in groups):
            exits = {}
            for group in results + edge_results:
                for r in group:
                    if (r['service'] in AI_EGRESS and r['kind'] == 'service_edge_geo'
                        and r['status'] == 'marker_observed' and r['observed_ip'] and r['family_verified']):
                        addr = ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'], addr), set()).add(r['label'])
            for group in initial:
                for r in group:
                    if r['status'] == 'ip_observed' and r['observed_ip'] and r['family_verified']:
                        addr = ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'], addr), set())
            if not proxy and fixture is None:
                for family in families:
                    try:
                        addr = ipaddress.ip_address(addresses.get(family, ''))
                    except (ValueError, TypeError):
                        continue
                    if addr.version == family and addr.is_global:
                        exits.setdefault((family, addr), set())
            def rate(addr, labels, family):
                records = []
                for provider, title in (('netcoffee', 'Net.Coffee'), ('ipnet', 'ipnet.coffee'), ('ipquery', 'IPQuery')):
                    group = safe_execute(reputation_probe(addr, str(addr) + ' · ' + title, provider), family)
                    for r in group:
                        r['ai_services'] = sorted(labels)
                    records.extend(group)
                    if any(r['status'] == 'reputation_observed' for r in group):
                        break
                return records
            jobs = []
            for family in families:
                targets = [(addr, labels) for (f, addr), labels in exits.items() if f == family][:(1 if level == 1 else 4)]
                jobs.extend(pool.submit(rate, addr, labels, family) for addr, labels in targets)
            for job in as_completed(jobs):
                intelligence.extend(job.result())

    # Annotate per-service no_ipv6 when host has working IPv6 but specific service lacks AAAA/v6.
    v6_up = 6 in active_families
    for records in initial + results + edge_results:
        for r in records:
            if v6_up and r['ip_version'] == 6 and not r['http_status'] and r.get('error'):
                el = r['error'].lower()
                if 'resolve' in el or 'no address' in el or 'connect' in el:
                    r['no_ipv6'] = True
            emit(r)
    for r in extra_records + intelligence:
        emit(r)

def main():
    level, families, bind, proxy, timeout, addr4, addr6, live, *extra = sys.argv[1:]
    fixture_path = os.environ.get('VPS_AUDIT_OFFLINE_FIXTURE')
    fixture = None
    if fixture_path:
        with open(fixture_path, encoding='utf-8') as fp:
            fixture = json.load(fp)
    groups = [g.strip() for g in os.environ.get('VPS_AUDIT_GROUPS', '').split(',') if g.strip()] or None
    services = [s.strip() for s in os.environ.get('VPS_AUDIT_SERVICES', '').split(',') if s.strip()] or None
    yt_lang = os.environ.get('VPS_AUDIT_YT_LANG', 'ru').strip() or 'ru'
    google_maps_key = os.environ.get('VPS_AUDIT_GOOGLE_MAPS_KEY', '').strip()
    frames = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    state = [0]
    def progress(done, total):
        if live == '1':
            width = 16
            fill = done * width // max(total, 1)
            spin = frames[state[0] % len(frames)]
            state[0] += 1
            print(f'\r\033[36m{spin}\033[0m \033[36m{"━" * fill}\033[90m{"─" * (width - fill)}\033[0m {done}/{total} · {done * 100 // max(total, 1)}%', end='', file=sys.stderr, flush=True)
    run(
        int(level), [int(f) for f in families.split()], bind, proxy, int(timeout),
        {4: addr4, 6: addr6},
        lambda r: print(json.dumps(r, ensure_ascii=False, separators=(',', ':'))),
        progress, fixture, bind6=extra[0] if extra else '',
        yt_lang=yt_lang, groups=groups, services=services, google_maps_key=google_maps_key,
    )
    if live == '1':
        print('\r\033[K', end='', file=sys.stderr, flush=True)

if __name__ == '__main__':
    main()
# END GENERATED SERVICE PROBES
PYPROBES
 if [ "$probe_rc" -ne 0 ]; then
  ui_note "$(say 'Ошибка модуля региональных проверок.' 'Region probe backend failed.')" "$YL"
 fi
 if [ -n "${VPS_AUDIT_OFFLINE_FIXTURE:-}" ]; then
  ui_note "$(say 'ТЕСТОВЫЙ РЕЖИМ: сервисные ответы из фикстуры, не из сети.' 'TEST MODE: service responses are fixtures, not live network data.')" "$YL"
 fi
 # Keep full structured records separately from rendered 2026 cards.
 while IFS= read -r record; do rec probe_json "$record"; done < "$probe_file"
 host_meta_json=$(python3 - "$tmp" <<'PYMETA'
import json,sys
m={}
for line in open(sys.argv[1],encoding='utf-8'):
 parts=line.rstrip('\n').split('\t',2)
 if len(parts)<2: continue
 k,v=parts[0],parts[1]
 if k in ('ipv4','ipv6','asn_4','asn_6','org_4','org_6','rdap_country_4','rdap_country_6'):
  m[k]=v
print(json.dumps(m,ensure_ascii=False,separators=(',',':')))
PYMETA
 )
 [ "$ipregion_mode" = 1 ] || ui_flush_title
 PYTHONIOENCODING=utf-8 python3 - "$probe_file" "$UI_COLS" "$([ -n "$CY" ] && echo 1 || echo 0)" "$lang" "$verbose" "$emoji" "$mask_ip" "$geoip_breakdown" "$show_attention" "${families[*]}" "$host_meta_json" "$yt_lang" "$ipregion_mode" <<'PYDASH'
# BEGIN GENERATED TERMINAL UI
# Shared terminal renderer (embedded into both standalone tools).
import re, unicodedata

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")

def strip_ansi(value):
    return ANSI_RE.sub("", str(value))

def clean_cell(value):
    return "".join(c for c in str(value) if c == "\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs"))

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR and code else s

def visible_width(value):
    text = strip_ansi(value)
    total = 0
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        cp = ord(c)
        if unicodedata.combining(c) or (0xFE00 <= cp <= 0xFE0F) or cp == 0x200D:
            i += 1
            continue
        if 0x1F1E6 <= cp <= 0x1F1FF and i + 1 < n and 0x1F1E6 <= ord(text[i + 1]) <= 0x1F1FF:
            total += 2
            i += 2
            continue
        if unicodedata.east_asian_width(c) in ("W", "F") or (0x1F300 <= cp <= 0x1FAFF) or cp in (0x2705, 0x26A0, 0x26A1):
            total += 2
        else:
            total += 1
        i += 1
    return total

def pad(value, width, align="left"):
    spaces = " " * max(0, width - visible_width(value))
    return spaces + value if align == "right" else value + spaces

def ansi_pad(text, width, align="left"):
    spaces = " " * max(0, width - visible_width(text))
    return spaces + text if align == "right" else text + spaces

def format_flag(code):
    if isinstance(code, str) and len(code) == 2 and code.isascii() and code.isalpha():
        up = code.upper()
        if up != "ZZ":
            return chr(0x1F1E6 + ord(up[0]) - 65) + chr(0x1F1E6 + ord(up[1]) - 65)
    return ""

def progress_bar(filled, total, width, color="36", dim="90"):
    width = max(1, int(width))
    done = max(0, min(width, width * int(filled) // max(int(total), 1)))
    return paint("━" * done, color) + paint("─" * (width - done), dim)

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский": "П.-Камчатский", "Санкт-Петербург": "С.-Петербург", "Южно-Сахалинск": "Ю.-Сахалинск"}
    if visible_width(name) <= width:
        return name
    compact = aliases.get(name, name)
    if visible_width(compact) > width:
        compact = {"Санкт-Петербург": "С.-Пб", "Петропавловск-Камчатский": "П.-Камч.",
                   "Южно-Сахалинск": "Ю.-Сах.", "Saint Petersburg": "St Petersburg",
                   "Petropavlovsk-Kamchatsky": "P.-Kamch.", "Yuzhno-Sakhalinsk": "Y.-Sakhalinsk"}.get(name, compact)
    return compact

def wrap_cell(value, width):
    """Prefer whitespace boundaries, breaking tokens only when they cannot fit."""
    width = max(1, width)
    result = []
    for paragraph in clean_cell(value).split("\n"):
        line = ""
        for token in re.findall(r"\S+| +", paragraph):
            if token.isspace():
                if line:
                    line += token
                continue
            if line and visible_width(line + token) > width:
                result.append(line.rstrip())
                line = ""
            while visible_width(token) > width:
                part = ""
                i = 0
                while i < len(token):
                    step = 2 if (0x1F1E6 <= ord(token[i]) <= 0x1F1FF and i + 1 < len(token) and 0x1F1E6 <= ord(token[i + 1]) <= 0x1F1FF) else 1
                    piece = token[i:i + step]
                    if part and visible_width(part + piece) > width:
                        break
                    part += piece
                    i += step
                if line:
                    result.append(line.rstrip())
                    line = ""
                result.append(part)
                token = token[len(part):]
            line += token
        if line or not paragraph:
            result.append(line.rstrip())
    return result or [""]

def ansi_fit_lines(lines, inner_width):
    inner_width = max(1, int(inner_width))
    fitted = []
    for raw in lines:
        text = str(raw)
        if "\n" not in text and visible_width(text) <= inner_width:
            fitted.append(text)
        else:
            fitted.extend(wrap_cell(strip_ansi(text), inner_width))
    return fitted

def bar_block(lines, width=None, mark="┃", color="36"):
    w = max(8, WIDTH if width is None else int(width))
    inner = max(1, w - 3)
    out = []
    prefix = paint(mark, color)
    for raw in lines:
        text = str(raw)
        if not strip_ansi(text).strip():
            out.append(prefix)
            continue
        for part in ansi_fit_lines([text], inner):
            out.append(prefix + "  " + part)
    return out

def render_card(title, lines, width=None, title_color="1;36", summary="", border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    clean_title = clean_cell(tr(title))
    if w < 30:
        header = "▌ " + clean_title + (" · " + strip_ansi(summary) if summary else "")
        out = [paint(part, title_color) for part in wrap_cell(header, w)]
        for raw in lines:
            out.extend(wrap_cell(strip_ansi(raw), w))
        return out
    inner = w - 4
    label = " " + paint(clean_title, title_color) + (paint(" · ", border_color) + summary if summary else "") + " "
    if visible_width(label) > w - 3:
        plain = clean_title + (" · " + strip_ansi(summary) if summary else "")
        trimmed = wrap_cell(plain, max(1, w - 5))[0]
        label = " " + paint(trimmed, title_color) + " "
    dash_count = max(0, w - 3 - visible_width(label))
    top = paint("╭─", border_color) + label + paint("─" * dash_count + "╮", border_color)
    body = [paint("│", border_color) + " " + ansi_pad(row, inner) + " " + paint("│", border_color)
            for row in ansi_fit_lines(lines, inner)]
    bottom = paint("╰" + "─" * (w - 2) + "╯", border_color)
    return [top, *body, bottom]

def render_card_pair(left, right, width=None, gap=1, border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    l_title, l_lines, l_color, l_summary = left
    r_title, r_lines, r_color, r_summary = right
    if w < 76:
        return (render_card(l_title, l_lines, width=w, title_color=l_color, summary=l_summary, border_color=border_color)
                + [""]
                + render_card(r_title, r_lines, width=w, title_color=r_color, summary=r_summary, border_color=border_color))
    lw = (w - gap) // 2 + ((w - gap) % 2)
    rw = (w - gap) // 2
    l_fitted = ansi_fit_lines(l_lines, lw - 4)
    r_fitted = ansi_fit_lines(r_lines, rw - 4)
    height = max(len(l_fitted), len(r_fitted))
    l_fitted += [""] * (height - len(l_fitted))
    r_fitted += [""] * (height - len(r_fitted))
    l_card = render_card(l_title, l_fitted, width=lw, title_color=l_color, summary=l_summary, border_color=border_color)
    r_card = render_card(r_title, r_fitted, width=rw, title_color=r_color, summary=r_summary, border_color=border_color)
    sep = " " * gap
    return [lc + sep + rc for lc, rc in zip(l_card, r_card)]

def record_field(label, value, width=None, color=""):
    """Keep long identifiers/addresses on the next full-width line when needed."""
    width = WIDTH if width is None else width
    label = clean_cell(tr(label))
    value = clean_cell(tr(value))
    prefix = label + ": " if label else ""
    if visible_width(prefix + value) <= width and "\n" not in value:
        return [paint(prefix, "90") + (paint(value, color) if color else value)]
    result = [paint(x, "90") for x in wrap_cell(label, width)] if label else []
    indent = "" if any(visible_width(token) > width - 2 for token in value.split()) else "  "
    for part in wrap_cell(value, max(1, width - len(indent))):
        result.append(indent + (paint(part, color) if color else part))
    return result

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("▌ " + tr(title), WIDTH):
        print(paint(chunk, "1;36"))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers) != len(ideal) or len(headers) != len(minimum) or any(m < 1 or i < m for i, m in zip(ideal, minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        if compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter"):
            self.widths[0] = max(minimum[0], min(24, self.widths[0]))
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact = compact
        self.key_value = compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter")
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator) * (len(headers) - 1) + (0 if compact else 4)
        self.vertical = sum(minimum) + sep_width > self.limit
        while not self.vertical and sum(self.widths) + sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i: self.widths[i] - minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not self.compact:
            extra = self.limit - sum(self.widths) - sep_width
            flexible = max(range(len(headers)), key=lambda i: ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths) + sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left == "├":
                    return
            else:
                print(paint(left + middle.join("─" * (w + 2) for w in self.widths) + right, "90"), flush=True)

    def start(self):
        if not self.vertical and not self.key_value:
            self.rule("┌", "┬", "┐")
            self.row([(h, "1;90" if self.compact else "1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])), c[1]) if isinstance(c, tuple) else (clean_cell(tr(c)), "") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.compact and self.key_value:
            label, value = values[0][0], values[1][0]
            color = values[1][1]
            values[0] = (label, "90")
            if (self.vertical or visible_width(label) > self.widths[0]
                    or any(visible_width(token) > self.widths[1] for token in value.split())):
                return record_field(label, value, self.limit, color)
        if self.compact and (self.vertical or any(
                any(visible_width(token) > w for token in value.split())
                for (value, _), w in zip(values, self.widths))):
            return [chunk for header, (value, color) in zip(self.headers, values)
                    if value for chunk in record_field(header, value, self.limit, color)]
        if self.vertical:
            return [paint(chunk, color) if color else chunk
                    for header, (value, color) in zip(self.headers, values)
                    for chunk in wrap_cell(header + ": " + str(value), self.limit)]
        result = []
        def fit(value, w, h, i):
            value = compact_city(value, w) if h in ("Город", "Лучший регион") else value
            if i in self.right and visible_width(str(value)) > w and re.fullmatch(r"[0-9 ]+(?:,[0-9]+)?%?", str(value)):
                plain = str(value).replace(" ", "")
                if len(plain) <= w:
                    return plain
                suffix = "%" if plain.endswith("%") else ""
                return f"{float(plain.rstrip('%').replace(',', '.')):.1e}" + suffix
            return value
        chunks = [wrap_cell(fit(value, w, h, i), w)
                  for i, ((value, _), w, h) in enumerate(zip(values, self.widths, self.headers))]
        for idx in range(max(map(len, chunks))):
            fields = []
            for j, (parts, w, (_, color)) in enumerate(zip(chunks, self.widths, values)):
                value = pad(parts[idx] if idx < len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value, color) if color else value)
            joined = paint(self.separator, "90").join(fields)
            result.append(joined.rstrip() if self.compact else paint("│ ", "90") + joined + paint(" │", "90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical and not self.compact:
            line(self.limit)

    def finish(self):
        self.rule("└", "┴", "┘")
# END GENERATED TERMINAL UI
# BEGIN GENERATED REGION DASHBOARD
"""VPS Audit 2026 — Own-Style Full-Catalog Diagnostics & Region Dashboard."""
import ipaddress
import json
import sys
from collections import Counter, defaultdict

if "render_card" not in globals():
    import importlib.util
    from pathlib import Path
    _ui_path = Path(__file__).resolve().parents[2] / "common/terminal_ui.py"
    _spec = importlib.util.spec_from_file_location("_terminal_ui", _ui_path)
    _ui = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(_ui)
    _ui.COLOR = False
    _ui.WIDTH = 80
    _ui.tr = str
    globals().update({k: getattr(_ui, k) for k in (
        "paint", "strip_ansi", "visible_width", "pad", "ansi_pad", "format_flag",
        "progress_bar", "wrap_cell", "ansi_fit_lines", "bar_block", "render_card",
        "render_card_pair", "Table",
    )})

_NAMES_RU = {
    "DE": "Германия", "NL": "Нидерланды", "US": "США", "GB": "Великобритания", "FR": "Франция",
    "RU": "Россия", "FI": "Финляндия", "SE": "Швеция", "NO": "Норвегия", "DK": "Дания",
    "PL": "Польша", "CZ": "Чехия", "AT": "Австрия", "CH": "Швейцария", "IT": "Италия",
    "ES": "Испания", "PT": "Португалия", "BE": "Бельгия", "IE": "Ирландия", "LU": "Люксембург",
    "EE": "Эстония", "LV": "Латвия", "LT": "Литва", "RO": "Румыния", "BG": "Болгария",
    "HU": "Венгрия", "GR": "Греция", "TR": "Турция", "UA": "Украина", "BY": "Беларусь",
    "KZ": "Казахстан", "GE": "Грузия", "AM": "Армения", "AZ": "Азербайджан", "UZ": "Узбекистан",
    "MD": "Молдова", "RS": "Сербия", "HR": "Хорватия", "SI": "Словения", "SK": "Словакия",
    "IS": "Исландия", "CY": "Кипр", "MT": "Мальта", "IL": "Израиль", "AE": "ОАЭ",
    "IN": "Индия", "SG": "Сингапур", "HK": "Гонконг", "TW": "Тайвань", "CN": "Китай",
    "JP": "Япония", "KR": "Южная Корея", "VN": "Вьетнам", "TH": "Таиланд", "MY": "Малайзия",
    "ID": "Индонезия", "PH": "Филиппины", "AU": "Австралия", "NZ": "Новая Зеландия",
    "CA": "Канада", "MX": "Мексика", "BR": "Бразилия", "AR": "Аргентина", "CL": "Чили",
    "ZA": "ЮАР", "EG": "Египет",
}
_NAMES_EN = {
    "DE": "Germany", "NL": "Netherlands", "US": "United States", "GB": "United Kingdom", "FR": "France",
    "RU": "Russia", "FI": "Finland", "SE": "Sweden", "NO": "Norway", "DK": "Denmark",
    "PL": "Poland", "CZ": "Czechia", "AT": "Austria", "CH": "Switzerland", "IT": "Italy",
    "ES": "Spain", "PT": "Portugal", "BE": "Belgium", "IE": "Ireland", "LU": "Luxembourg",
    "EE": "Estonia", "LV": "Latvia", "LT": "Lithuania", "RO": "Romania", "BG": "Bulgaria",
    "HU": "Hungary", "GR": "Greece", "TR": "Turkey", "UA": "Ukraine", "BY": "Belarus",
    "KZ": "Kazakhstan", "GE": "Georgia", "AM": "Armenia", "AZ": "Azerbaijan", "UZ": "Uzbekistan",
    "MD": "Moldova", "RS": "Serbia", "HR": "Croatia", "SI": "Slovenia", "SK": "Slovakia",
    "IS": "Iceland", "CY": "Cyprus", "MT": "Malta", "IL": "Israel", "AE": "UAE",
    "IN": "India", "SG": "Singapore", "HK": "Hong Kong", "TW": "Taiwan", "CN": "China",
    "JP": "Japan", "KR": "South Korea", "VN": "Vietnam", "TH": "Thailand", "MY": "Malaysia",
    "ID": "Indonesia", "PH": "Philippines", "AU": "Australia", "NZ": "New Zealand",
    "CA": "Canada", "MX": "Mexico", "BR": "Brazil", "AR": "Argentina", "CL": "Chile",
    "ZA": "South Africa", "EG": "Egypt",
}

GOOGLE_SERVICES = {
    "google", "google_terms", "google_search", "google_play", "google_maps",
    "gemini", "gemini_web_support", "gemini_api_support", "gemini_api",
    "aistudio", "notebooklm",
    "youtube", "youtube_premium", "youtube_noads", "youtube_music",
    "gmail", "google_drive", "google_news", "google_shopping", "google_translate",
}

AI_WEB_ORDER = [
    ("chatgpt", "ChatGPT"), ("claude", "Claude"), ("sora", "Sora"),
    ("grok", "Grok"), ("copilot", "Copilot"), ("perplexity", "Perplexity"),
    ("deepseek", "DeepSeek"), ("mistral", "Le Chat"), ("cursor", "Cursor"),
    ("windsurf", "Windsurf"), ("midjourney", "Midjourney"), ("elevenlabs", "ElevenLabs"),
    ("suno", "Suno"), ("runway", "Runway"), ("manus", "Manus"),
    ("v0", "v0"), ("lovable", "Lovable"), ("character_ai", "Character.AI"),
    ("huggingface", "Hugging Face"), ("poe", "Poe"), ("meta_ai", "Meta AI"),
    ("qwen", "Qwen"), ("kimi", "Kimi"), ("glm", "GLM"),
    ("minimax", "MiniMax"), ("doubao", "Doubao"),
]
AI_API_ORDER = [
    ("openai_api", "OpenAI"), ("anthropic_api", "Anthropic"), ("grok_api", "Grok"),
    ("openrouter_api", "OpenRouter"), ("groq_api", "Groq"), ("together_api", "Together"),
    ("fireworks_api", "Fireworks"), ("cohere_api", "Cohere"), ("cerebras_api", "Cerebras"),
    ("replicate_api", "Replicate"), ("deepseek_api", "DeepSeek"), ("mistral_api", "Mistral"),
    ("perplexity_api", "Perplexity"), ("hf_api", "Hugging Face"), ("elevenlabs_api", "ElevenLabs"),
    ("nvidia_api", "NVIDIA NIM"), ("sambanova_api", "SambaNova"), ("github_copilot_api", "GitHub Copilot"),
    ("cursor_api", "Cursor"), ("qwen_api", "Qwen"), ("qwen_cn", "Qwen CN"),
    ("kimi_api", "Kimi"), ("kimi_cn", "Kimi CN"), ("glm_api", "GLM"),
    ("glm_cn", "GLM CN"), ("minimax_api", "MiniMax"), ("minimax_cn", "MiniMax CN"),
    ("doubao_api", "Doubao"), ("siliconflow_api", "SiliconFlow"),
]
AI_ALL_SET = {s for s, _ in AI_WEB_ORDER + AI_API_ORDER}

CORE_PLATFORM_ORDER = [
    ("netflix", "Netflix"), ("spotify", "Spotify"), ("spotify_signup", "Spotify Signup"),
    ("disney", "Disney+"), ("twitch", "Twitch"), ("primevideo", "Prime Video"),
    ("max", "HBO Max"), ("apple", "Apple"), ("apple_tv", "Apple TV"),
    ("paramount", "Paramount+"), ("deezer", "Deezer"), ("discovery", "Discovery+"),
    ("bilibili", "Bilibili"), ("tiktok", "TikTok"), ("instagram", "Instagram"),
    ("facebook", "Facebook"), ("x", "X"), ("telegram", "Telegram Web"),
    ("discord", "Discord"), ("reddit", "Reddit"), ("reddit_guest", "Reddit Guest"),
    ("steam", "Steam"), ("playstation", "PlayStation"), ("microsoft", "Microsoft"),
    ("bing", "Bing"), ("github", "GitHub"), ("jetbrains", "JetBrains"),
    ("ookla", "Ookla"), ("amazon", "Amazon"),
]
CORE_PLATFORM_SET = {s for s, _ in CORE_PLATFORM_ORDER}

GEOIP_ORDER = [
    ("maxmind", "MaxMind"), ("ipinfo", "ipinfo.io"), ("cloudflare_geo", "Cloudflare"),
    ("ipregistry", "ipregistry.co"), ("ipapi_co", "ipapi.co"), ("ifconfig_geo", "ifconfig.co"),
    ("ip2location", "ip2location.io"), ("country_is", "country.is"), ("geoapify", "geoapify.com"),
    ("geojs", "geojs.io"), ("ipbase", "ipbase.com"), ("ipquery", "ipquery.io"),
    ("ipwho", "ipwho.is"), ("ipapi_demo", "ip-api.com"), ("ipapi_is", "ipapi.is"),
]
REGISTRY_ORDER = [
    ("ripe", "RIPEstat"), ("rdap", "RDAP"),
]
CDN_ORDER = [
    ("cloudflare_cdn", "Cloudflare CDN"),
    ("youtube_cdn", "YouTube CDN"),
    ("netflix_cdn", "Netflix CDN"),
]
EGRESS_LABELS = {
    "ipify": "ipify", "cloudflare_exit": "Cloudflare",
    "ifconfig": "ifconfig.co", "ipinfo_exit": "IPinfo",
}

def mask_ip_addr(addr):
    if not addr:
        return ""
    try:
        ip = ipaddress.ip_address(addr)
    except ValueError:
        return addr
    if ip.version == 4:
        parts = str(ip).split(".")
        return f"{parts[0]}.{parts[1]}.*.*"
    parts = ip.exploded.split(":")
    short = [p.lstrip("0") or "0" for p in parts[:3]]
    return ":".join(short) + "::*"

def _cname(code, lang):
    if not code:
        return ""
    return _NAMES_RU.get(code, _NAMES_EN.get(code, code)) if lang == "ru" else _NAMES_EN.get(code, code)

def _cc_label(code, flags):
    if not code:
        return "?"
    if flags:
        fl = format_flag(code)
        if fl:
            return f"{fl} {code}"
    return code

def _split_two_columns(rows, inner_width, header_line=None, gap=3):
    if not rows:
        return []
    max_w = max(visible_width(r) for r in rows)
    if header_line:
        max_w = max(max_w, visible_width(header_line))
    if inner_width < max_w * 2 + gap or len(rows) < 2:
        return ([header_line] + rows) if header_line else list(rows)
    col_w = (inner_width - gap) // 2
    mid = (len(rows) + 1) // 2
    left = rows[:mid]
    right = rows[mid:]
    out = []
    if header_line:
        out.append(ansi_pad(header_line, col_w) + (" " * gap) + header_line)
    for i in range(mid):
        l_row = ansi_pad(left[i], col_w)
        r_row = right[i] if i < len(right) else ""
        out.append(l_row + (" " * gap) + r_row if r_row else l_row.rstrip())
    return out

def _ansi_clip(text, max_w):
    text = str(text)
    if max_w < 1:
        return ""
    if visible_width(text) <= max_w:
        return text
    if max_w == 1:
        return "…"
    budget = max_w - 1
    out = []
    used = 0
    has_ansi = False
    i = 0
    n = len(text)
    while i < n:
        if text[i] == "\x1b":
            m = ANSI_RE.match(text, i)
            if m:
                out.append(m.group(0))
                has_ansi = True
                i = m.end()
                continue
        cp = ord(text[i])
        step = 2 if (0x1F1E6 <= cp <= 0x1F1FF and i + 1 < n and 0x1F1E6 <= ord(text[i + 1]) <= 0x1F1FF) else 1
        piece = text[i:i + step]
        pw = visible_width(piece)
        if used + pw > budget:
            break
        out.append(piece)
        used += pw
        i += step
    return "".join(out).rstrip() + "…" + ("\033[0m" if has_ansi else "")

def _format_table(headers, rows, inner_width, allow_two_col=False, sep="  "):
    if not rows:
        return []
    ncols = len(headers)
    sep_w = visible_width(sep) * max(0, ncols - 1)
    col_w = [
        max([visible_width(headers[j])] + [visible_width(r[j]) for r in rows])
        for j in range(ncols)
    ]
    while sum(col_w) + sep_w > inner_width:
        candidates = [j for j in range(ncols) if col_w[j] > 6]
        if not candidates:
            candidates = [j for j in range(ncols) if col_w[j] > 3]
        if not candidates:
            break
        widest = max(candidates, key=lambda j: col_w[j])
        col_w[widest] -= 1
    has_hdr = any(str(h).strip() for h in headers)
    hdr_str = None
    if has_hdr:
        hdr_parts = []
        for j, h in enumerate(headers):
            clipped = paint(_ansi_clip(h, col_w[j]), "90")
            hdr_parts.append(ansi_pad(clipped, col_w[j]) if j < ncols - 1 else clipped)
        hdr_str = sep.join(hdr_parts).rstrip()
    formatted = []
    for r in rows:
        parts = []
        for j in range(ncols):
            clipped = _ansi_clip(r[j], col_w[j])
            parts.append(ansi_pad(clipped, col_w[j]) if j < ncols - 1 else clipped)
        formatted.append(sep.join(parts).rstrip())
    if allow_two_col and len(formatted) >= 4:
        return _split_two_columns(formatted, inner_width, hdr_str)
    return ([hdr_str] + formatted) if hdr_str else formatted

def _count_services_label(n, lang):
    if lang != "ru":
        return f"{n} " + ("service" if n == 1 else "services")
    rem100 = n % 100
    rem10 = n % 10
    if 11 <= rem100 <= 14:
        word = "сервисов"
    elif rem10 == 1:
        word = "сервис"
    elif 2 <= rem10 <= 4:
        word = "сервиса"
    else:
        word = "сервисов"
    return f"{n} {word}"

def _avail_tag(avail_rows, lang):
    if not avail_rows:
        return "", None, ""
    states = {r.get("status") for r in avail_rows}
    errs = {r.get("error") for r in avail_rows if r.get("error")}
    codes = sorted({r.get("http_status") for r in avail_rows if r.get("http_status")})
    t = (lambda ru, en: ru if lang == "ru" else en)
    if "region_rejected" in states:
        if "video_ads" in errs:
            return paint("✕ " + t("реклама", "ads"), "1;31"), "region_rejected", t("есть реклама", "video ads shown")
        return paint("✕ " + t("регион", "region"), "1;31"), "region_rejected", t("ограничено по региону", "region restricted")
    if "ip_blocked" in states:
        return paint("⊘ " + t("блок IP", "IP block"), "1;31"), "ip_blocked", t("заблокировано по IP", "blocked by IP")
    if any(r.get("feature_verified") for r in avail_rows):
        return paint("✓", "1;32"), "ok", ""
    if "auth_required" in states:
        c_str = f" {codes[0]}" if codes else ""
        return paint("✓" + c_str, "1;32"), "ok", ""
    if "http_reachable" in states:
        c_str = str(codes[0]) if codes else "200"
        return paint(f"✓ {c_str}", "32"), "ok", ""
    if "challenge" in errs:
        return paint("⚡ WAF", "1;33"), "challenge", t("антибот / капча", "challenge / captcha")
    if any(r.get("no_ipv6") for r in avail_rows):
        return paint("— no v6", "90"), "no_ipv6", t("нет IPv6", "no IPv6")
    if codes:
        return paint(f"— {codes[0]}", "33"), "http_err", f"HTTP {codes[0]}"
    return paint("—", "90"), "unknown", ""

def _service_cell(rows, verdict_set, flags, lang, show_city=False):
    """Render minimalist combined region + HTTP/API availability cell."""
    if not rows:
        return paint("—", "90"), "unknown", ""
    t = (lambda ru, en: ru if lang == "ru" else en)
    own = sorted({r["country"] for r in rows if r["kind"] == "service_region" and r.get("country")})
    cities = sorted({r["city"] for r in rows if r["kind"] == "service_region" and r.get("city")})
    raw_markers = sorted({r["raw_marker"] for r in rows if r.get("raw_marker")})
    shop = sorted({r["country"] for r in rows if r["kind"] == "storefront_region" and r.get("country")})
    edge = sorted({r["country"] for r in rows if r["kind"] == "service_edge_geo" and r.get("country")})
    avail = [r for r in rows if r["kind"] == "availability"]
    errs = {r.get("error") for r in rows if r.get("error")}
    zz = any(r.get("unrecognized_region") == "ZZ" for r in rows)
    suffix = "*" if any(not r.get("family_verified", True) for r in rows) else ""

    avail_txt, avail_kind, avail_reason = _avail_tag(avail, lang)

    if own:
        cc = own[0] if len(own) == 1 else "/".join(own[:2])
        col = "1;32" if (not verdict_set or (len(own) == 1 and own[0] in verdict_set)) else "1;33"
        base = paint(_cc_label(own[0], flags) if len(own) == 1 else cc, col) + suffix
        if show_city and cities:
            base += paint(f" · {cities[0]}", "90")
        elif raw_markers:
            base += paint(f" ({raw_markers[0]})", "90")
        if "region_rejected_location" in errs or avail_kind == "region_rejected":
            return f"{base} · " + paint("✕ " + t("регион", "region"), "1;31"), "region_rejected", t("ограничено по региону", "region restricted")
        if avail_kind == "ip_blocked":
            return f"{base} · " + paint("⊘ " + t("блок IP", "IP block"), "1;31"), "ip_blocked", t("заблокировано по IP", "blocked by IP")
        if len(own) > 1:
            return base, "diff", t("противоречивые маркеры", "conflicting markers")
        if verdict_set and own[0] not in verdict_set:
            return base, "diff", t("другая страна", "different country")
        return base, "ok", ""

    if zz:
        zz_txt = paint("ZZ", "1;33") + suffix
        if avail_txt and avail_kind in ("ok", "region_rejected", "ip_blocked"):
            return f"{zz_txt} · {avail_txt}", "zz", t("регион не определён (ZZ)", "unrecognized region (ZZ)")
        return zz_txt, "zz", t("регион не определён (ZZ)", "unrecognized region (ZZ)")

    if shop:
        cc = shop[0]
        base = paint("○ " + _cc_label(cc, flags), "36") + suffix
        if avail_kind in ("region_rejected", "ip_blocked"):
            return f"{base} · {avail_txt}", avail_kind, avail_reason
        return base, "ok" if (not verdict_set or cc in verdict_set) else "diff", "" if (not verdict_set or cc in verdict_set) else t("другая страна (витрина)", "different storefront")

    if edge:
        cc = edge[0]
        base = paint("○ " + _cc_label(cc, flags), "36") + suffix
        if avail_txt and avail_kind in ("region_rejected", "ip_blocked", "ok", "challenge"):
            return f"{base} · {avail_txt}", avail_kind, avail_reason
        return base, "ok" if (not verdict_set or cc in verdict_set) else "diff", "" if (not verdict_set or cc in verdict_set) else t("другая страна (edge)", "different edge country")

    if "ip_blocked" in errs:
        return paint("⊘ " + t("блок IP", "IP block"), "1;31") + suffix, "ip_blocked", t("заблокировано по IP", "blocked by IP")

    if avail_txt:
        return avail_txt + suffix, avail_kind, avail_reason

    if "google_empty_location" in errs:
        return paint("— " + t("пусто", "empty"), "90"), "unknown", ""
    if "js_required" in errs:
        return paint("— JS", "90"), "unknown", ""
    if "challenge" in errs:
        return paint("⚡ WAF", "1;33"), "challenge", t("антибот / капча", "challenge / captcha")
    if any(r.get("no_ipv6") for r in rows):
        return paint("— no v6", "90"), "no_ipv6", t("нет IPv6", "no IPv6")
    codes = sorted({r.get("http_status") for r in rows if r.get("http_status")})
    if codes:
        return paint(f"— {codes[0]}", "33"), "http_err", f"HTTP {codes[0]}"
    return paint("?", "90"), "unknown", ""

def _method_cell(rows, verdict_set, flags, lang, show_city=False):
    """Render a single specific method (e.g., Gemini RPC vs Gemini HTML Alpha-3)."""
    if not rows:
        return paint("—", "90"), "unknown", ""
    return _service_cell(rows, verdict_set, flags, lang, show_city=show_city)

def render_dashboard(records, width=80, color=False, lang="ru", verbose=False, emoji=True,
                     mask_ip=False, geoip_breakdown=False, show_attention=True,
                     requested_families=(4, 6), host_meta=None, yt_lang="ru", ipregion_mode=False):
    globals()["COLOR"] = bool(color)
    globals()["WIDTH"] = int(width)
    globals()["tr"] = str
    if "_ui" in globals():
        _ui.COLOR = bool(color)
        _ui.WIDTH = int(width)
        _ui.tr = str

    def t(ru, en):
        return ru if lang == "ru" else en

    flags = bool(emoji)
    host_meta = host_meta or {}
    view_fams = list(requested_families)
    notes_top = []
    if not verbose and len(view_fams) == 2:
        seen_fams = {r["ip_version"] for r in records if r.get("http_status") and r.get("transport_family") == r.get("ip_version")}
        if 4 in seen_fams and 6 not in seen_fams:
            view_fams = [4]
            notes_top.append(paint(t("IPv6: нет HTTP-ответов.", "IPv6: no HTTP responses."), "33"))
        elif 6 in seen_fams and 4 not in seen_fams:
            view_fams = [6]
            notes_top.append(paint(t("IPv4: нет HTTP-ответов.", "IPv4: no HTTP responses."), "33"))

    by_svc_fam = defaultdict(lambda: defaultdict(list))
    by_svc_meth_fam = defaultdict(lambda: defaultdict(list))
    svc_labels = {}
    exits_by_fam = defaultdict(lambda: defaultdict(list))
    reg_rows = defaultdict(lambda: defaultdict(list))
    geo_rows = defaultdict(lambda: defaultdict(list))
    cdn_rows = defaultdict(lambda: defaultdict(list))
    rep_rows = defaultdict(list)
    traits_by_fam = defaultdict(lambda: defaultdict(set))

    for r in records:
        fam = r.get("ip_version")
        svc = r.get("service")
        meth = r.get("method")
        kind = r.get("kind")
        if svc and r.get("label"):
            svc_labels.setdefault(svc, r["label"])
        by_svc_fam[svc][fam].append(r)
        by_svc_meth_fam[(svc, meth)][fam].append(r)
        if kind == "egress" and r.get("status") == "ip_observed" and r.get("observed_ip"):
            exits_by_fam[fam][r["observed_ip"]].append(EGRESS_LABELS.get(svc, r.get("label") or svc))
        elif kind == "registry":
            reg_rows[svc][fam].append(r)
        elif kind == "geoip":
            geo_rows[svc][fam].append(r)
        elif kind == "cdn":
            cdn_rows[svc][fam].append(r)
        elif kind == "ip_reputation":
            rep_rows[(fam, r.get("queried_ip"))].append(r)
        for k, v in (r.get("ip_traits") or {}).items():
            traits_by_fam[fam][k].add(v)

    # 1. Weighted Consensus Verdict (Own service markers + GeoIP equal group weight)
    plat_votes = Counter()
    geo_votes = Counter()
    for svc, fams in by_svc_fam.items():
        if svc in geo_rows or svc in reg_rows or svc in cdn_rows:
            continue
        for fam in view_fams:
            ccs = sorted({r["country"] for r in fams.get(fam, []) if r["kind"] == "service_region" and r.get("country")})
            if len(ccs) == 1:
                plat_votes[ccs[0]] += 1
    for svc, fams in geo_rows.items():
        for fam in view_fams:
            ccs = sorted({r["country"] for r in fams.get(fam, []) if r.get("country")})
            if len(ccs) == 1:
                geo_votes[ccs[0]] += 1

    scores = defaultdict(float)
    ptot = sum(plat_votes.values()) or 1
    gtot = sum(geo_votes.values()) or 1
    for cc, cnt in plat_votes.items():
        scores[cc] += cnt / ptot
    for cc, cnt in geo_votes.items():
        scores[cc] += cnt / gtot

    verdict = ""
    tied = []
    if scores:
        top_score = max(scores.values())
        leaders = sorted([cc for cc, sc in scores.items() if abs(sc - top_score) < 1e-6])
        if len(leaders) == 1:
            verdict = leaders[0]
        else:
            tied = leaders
    verdict_set = {verdict} if verdict else set(tied)

    inner = max(20, width - 4)
    svc_headers = [t("Сервис", "Service")] + [f"IPv{f}" for f in view_fams]

    attention_items = []
    regions_ok = 0
    http_ok = 0
    total_tracked = 0

    def _track(lbl, fam, cell_txt, kind, reason):
        nonlocal regions_ok, http_ok, total_tracked
        if kind == "unknown":
            return
        total_tracked += 1
        if kind == "ok":
            plain = strip_ansi(cell_txt).strip()
            if plain.startswith("✓"):
                http_ok += 1
            else:
                regions_ok += 1
        elif kind in ("zz", "region_rejected", "ip_blocked", "diff", "no_ipv6") and reason:
            sev = {"region_rejected": 0, "ip_blocked": 1, "zz": 2, "diff": 3, "no_ipv6": 4}.get(kind, 5)
            attention_items.append((lbl, fam, cell_txt, reason, sev))

    # 2. Build Google / Gemini / YouTube detailed card
    google_rows = []

    def _add_google_row(label, fam_getter, show_city=False):
        any_present = any(fam_getter(f) for f in view_fams)
        if not any_present:
            return
        cells = [label]
        for fam in view_fams:
            rs = fam_getter(fam)
            cell_txt, kind, reason = _method_cell(rs, verdict_set, flags, lang, show_city=show_city)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        google_rows.append(cells)

    _add_google_row("Google Accounts", lambda f: by_svc_meth_fam[("google", "accounts_region")].get(f, []))
    _add_google_row("Google Terms", lambda f: by_svc_meth_fam[("google_terms", "country_version")].get(f, []))
    _add_google_row("Google Search", lambda f: by_svc_fam["google_search"].get(f, []), show_city=True)
    _add_google_row("Google Play", lambda f: by_svc_meth_fam[("google_play", "footer")].get(f, []))
    _add_google_row("Google Maps", lambda f: by_svc_fam["google_maps"].get(f, []), show_city=True)
    _add_google_row("Gemini RPC (K4WWud)", lambda f: by_svc_meth_fam[("gemini", "rpc_location")].get(f, []), show_city=True)
    _add_google_row("Gemini HTML (Alpha-3)", lambda f: by_svc_meth_fam[("gemini", "html_alpha3")].get(f, []) + by_svc_meth_fam[("gemini", "web")].get(f, []))
    if "gemini_web_support" in by_svc_fam or "gemini_api_support" in by_svc_fam:
        cells = [t("Gemini списки", "Gemini Lists")]
        for fam in view_fams:
            w_rs = by_svc_fam["gemini_web_support"].get(fam, [])
            a_rs = by_svc_fam["gemini_api_support"].get(fam, [])
            parts = []
            if w_rs:
                ok_w = any(r.get("feature_verified") for r in w_rs)
                parts.append(paint("Web ✓" if ok_w else "Web ✕", "1;32" if ok_w else "1;31"))
            if a_rs:
                ok_a = any(r.get("feature_verified") for r in a_rs)
                parts.append(paint("API ✓" if ok_a else "API ✕", "1;32" if ok_a else "1;31"))
            cells.append(" · ".join(parts) if parts else paint("—", "90"))
        google_rows.append(cells)
    _add_google_row("Gemini API", lambda f: by_svc_fam["gemini_api"].get(f, []))
    _add_google_row("Google AI Studio", lambda f: by_svc_fam["aistudio"].get(f, []))
    _add_google_row("NotebookLM", lambda f: by_svc_fam["notebooklm"].get(f, []))
    _add_google_row("YouTube (JSON)", lambda f: by_svc_meth_fam[("youtube", "sw_data")].get(f, []))
    _add_google_row("YouTube (HTML)", lambda f: by_svc_meth_fam[("youtube", "html_region")].get(f, []))
    _add_google_row("YouTube Premium", lambda f: by_svc_fam["youtube_premium"].get(f, []))
    _add_google_row(f"YouTube No Ads ({yt_lang.upper()})", lambda f: by_svc_fam["youtube_noads"].get(f, []))
    _add_google_row("YouTube Music", lambda f: by_svc_fam["youtube_music"].get(f, []))
    for extra_g, extra_lbl in (
        ("gmail", "Gmail"), ("google_drive", "Google Drive"), ("google_news", "Google News"),
        ("google_shopping", "Google Shopping"), ("google_translate", "Google Translate"),
    ):
        _add_google_row(extra_lbl, lambda f, s=extra_g: by_svc_fam[s].get(f, []))

    # 3. Build AI Web/IDE/Creative and AI API cards separately
    ai_web_rows = []
    ai_web_ok = 0
    for svc, label in AI_WEB_ORDER:
        if svc not in by_svc_fam:
            continue
        cells = [label]
        row_ok = False
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
            if kind in ("ok", "diff"):
                row_ok = True
        if row_ok:
            ai_web_ok += 1
        ai_web_rows.append(cells)

    ai_api_rows = []
    ai_api_ok = 0
    for svc, label in AI_API_ORDER:
        if svc not in by_svc_fam:
            continue
        cells = [label]
        row_ok = False
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(f"{label} API", fam, cell_txt, kind, reason)
            if kind in ("ok", "diff"):
                row_ok = True
        if row_ok:
            ai_api_ok += 1
        ai_api_rows.append(cells)

    # 4. Build Core Platforms + ALL remaining services dynamically (zero lost services!)
    core_rows = []
    seen_rendered = set(GOOGLE_SERVICES) | AI_ALL_SET | set(geo_rows) | set(reg_rows) | set(cdn_rows) | set(EGRESS_LABELS) | {"netcoffee", "ipnet", "ipquery"}
    for svc, label in CORE_PLATFORM_ORDER:
        if svc not in by_svc_fam:
            continue
        seen_rendered.add(svc)
        cells = [label]
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        core_rows.append(cells)

    # Remaining services from CATALOG (every single regional media / extra service!)
    extra_svcs = sorted(
        (svc for svc in by_svc_fam if svc and svc not in seen_rendered),
        key=lambda s: (svc_labels.get(s, s).casefold(), s),
    )
    regional_rows = []
    for svc in extra_svcs:
        label = svc_labels.get(svc, svc)
        cells = [label]
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        regional_rows.append(cells)

    # 5. GeoIP Consensus, Cities & Network Registries (RDAP / RIPEstat)
    geo_ref = verdict or (geo_votes.most_common(1)[0][0] if geo_votes else "")
    geo_agree = 0
    geo_total = 0
    geo_limited = False
    geo_devs = defaultdict(list)
    geo_cities = Counter()
    geo_all_rows = []
    for svc, label in GEOIP_ORDER:
        if svc not in geo_rows:
            continue
        svc_fams = geo_rows[svc]
        all_lim = all(all(r.get("error") == "daily_limit" for r in svc_fams.get(f, [])) for f in view_fams if svc_fams.get(f))
        if all_lim and any(svc_fams.get(f) for f in view_fams):
            geo_limited = True
            geo_all_rows.append([label] + [paint("limit", "90") for _ in view_fams])
            continue
        geo_total += 1
        found_ccs = []
        cells = [label]
        for fam in view_fams:
            rs = svc_fams.get(fam, [])
            ccs = sorted({r["country"] for r in rs if r.get("country")})
            cts = [r["city"] for r in rs if r.get("city")]
            for c_item in cts:
                geo_cities[c_item] += 1
            if ccs:
                cc = ccs[0]
                found_ccs.append(cc)
                col = "1;32" if (not geo_ref or cc == geo_ref) else "1;33"
                cell = paint(_cc_label(cc, flags), col)
                if cts and len(view_fams) == 1:
                    cell += paint(f" · {cts[0]}", "90")
                cells.append(cell)
                if geo_ref and cc != geo_ref:
                    geo_devs[(cc, fam)].append(label)
            else:
                lim = any(r.get("error") == "daily_limit" for r in rs)
                cells.append(paint("limit" if lim else "?", "90"))
        geo_all_rows.append(cells)
        if found_ccs and geo_ref and all(c == geo_ref for c in found_ccs):
            geo_agree += 1

    top_city = geo_cities.most_common(1)[0][0] if geo_cities else ""

    reg_table_rows = []
    reg_country = {}
    for svc, label in REGISTRY_ORDER:
        if svc not in reg_rows:
            continue
        cells = [label]
        for fam in view_fams:
            ccs = sorted({r["country"] for r in reg_rows[svc].get(fam, []) if r.get("country")})
            if ccs:
                reg_country.setdefault(fam, ccs[0])
                cells.append(paint(_cc_label(ccs[0], flags), "1"))
            else:
                cells.append(paint("—", "90"))
        reg_table_rows.append(cells)

    # 6. Output Assembly
    output = []
    if notes_top:
        output.extend(notes_top)

    # Header & Egress Routes Accent Block (┃)
    hdr_lines = []
    if ipregion_mode:
        hdr_lines.append(paint("VPS Audit · IPRegion", "1;36") + paint("  v1.1.0", "90"))
        hdr_lines.append("")
    multi_exit = False
    for fam in view_fams:
        ip_obs = exits_by_fam.get(fam, {})
        ips = sorted(ip_obs.keys())
        if not ips and host_meta.get(f"ipv{fam}") not in (None, "", "unavailable", "unknown"):
            ips = [host_meta[f"ipv{fam}"]]
        if not ips:
            continue
        if len(ips) > 1:
            multi_exit = True
        disp_ip = ", ".join(mask_ip_addr(x) if mask_ip else x for x in ips)
        asn = host_meta.get(f"asn_{fam}") or ""
        org = host_meta.get(f"org_{fam}") or ""
        net_str = (f"AS{asn}" if asn and str(asn).isdigit() else "") + (f" {org}" if org else "")
        reg = reg_country.get(fam) or host_meta.get(f"rdap_country_{fam}") or ""
        reg_part = (paint(t("реестр ", "registry "), "90") + paint(_cc_label(reg, flags), "1")) if reg and reg != "unknown" else ""
        parts = [paint(f"IPv{fam}", "90"), paint(disp_ip, "1")]
        if net_str.strip():
            parts.append(net_str.strip())
        if reg_part:
            parts.append(reg_part)
        hdr_lines.append("  ".join(parts))
        observers = sorted({src for srcs in ip_obs.values() for src in srcs})
        if observers:
            hdr_lines.append("  " + paint(t("выход: ", "egress: ") + " · ".join(observers), "90"))
    if multi_exit:
        hdr_lines.append(paint("! " + t("Обнаружено несколько исходящих IP", "Multiple egress IP addresses detected"), "1;33"))

    good_total = regions_ok + http_ok + geo_agree
    all_total = total_tracked + geo_total
    pct = (good_total * 100 // all_total) if all_total else 100
    badge_col, bar_col = ("1;30;46", "36") if pct >= 80 else (("1;30;43", "33") if pct >= 60 else ("1;30;41", "31"))

    if verdict or tied:
        if hdr_lines:
            hdr_lines.append("")
        leaders = [verdict] if verdict else tied
        note = t("консенсус сервисов и GeoIP", "service & GeoIP consensus") if verdict else t("мнения разделились", "services split evenly")
        for idx, cc in enumerate(leaders):
            badge = paint(f" {cc} ", badge_col)
            cname = paint((format_flag(cc) + " " if flags and format_flag(cc) else "") + _cname(cc, lang), "1")
            city_tail = paint(f" · {top_city}", "90") if idx == 0 and top_city else ""
            tail = ("  " + paint(note, "90")) if idx == 0 else ""
            hdr_lines.append(f"{badge}  {cname}{city_tail}{tail}")
    if all_total:
        bar_w = max(10, min(40, width - 38))
        bar = progress_bar(good_total, all_total, bar_w, color=bar_col)
        stat_txt = t(f"регионов: {regions_ok} · HTTP/API: {http_ok} · GeoIP: {geo_agree}/{geo_total}",
                     f"regions: {regions_ok} · HTTP/API: {http_ok} · GeoIP: {geo_agree}/{geo_total}")
        hdr_lines.append(f"{bar}  {paint(stat_txt, '90')}")

    if hdr_lines:
        output.extend(bar_block(hdr_lines, width=width, color=bar_col))
        output.append("")

    # Card 1: Google, Gemini & YouTube (all 7 methods)
    if google_rows:
        output.extend(render_card(
            "◈ " + t("GOOGLE, GEMINI И YOUTUBE", "GOOGLE, GEMINI & YOUTUBE"),
            _format_table(svc_headers, google_rows, inner, allow_two_col=(len(view_fams) == 1)),
            width=width,
        ))
        output.append("")

    # Card 2A: AI Web, IDE & Creative
    if ai_web_rows:
        output.extend(render_card(
            "◈ " + t("AI · WEB, IDE И КРЕАТИВ", "AI · WEB, IDE & CREATIVE"),
            _format_table(svc_headers, ai_web_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(f"{ai_web_ok}/{len(ai_web_rows)}", "90"),
        ))
        output.append("")

    # Card 2B: AI API Providers
    if ai_api_rows:
        output.extend(render_card(
            "◈ " + t("AI · API ПРОВАЙДЕРЫ", "AI · API PROVIDERS"),
            _format_table(svc_headers, ai_api_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(f"{ai_api_ok}/{len(ai_api_rows)}", "90"),
        ))
        output.append("")

    # Card 3: Core Streaming, Media & Platforms
    if core_rows:
        output.extend(render_card(
            "◈ " + t("СТРИМИНГ, МЕДИА И ПЛАТФОРМЫ", "STREAMING, MEDIA & PLATFORMS"),
            _format_table(svc_headers, core_rows, inner, allow_two_col=True),
            width=width,
        ))
        output.append("")

    # Card 4: Regional Streaming & All Remaining Services (100% coverage)
    if regional_rows:
        output.extend(render_card(
            "◈ " + t("РЕГИОНАЛЬНЫЕ СТРИМИНГИ И СЕРВИСЫ", "REGIONAL STREAMING & SERVICES"),
            _format_table(svc_headers, regional_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(str(len(regional_rows)), "90"),
        ))
        output.append("")

    # Card 5: GeoIP Databases & Network Registries
    if geo_total or geo_limited or reg_table_rows:
        city_part = f" · {top_city}" if top_city else ""
        summary = paint(_cc_label(geo_ref, flags), "1") + paint(f" {geo_agree}/{geo_total}{city_part}", "90")
        g_lines = [progress_bar(geo_agree, max(geo_total, 1), max(10, inner), color="36")]
        if geoip_breakdown or verbose:
            g_lines.extend(_format_table(svc_headers, geo_all_rows, inner, allow_two_col=True))
        else:
            if geo_devs:
                for (cc, fam), names in sorted(geo_devs.items()):
                    fam_tag = paint(f"v{fam}", "90") if len(view_fams) > 1 else ""
                    left_part = ansi_pad(paint(_cc_label(cc, flags), "1;33"), 10) + ", ".join(names)
                    g_lines.append(f"{left_part}  {fam_tag}".rstrip())
            elif geo_agree == geo_total and geo_total > 0:
                g_lines.append(paint("✓ " + t("Все базы GeoIP согласны", "Every GeoIP database agrees"), "1;32"))
            if geo_limited:
                g_lines.append(paint(t("MaxMind: дневной лимит исчерпан", "MaxMind daily limit used up"), "90"))
        if reg_table_rows:
            g_lines.append(paint(t("Реестры сетей:", "Network registries:"), "90"))
            g_lines.extend(_format_table(["", *([""] * len(view_fams))], reg_table_rows, inner, allow_two_col=False))
        output.extend(render_card("◈ " + t("БАЗЫ GEOIP И СЕТЕВЫЕ РЕЕСТРЫ", "GEOIP & NETWORK REGISTRIES"), g_lines, width=width, summary=summary))
        output.append("")

    # Card 6: IP Reputation, Traits & CDN Nodes
    rep_cdn_lines = []
    for (fam, addr), rlist in sorted(rep_rows.items()):
        if fam not in view_fams or not addr:
            continue
        best = next((r for r in rlist if r.get("status") == "reputation_observed"), None)
        disp_addr = mask_ip_addr(addr) if mask_ip else addr
        if best:
            pname = {"netcoffee": "Net.Coffee", "ipnet": "ipnet.coffee", "ipquery": "IPQuery"}.get(best["service"], best["service"])
            sc = best.get("trust_score")
            sc_col = "1;32" if sc >= 75 else "1;33" if sc >= 45 else "1;31"
            detail = paint(f"{sc:g}/100", sc_col) + f" · {pname}"
            if best.get("reputation_type"):
                detail += f" · {best['reputation_type']}"
            if best.get("ai_services"):
                detail += paint(f" · AI ({len(best['ai_services'])})", "90")
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  {detail}  {paint(disp_addr, '90')}")
        else:
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  {paint(t('— нет оценки', '— no score'), '33')}  {paint(disp_addr, '90')}")
    for fam in view_fams:
        if traits_by_fam.get(fam):
            t_parts = []
            for k, vals in sorted(traits_by_fam[fam].items()):
                if vals == {True}:
                    t_parts.append(paint(k + " +", "33" if k in ("vpn", "proxy", "tor", "abuser") else "36"))
                elif vals == {False}:
                    t_parts.append(paint(k + " −", "90"))
                else:
                    t_parts.append(paint(k + " ?", "33"))
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  " + " · ".join(t_parts))

    cdn_table_rows = []
    for svc, label in CDN_ORDER:
        if svc not in cdn_rows:
            continue
        cells = [label]
        nodes = []
        for fam in view_fams:
            rs = cdn_rows[svc].get(fam, [])
            ec = next((r.get("edge_country") for r in rs if r.get("edge_country")), None)
            nd = next((r.get("node") or r.get("iata") for r in rs if r.get("node") or r.get("iata")), None)
            cells.append(paint(_cc_label(ec, flags), "1") if ec else paint("?", "90"))
            nodes.append(paint(nd, "1") if nd else paint("?", "90"))
        cells.append(paint(" · ", "90").join(nodes))
        cdn_table_rows.append(cells)

    if rep_cdn_lines or cdn_table_rows:
        combined = list(rep_cdn_lines)
        if cdn_table_rows:
            if combined:
                combined.append("")
            cdn_headers = ["CDN"] + [f"IPv{f}" for f in view_fams] + [t("Узел / PoP", "Node / PoP")]
            combined.extend(_format_table(cdn_headers, cdn_table_rows, inner, allow_two_col=False))
        output.extend(render_card("◈ " + t("РЕПУТАЦИЯ IP, ПРИЗНАКИ И CDN УЗЛЫ", "IP REPUTATION, TRAITS & CDN"), combined, width=width))
        output.append("")

    # Card 7: Discrepancies & Notices (Attention)
    if show_attention and attention_items:
        merged = defaultdict(dict)
        for svc_lbl, fam, cell_txt, reason, sev in attention_items:
            merged[(svc_lbl, reason, sev)][fam] = cell_txt
        by_reason = defaultdict(list)
        for (svc_lbl, reason, sev), fam_map in merged.items():
            fams_key = tuple(sorted(fam_map.keys()))
            val_sig = tuple(strip_ansi(fam_map[f]) for f in fams_key)
            by_reason[(reason, fams_key, sev, val_sig)].append((svc_lbl, fam_map))

        att_headers = [t("Сервис", "Service")] + [f"IPv{f}" for f in view_fams] + [t("Причина", "Note")]
        att_rows = []
        att_details = {}
        for (reason, _fams_key, _sev, _sig), entries in sorted(by_reason.items(), key=lambda x: (len(x[1]) >= 4, x[0][2])):
            if len(entries) >= 4:
                lbl = paint(_count_services_label(len(entries), lang), "1")
                fam_map = entries[0][1]
                cells = [lbl] + [fam_map.get(f, paint("·", "90")) for f in view_fams] + [f"{reason}:"]
                att_details[len(att_rows)] = ", ".join(s for s, _ in entries)
                att_rows.append(cells)
            else:
                for svc_lbl, fam_map in entries:
                    cells = [paint(svc_lbl, "1")] + [fam_map.get(f, paint("·", "90")) for f in view_fams] + [reason]
                    att_rows.append(cells)
        formatted_att = _format_table(att_headers, att_rows, inner, allow_two_col=False)
        att_lines = []
        if formatted_att:
            att_lines.append(formatted_att[0])
            for idx, ln in enumerate(formatted_att[1:]):
                att_lines.append(ln)
                if idx in att_details:
                    for chunk in wrap_cell(att_details[idx], max(12, inner - 2))[:3]:
                        att_lines.append("  " + paint(chunk, "90"))
        output.extend(render_card("◈ " + t("РАСХОЖДЕНИЯ И ЗАМЕЧАНИЯ", "DISCREPANCIES & NOTICES"), att_lines, width=width, title_color="1;33"))
        output.append("")

    # Legend
    sep = paint(" · ", "90")
    legend = sep.join([
        paint("✓", "1;32") + " " + paint(t("доступно/регион", "available/region"), "90"),
        paint("○", "36") + " " + paint(t("edge/витрина", "edge/storefront"), "90"),
        paint("✕", "1;31") + " " + paint(t("регион", "region blocked"), "90"),
        paint("⊘", "1;31") + " " + paint(t("блок IP", "IP blocked"), "90"),
        paint("⚡", "1;33") + " " + paint("WAF", "90"),
        paint("?", "90") + " " + paint(t("нет данных", "unknown"), "90"),
    ])
    output.extend(ansi_fit_lines([legend], width))
    return output

def main():
    import signal
    if hasattr(signal, "SIGPIPE"):
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    probe_path, width_s, color_s, lang, verbose_s, emoji_s, mask_s, geo_bd_s, att_s, fams_s, meta_json, yt_lang, ipreg_s = sys.argv[1:14]
    records = []
    with open(probe_path, encoding="utf-8") as fp:
        for line in fp:
            line = line.strip()
            if line:
                records.append(json.loads(line))
    fams = [int(x) for x in fams_s.split() if x.isdigit()] or [4]
    meta = json.loads(meta_json) if meta_json else {}
    lines = render_dashboard(
        records, width=int(width_s), color=(color_s == "1"), lang=lang,
        verbose=(verbose_s == "1"), emoji=(emoji_s == "1"), mask_ip=(mask_s == "1"),
        geoip_breakdown=(geo_bd_s == "1"), show_attention=(att_s == "1"),
        requested_families=fams, host_meta=meta, yt_lang=yt_lang, ipregion_mode=(ipreg_s == "1"),
    )
    for ln in lines:
        print(ln, flush=True)
    if verbose_s == "1" and records:
        print()
        headers = ["Сервис · метод" if lang == "ru" else "Service · method"] + [f"IPv{f}" for f in fams]
        ideal = [28] + [24] * len(fams)
        minimum = [14] + [12] * len(fams)
        tbl = Table(headers, ideal, minimum, width=int(width_s), compact=False)
        tbl.start()
        grouped = defaultdict(dict)
        for r in records:
            if r["kind"] == "service_edge_geo" and r.get("error") in ("own_region_observed", "service_no_http_response"):
                continue
            key = f"{r['label']} · {r['method']}"
            grouped[key][r["ip_version"]] = r
        for key, fmap in grouped.items():
            cells = [key]
            for f in fams:
                r = fmap.get(f)
                if not r:
                    cells.append(("—", "90"))
                    continue
                val = r.get("country") or r.get("edge_country") or r.get("node") or r.get("observed_ip") or r.get("status")
                if mask_s == "1" and r.get("observed_ip") and val == r.get("observed_ip"):
                    val = mask_ip_addr(val)
                parts = [str(val or "—")]
                if r.get("city"):
                    parts.append(str(r["city"]))
                if r.get("http_status"):
                    parts.append(str(r["http_status"]))
                if r.get("latency_ms") is not None:
                    parts.append(f"{r['latency_ms']} ms")
                if r.get("error"):
                    parts.append(str(r["error"]))
                col = "32" if r.get("country") or r.get("feature_verified") else ("31" if r.get("status") in ("region_rejected", "ip_blocked") else "33")
                cells.append((" · ".join(parts), col))
            tbl.row(cells)
        tbl.finish()

if __name__ == "__main__":
    main()
# END GENERATED REGION DASHBOARD
PYDASH
 rm -f -- "$probe_file"
 [ -z "$proxy" ] || ui_note "$(say '* Семейство выхода SOCKS или транспорта запроса не подтверждено.' '* SOCKS exit or query transport family unverified.')" "$YL"
elif [ "$services_level" = none ]; then
 row 'Сервисы' "$(say 'отключены' 'disabled')"
else
 row 'Сервисы' 'Python 3 is not installed'
fi
if [ "$ipregion_mode" = 0 ]; then
if [ "$browser" = 1 ]; then
 headr 08 'ATTENTION / BROWSER'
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
import re,sys
from pathlib import Path
from playwright.sync_api import sync_playwright
out=Path(sys.argv[1])
proxy=sys.argv[2]
sites=[
 ('google','https://www.google.com/'),
 ('google_search','https://www.google.com/search?q=weather&hl=en&pws=0'),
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
      extra=''
      if any(marker in title+' '+final for marker in ('captcha','challenge','verify you are human','just a moment','/sorry/')):
       status='challenge'
      elif any(marker in final for marker in ('/login','/signin','accounts.google.com')):
       status='auth_required'
      elif name=='google_search':
       try:
        txt=page.inner_text('body',timeout=3000)
        m=re.search(r'([^\n]{2,80})\s*[-·•|]\s*From your (?:internet|IP) address',txt,re.I)
        if m:
         status='location_observed'
         extra=' location='+m.group(1).strip()
       except Exception:
        pass
      page.screenshot(path=str(out/(name+'.png')),timeout=5000)
      code=res.status if res else 'unknown'
      print(name+'|'+status+'|HTTP='+str(code)+extra+' screenshot='+name+'.png')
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
awg_status=$(mod amneziawg)
ip6_status=$(awk -F '\t' '$1=="ipv6"{v=$2} END{print v}' "$tmp")
fw6=$(sys net.ipv6.conf.all.forwarding)
read -r checks_count unknown_services sum4 sum6 conflict_count < <(python3 - "$tmp" <<'PYSUMMARY'
import json,sys
from collections import defaultdict
groups=defaultdict(set)
for line in open(sys.argv[1]):
 parts=line.rstrip('\n').split('\t',2)
 if len(parts)<2 or parts[0]!='probe_json':continue
 r=json.loads(parts[1])
 if r['kind']=='service_region':
  codes=groups[(r['service'],r['ip_version'])]
  if r['country']:codes.add(r['country'])
def coverage(family):
 selected=[codes for (svc,f),codes in groups.items() if f==family]
 return str(sum(len(codes)==1 for codes in selected))+'/'+str(len(selected))
print(len(groups),sum(len(codes)!=1 for codes in groups.values()),coverage(4),coverage(6),sum(len(codes)>1 for codes in groups.values()))
PYSUMMARY
)

if [ "$verbose" = 1 ]; then
 row 'Региональные проверки' "$((checks_count-unknown_services))/$checks_count $(say 'регионов сервис/IP определено' 'service/family regions identified')"
 row 'Время выполнения' "$((SECONDS-started_seconds)) $(say 'с' 's')"
else
 coverage=""
 for fam in "${families[@]}"; do
  count=$sum4; [ "$fam" = 4 ] || count=$sum6
  coverage+="${coverage:+ · }IPv$fam $count"
 done
 if [ "$services_level" != none ] && [ "$checks_count" -gt 0 ]; then
  ui_kv; ui_cells "$(say 'Регионы сервисов' 'Service regions')" "" "$coverage" "$CN"
 fi
 ui_kv; ui_cells "$(say 'Время выполнения' 'Elapsed time')" "" "$((SECONDS-started_seconds)) $(say 'с' 's')" ""
 if [ "$conflict_count" != 0 ]; then
  ui_kv; ui_cells "$(say 'Расхождения маркеров' 'Conflicting markers')" "" "$conflict_count" "$YL"
 fi
fi
if [ "$awg_status" = 'not detected' ]; then
 ui_kv; ui_cells "AmneziaWG" "" "$(say 'модуль не найден' 'module not detected')" "$YL"
fi
if [ "$fw6" = 0 ] && valid 6 "$ip6_status"; then
 ui_kv; ui_cells "IPv6 VPN" "" "$(say 'внешний IPv6 есть, но IPv6 forwarding отключён' 'outbound IPv6 is available but forwarding is disabled')" "$YL"
fi
ui_close
fi
rec elapsed_seconds "$((SECONDS-started_seconds))"

bench_json=''; bench_md=''
if [ "$save_bench" = 1 ] && [ "$json" != "-" ]; then
 if [ -z "${VPS_AUDIT_OFFLINE_FIXTURE:-}" ] || [ "$bench_dir_explicit" = 1 ]; then
  run_profile_slug=$mode
  [ "$ipregion_mode" = 1 ] && run_profile_slug=ipregion
  [ "$ai_only" = 1 ] && run_profile_slug=ai
  run_family_slug=dual
  [ "$family_filter" = 4 ] && run_family_slug=ipv4
  [ "$family_filter" = 6 ] && run_family_slug=ipv6
  run_mask_slug=''
  [ "$mask_ip" = 1 ] && run_mask_slug='-masked'
  run_stamp=$(date -u '+%Y%m%d-%H%M%S')
  if mkdir -p -- "$bench_dir" 2>/dev/null; then
   bench_base="${bench_dir%/}/vps-audit-${run_stamp}-${run_profile_slug}-${run_family_slug}${run_mask_slug}"
   bench_json="${bench_base}.json"
   bench_md="${bench_base}.md"
  else
   ui_note "$(say "Не удалось создать каталог ${bench_dir}; результаты только на экране." "Could not create ${bench_dir}; screen output only.")" "$YL"
  fi
 fi
fi

if [ -n "$json" ] || [ -n "$bench_json" ] || [ "$share_mode" = 1 ]; then
 if [ -n "$json" ] && [ "$json" != "-" ] && { [ -e "$json" ] || [ -L "$json" ]; }; then echo "Файл уже существует, перезапись запрещена: $json" >&2; exit 1; fi
 if ! has python3; then echo 'Для экспорта JSON нужен Python 3' >&2; exit 3; fi
 python3 - "$tmp" "$json" "$mode" "$VERSION" "$bench_json" "$bench_md" "$mask_ip" "$lang" "$share_mode" "$ipregion_mode" "$ai_only" <<'PY' 1> >(if [ "$json" = "-" ]; then cat >&3; else cat; fi)
import os,sys,json,re
from collections import Counter
from datetime import datetime,timezone

tmp_path, json_out, profile, version, bench_json, bench_md, mask_ip_flag, lang, share_flag, ipregion_flag, ai_flag = sys.argv[1:12]
mask_ip = mask_ip_flag == '1'
ru = lang == 'ru'
share_mode = share_flag == '1'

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
def mask_addr(addr):
 if not mask_ip or not isinstance(addr, str): return addr
 if ':' in addr:
  parts = addr.split(':')
  return ':'.join(parts[:2]) + ':*:*' if len(parts) >= 2 else 'masked'
 parts = addr.split('.')
 return '.'.join(parts[:2]) + '.*.*' if len(parts) == 4 else 'masked'
with open(tmp_path, encoding='utf-8') as f:
 for line in f:
  fields=line.rstrip('\n').split('\t',2)
  if len(fields)!=3: continue
  k,v,checked=fields
  if k=='speedtest_json':
   r=json.loads(v);r.update(id='speedtest',source='Ookla CLI',checked_at_utc=checked,reason=r.get('error'))
   checks.append(r);data.setdefault('speedtest',[]).append(r);continue
  if k=='probe_json':
   r=json.loads(v)
   r.update(id=r['kind'],reason=r['error'],value=r['country'] or r['node'] or (r['observed_ip'] if r['kind']=='egress' else None))
   checks.append(r)
   if r['kind']=='service_region':
    record='|'.join([r['service'],str(r['ip_version']),r['country'] or 'unknown',r['error'] or 'service_marker',r['source']])
    data.setdefault('service_region',[]).append(record)
   continue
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

now_utc = datetime.now(timezone.utc)
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':version},
 'generated_at_utc':now_utc.isoformat(),
 'profile':profile,
 'results':data,
 'checks':checks,
 'summary':{
  'checks_total':len(checks),
  'checks_by_status':{status:sum(c['status']==status for c in checks) for status in sorted(set(c['status'] for c in checks))},
  'service_http_checks':sum(c['id'] in ('service_http','availability') for c in checks),
  'service_region_checks':sum(c['id']=='service_region' for c in checks),
  'service_regions_identified':sum(c['id']=='service_region' and c.get('country') is not None for c in checks),
  'services_tested':len({c.get('service') for c in checks if c['id']=='service_region'}),
  'service_family_pairs':len({(c.get('service'),c.get('ip_version')) for c in checks if c['id']=='service_region'}),
  'model_access_verified':False,
  'global_quality_score':None,
  'fixture_mode':any(c.get('transport')=='fixture' for c in checks)
 },
 'notes':['Unknown and unverified are not zero','HTTP status does not establish model access','CDN country is not user region','Kernel module visibility does not prove a working VPN tunnel']
}

def write_exclusive(path_str, content, mode_bits=0o600):
 fd = os.open(path_str, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode_bits)
 with os.fdopen(fd, 'w', encoding='utf-8') as f:
  f.write(content)

def build_markdown():
 mode_label = 'AI Audit' if ai_flag == '1' else 'IPRegion' if ipregion_flag == '1' else profile
 lines = [f"### VPS Audit v{version} — `{mode_label}` ({now_utc.strftime('%Y-%m-%d %H:%M UTC')})", ""]
 summary_rows = []
 if data.get('os'):
  summary_rows.append(('ОС' if ru else 'OS', str(data['os'])))
 if data.get('cpu_model'):
  cores = f" ({data['vcpu']} vCPU)" if data.get('vcpu') else ''
  summary_rows.append(('CPU', f"{data['cpu_model']}{cores}"))
 if data.get('ram'):
  summary_rows.append(('RAM', str(data['ram'])))
 if data.get('ipv4') and data.get('ipv4') != 'unavailable':
  asn4 = f" · AS{data['asn_4']} {data.get('org_4', '')}".strip() if data.get('asn_4') else ''
  summary_rows.append(('IPv4', f"`{mask_addr(data['ipv4'])}`{asn4}"))
 if data.get('ipv6') and data.get('ipv6') != 'unavailable':
  asn6 = f" · AS{data['asn_6']} {data.get('org_6', '')}".strip() if data.get('asn_6') else ''
  summary_rows.append(('IPv6', f"`{mask_addr(data['ipv6'])}`{asn6}"))
 for k, lbl in (('sysbench_1', 'CPU single'), ('aes-128-gcm', 'AES-128-GCM'), ('chacha20-poly1305', 'ChaCha20-Poly1305'),
                ('disk', 'Disk 4K'), ('download_4', 'IPv4 ↓'), ('upload_4', 'IPv4 ↑'), ('download_6', 'IPv6 ↓'), ('upload_6', 'IPv6 ↑')):
  if data.get(k) and data[k] not in ('unavailable', 'unknown'):
   summary_rows.append((lbl, str(data[k])))
 geo_countries = [c['country'] for c in checks if c.get('id') in ('geoip', 'service_region') and c.get('country')]
 if geo_countries:
  top_cc, top_n = Counter(geo_countries).most_common(1)[0]
  summary_rows.append(('Консенсус' if ru else 'Consensus', f"**{top_cc}** ({top_n}/{len(geo_countries)})"))
 if summary_rows:
  lines.append('| ' + ('Параметр' if ru else 'Parameter') + ' | ' + ('Значение' if ru else 'Value') + ' |')
  lines.append('| --- | --- |')
  for k, v in summary_rows:
   lines.append(f"| {k} | {v.replace('|', '/')} |")
  lines.append('')
 svc_map = {}
 for c in checks:
  if c.get('id') in ('service_region', 'availability'):
   lbl = c.get('label') or c.get('service')
   fam = c.get('ip_version')
   if not lbl or fam not in (4, 6):
    continue
   st = c.get('status')
   if c.get('country'):
    val = c['country']
   elif st in ('reachable', 'auth_required') and c.get('http_status'):
    val = '✓ ' + str(c['http_status'])
   elif st in ('region_rejected', 'ip_blocked'):
    val = '✕ ' + st
   elif st == 'challenge':
    val = '⚡ WAF'
   else:
    val = '—'
   svc_map.setdefault(lbl, {})[fam] = val
 if svc_map:
  fams = sorted({f for v in svc_map.values() for f in v})
  hdr = ['Сервис' if ru else 'Service'] + [f'IPv{f}' for f in fams]
  lines.append('| ' + ' | '.join(hdr) + ' |')
  lines.append('| ' + ' | '.join(['---'] * len(hdr)) + ' |')
  for lbl in list(svc_map.keys())[:40]:
   row_vals = [svc_map[lbl].get(f, '—') for f in fams]
   lines.append('| ' + lbl.replace('|', '/') + ' | ' + ' | '.join(str(x).replace('|', '/') for x in row_vals) + ' |')
  if len(svc_map) > 40:
   lines.append('')
   lines.append(f"_…{'и ещё' if ru else 'and'} {len(svc_map) - 40} {'сервисов в JSON-отчёте' if ru else 'more services in JSON report'}._")
 lines.append('')
 return '\n'.join(lines)

json_text = json.dumps(obj, indent=2, ensure_ascii=False) + '\n'
if json_out == '-':
 print(json_text, end='')
elif json_out:
 write_exclusive(json_out, json_text, 0o600)

if bench_json and bench_json != json_out:
 try:
  write_exclusive(bench_json, json_text, 0o600)
 except OSError:
  pass

md_text = ''
if bench_md or share_mode:
 md_text = build_markdown()
 if bench_md:
  try:
   write_exclusive(bench_md, md_text, 0o644)
  except OSError:
   pass
 if share_mode and json_out != '-':
  print('\n' + md_text, end='')
PY
 if [ "$json" != "-" ]; then
  if [ -n "$json" ]; then ui_note "JSON: $json" "$DM"; fi
  if [ -n "$bench_json" ] && [ -f "$bench_json" ]; then
   ui_card_title="◈ $(say 'СОХРАНЕНО В BENCH · ПОДЕЛИТЬСЯ И СРАВНИТЬ' 'SAVED TO BENCH · SHARE & COMPARE')"
   ui_start "$(say 'Файл' 'Item')" 12 10 "$(say 'Путь / Команда' 'Path / Command')" 62 18
   ui_cells "JSON" "" "$bench_json" "$CN"
   [ -f "$bench_md" ] && ui_cells "Markdown" "" "$bench_md" "$GN"
   [ -f "$bench_md" ] && ui_cells "$(say 'Копия' 'Copy')" "" "cat ${bench_md}" ""
   ui_cells "$(say 'Сравнить' 'Compare')" "" "python3 vps/compare.py ${bench_dir%/}/" ""
   ui_close
  fi
 fi
fi

