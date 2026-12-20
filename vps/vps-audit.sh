#!/usr/bin/env bash
# VPS Audit: bounded, read-only-first Linux VPS inspection.
set -u
VERSION=0.4.1
verbose=0; no_live=0; no_color=0; help_requested=0; started_seconds=$SECONDS
original_locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}"
export LC_ALL=C
mode=quick; json=; family_filter=; bind=; proxy=; browser=0; browser_dir=; lang=ru; iperf_target=
services_level=auto; interactive=auto; color_choice=auto; argv_count=$#
while [ "$#" -gt 0 ]; do
 x=$1; shift
 case "$x" in
 --quick) mode=quick;; --standard) mode=standard;; --full) mode=full;; --max) mode=max;;
 --interactive) interactive=yes;; --non-interactive) interactive=no;;
 --services=basic|--services=popular|--services=all|--services=none) services_level=${x#*=};;
 --color=auto|--color=always|--color=never) color_choice=${x#*=};;
 --color) [ "$#" -gt 0 ] || exit 2; color_choice=$1; shift; case "$color_choice" in auto|always|never) :;; *) exit 2;; esac;;
 --json) json=-;; --json=*) json=$(printf %s "$x" | cut -d= -f2-);;
 --ipv4) family_filter=4;; --ipv6) family_filter=6;;
 --lang=ru|--ru) lang=ru;; --lang=en|--en) lang=en;; --lang=auto) lang=auto;;
 --interface=*) bind=$(printf %s "$x" | cut -d= -f2-);;
 --interface) [ "$#" -gt 0 ] || exit 2; bind=$1; shift;;
 --proxy=*) proxy=$(printf %s "$x" | cut -d= -f2-);;
 --proxy) [ "$#" -gt 0 ] || exit 2; proxy=$1; shift;;
 --browser) browser=1;; --browser-dir=*) browser_dir=$(printf %s "$x" | cut -d= -f2-); browser=1;;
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
# Preserve caller locale before deterministic parsing overrides.
requested_locale=$(printf '%s' "$original_locale" | tr '[:upper:]' '[:lower:]')
if [ "$lang" = auto ]; then
 case "$requested_locale" in ru*|ru_*|ru-*) lang=ru;; *) lang=en;; esac
fi
profile_heavy(){ [ "$mode" = full ] || [ "$mode" = max ]; }
profile_at_least_standard(){ [ "$mode" != quick ]; }
if [ "$help_requested" = 1 ]; then
 if [ "$lang" = ru ]; then
  printf '%s\n' 'VPS Audit — диагностика VPS' '  Без аргументов: интерактивное меню; без TTY — быстрый тест.' '  Русский по умолчанию. --lang=en — английский; --lang=auto — по локали.' '  --verbose — подробные сведения; --no-live — без живого прогресса.'
 else
  printf '%s\n' 'VPS Audit — VPS diagnostics' '  No args: interactive TTY; non-TTY defaults to quick.' '  Russian by default; --lang=en or --lang=auto select English or locale.' '  --verbose: detailed diagnostics; --no-live: disable live progress.'
 fi
 printf '%s\n' '  --quick | --standard | --full | --max' '  --interactive | --non-interactive' '  --services=basic|popular|all|none' '  --lang=ru|en|auto  --color=auto|always|never' '  --ipv4 | --ipv6  --json[=FILE]  --no-color' '  --interface=IFACE_OR_IP  --proxy=socks5h://HOST:PORT' '  --iperf=HOST:PORT  --browser [--browser-dir=PATH]' '  --version'
 exit 0
fi
has(){ command -v "$1" >/dev/null 2>&1; }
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
'TUN access (current UID)') echo 'Доступ к TUN текущего пользователя';;
'Bandwidth') echo 'Пропускная способность';;
'Upload speed') echo 'Скорость отдачи';;
'Proxy') echo 'Прокси';;
'Interface') echo 'Интерфейс';;
'Browser') echo 'Браузер';;
'Browser '*) echo "Браузер ${1#Browser }";;
'Sysbench '*' thread(s)') echo "Sysbench · $(printf '%s' "$1" | awk '{print $2}') поток(ов)";;
IPv[46]' reverse DNS (PTR)') echo "${1:0:4} · обратный DNS (PTR)";;
IPv[46]' BGP origin') echo "${1:0:4} · BGP / ASN";;
IPv[46]' upload') echo "${1:0:4} · отдача";;
IPv[46]' TCP upload') echo "${1:0:4} · TCP отдача";;
IPv[46]' TCP download') echo "${1:0:4} · TCP приём";;
IPv[46]' UDP upload') echo "${1:0:4} · UDP отдача";;
IPv[46]' iperf3 upload') echo "${1:0:4} · iperf3 отдача";;
IPv[46]' iperf3 download') echo "${1:0:4} · iperf3 приём";;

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
 'Сетевые контрольные точки') printf '%s\n' 'Connectivity endpoints';;
 'Версия модуля '*) printf 'Module version %s\n' "${1#Версия модуля }";;
 'Версия '*) printf 'Version %s\n' "${1#Версия }";;
 'Версия') printf '%s\n' 'Version';;
 *) printf '%s\n' "$1";; esac; }
value_ru(){ case "$1" in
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
 ((UI_COLS>112)) && UI_COLS=112
 return 0
}
ui_colors(){
 CY= GN= YL= RD= DM= B= R= CN= MG=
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
ui_note(){
 local value width
 value=$(ui_clean "$1"); width=$((UI_COLS-2))
 while [ -n "$value" ]; do
  ui_chunk "$value" "$width"
  printf '  %s%s%s\n' "${2:-}" "$CHUNK" "$R"
  value=${value:${#CHUNK}}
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
 CHUNK_WIDTH=$w
}
ui_table=0
ui_close(){
 if [ "$ui_table" -eq 1 ] && [ "$ui_vertical" -eq 0 ]; then ui_rule '└' '┴' '┘'; fi
 ui_table=0
}
ui_rule(){
 local i k
 printf '%s%s' "$DM" "$1"
 for ((i=0;i<${#ui_widths[@]};i++)); do
  ((i==0)) || printf '%s' "$2"
  ui_repeat '─' "$((ui_widths[i]+2))"
 done
 printf '%s%s\n' "$3" "$R"
}
ui_start(){
 # header, ideal width, minimum width triples.
 ui_close
 ui_headers=(); ui_widths=(); ui_minimum=()
 local i sum=0 minimum=0 largest=0 best delta
 while (($#)); do
  ui_headers+=("$1"); ui_widths+=("$2"); ui_minimum+=("$3"); shift 3
 done
 local sep=$((3*(${#ui_headers[@]}-1)+4))
 for ((i=0;i<${#ui_headers[@]};i++)); do
  sum=$((sum+ui_widths[i])); minimum=$((minimum+ui_minimum[i]))
  ((ui_widths[i]>ui_widths[largest])) && largest=$i
 done
 ui_vertical=0; ui_table=1
 if ((minimum+sep>UI_COLS)); then ui_vertical=1; return 0; fi
 while ((sum+sep>UI_COLS)); do
  best=0; delta=-1
  for ((i=0;i<${#ui_widths[@]};i++)); do
   if ((ui_widths[i]-ui_minimum[i]>delta)); then best=$i; delta=$((ui_widths[i]-ui_minimum[i])); fi
  done
  ui_widths[best]=$((ui_widths[best]-1)); sum=$((sum-1))
 done
 ui_widths[largest]=$((ui_widths[largest]+UI_COLS-sum-sep))
 ui_rule '┌' '┬' '┐'
 local args=(); for i in "${ui_headers[@]}"; do args+=("$i" "$CY"); done
 ui_cells "${args[@]}"
 ui_rule '├' '┼' '┤'
}
ui_cells(){
 local vals=() colors=() i more=1 value
 while (($#)); do vals+=("$(ui_clean "$1")"); colors+=("$2"); shift 2; done
 if ((ui_vertical)); then
  for ((i=0;i<${#vals[@]};i++)); do ui_note "${ui_headers[i]}: ${vals[i]}" "${colors[i]}"; done
  printf '%s%s%s\n' "$DM" "$(ui_repeat '─' "$UI_COLS")" "$R"
  return 0
 fi
 while ((more)); do
  more=0
  printf '%s│ %s' "$DM" "$R"
  for ((i=0;i<${#vals[@]};i++)); do
   ((i==0)) || printf '%s │ %s' "$DM" "$R"
   ui_chunk "${vals[i]}" "${ui_widths[i]}"
   printf '%s%s%*s%s' "${colors[i]}" "$CHUNK" "$((ui_widths[i]-CHUNK_WIDTH))" '' "$R"
   vals[i]=${vals[i]:${#CHUNK}}
   [ -z "${vals[i]}" ] || more=1
  done
  printf '%s │%s\n' "$DM" "$R"
 done
}
ui_kv(){
 [ "$ui_table" -eq 1 ] || ui_start "$(say 'Параметр' 'Parameter')" 30 14 "$(say 'Значение' 'Value')" 48 12
}
ui_banner(){
 printf '%s  VPS  /  Audit  •  v%s%s\n' "$CY" "$VERSION" "$R"
 local n=$((UI_COLS-4)); ((n>60)) && n=60
 printf '  %s%s%s\n' "$CN" "$(ui_repeat '━' "$n")" "$R"
}
ui_heading(){
 ui_close
 printf '\n'
 ui_note "━━  $1" "$CY"
 printf '%s%s%s\n' "$DM" "$(ui_repeat '─' "$UI_COLS")" "$R"
}
headr(){
 local n=$1 title=$2
 if [ "$lang" = ru ]; then title=$(title_ru "$n" "$title"); fi
 ui_heading "${title^^}"
}
row(){
 local label=$1 val=$2 original=$2 color= mark=
 if [ "$lang" = ru ]; then label=$(label_ru "$label"); val=$(value_ru "$val"); else label=$(label_en "$label"); fi
 case "$original" in
  loaded|enabled|reachable|device_accessible|present) color=$GN; mark='✓ ';;
  available) color=$CN; mark='○ ';;
  ''|unknown|unavailable|not_detected|'not detected'|*unknown*|*unavailable*|*skipped*|*missing*|*403*|*401*|*429*|unknown_or_denied) color=$YL; mark='— ';;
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
 ui_close
 ((UI_COLS>=75)) && n=2
 ((UI_COLS>=106)) && n=3
 for ((i=0;i<n;i++)); do headers+=("$(say "$([ "$kind" = module ] && echo 'Модуль' || echo 'Утилита')" "$([ "$kind" = module ] && echo 'Module' || echo 'Tool')")" 23 14 "$(say 'Статус' 'Status')" 7 6); done
 ui_start "${headers[@]}"
 for m in $names; do
  if [ "$kind" = module ]; then status=$(mod "$m"); else if has "$m"; then status=available; else status=not_detected; fi; fi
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
 local active=$1 i label detail color marker rest chunk
 shift
 local options=("$@")
 for ((i=0;i<${#options[@]};i++)); do
  IFS='|' read -r label detail color <<< "${options[i]}"
  marker=' '; [ "$((i+1))" != "$active" ] || marker=›
  case "$color" in green) color=$GN;; cyan) color=$CN;; magenta) color=$MG;; yellow) color=$YL;; *) color=;; esac
  ui_chunk "$label" "$((UI_COLS-7))"
  printf '  %s%s %2d.%s %s%s%s
' "$CY" "$marker" "$((i+1))" "$R" "$color" "$CHUNK" "$R"
  rest=${label:${#CHUNK}}
  while [ -n "$rest" ]; do
   ui_chunk "$rest" "$((UI_COLS-7))"
   printf '       %s%s%s
' "$color" "$CHUNK" "$R"
   rest=${rest:${#CHUNK}}
  done
  rest=$detail
  while [ -n "$rest" ]; do
   ui_chunk "$rest" "$((UI_COLS-7))"
   printf '       %s%s%s
' "$DM" "$CHUNK" "$R"
   rest=${rest:${#CHUNK}}
  done
 done
}
choose_tty(){
 local heading=$1 default=$2 answer key old suffix active=$2 rows lines rendered help line
 shift 2
 local options=("$@")
 printf '
%s%s%s
' "$CY" "$heading" "$R" >&9
 rendered=$(menu_lines "$active" "${options[@]}")
 rows=$(printf '%s
' "$rendered" | wc -l)
 lines=$(tput lines 2>/dev/null || echo 24)
 [[ "$lines" =~ ^[0-9]+$ ]] || lines=24
 # Bash read -n/-s temporarily sets the tty mode and restores it on return.
 # Use arrow selection only if the full menu fits, like MTS.
 if [ -t 9 ] && [ -n "$CY" ] && [ "${TERM:-}" != dumb ] && ((UI_COLS>=59 && rows+2<lines)); then
  help=$(say '↑/↓ или цифра · Enter — выбрать · b — назад · q — выход' '↑/↓ or digit · Enter — select · b — back · q — exit')
  printf '%s
  %s%s%s
' "$rendered" "$DM" "$help" "$R" >&9
  while :; do
   IFS= read -rsn1 -u 9 key || return 130
   old=$active
   case "$key" in
    ''|$'
') REPLY=$active; printf '  %s✓%s %s
' "$GN" "$R" "${options[active-1]%%|*}" >&9; return 0;;
    q|Q|$'\004') return 130;;
    b|B) return 10;;
    j|J) active=$((active%${#options[@]}+1));;
    k|K) active=$(((active+${#options[@]}-2)%${#options[@]}+1));;
    [1-9]) ((key<=${#options[@]})) && active=$key;;
    $'\033')
     suffix=; IFS= read -rsn2 -t 0.15 -u 9 suffix || true
     case "$suffix" in '[A') active=$(((active+${#options[@]}-2)%${#options[@]}+1));; '[B') active=$((active%${#options[@]}+1));; '') return 10;; esac;;
   esac
   if ((old!=active)); then
    # Same row count for every selected option; clear only the menu area.
    printf '\033[%dA
' "$((rows+1))" >&9
    while IFS= read -r line; do printf '\033[2K%s
' "$line" >&9; done < <(menu_lines "$active" "${options[@]}")
    printf '\033[2K  %s%s%s
' "$DM" "$help" "$R" >&9
   fi
  done
 fi
 printf '%s
' "$rendered" >&9
 while :; do
  printf '  %s%s [%s]%s: ' "$B" "$(say 'Выбор' 'Select')" "$default" "$R" >&9
  IFS= read -r answer <&9 || return 130
  answer=${answer:-$default}
  case "$answer" in q|Q|quit|exit|й|Й|выход) return 130;; b|B|back|назад) return 10;; esac
  if [[ "$answer" =~ ^[1-9]$ ]] && ((answer<=${#options[@]})); then REPLY=$answer; return 0; fi
  printf '  %s%s%s
' "$YL" "$(say 'Неверный выбор. Повторите.' 'Invalid selection. Try again.')" "$R" >&9
 done
}
run_wizard(){
 exec 9<>/dev/tty || return 2
 ui_banner >&9
 ui_note "$(say 'Enter — рекомендуемый вариант · b — назад · q — выход' 'Enter — recommended option · b — back · q — exit')" "$DM" >&9
 local step=1 rc profile_default=2 family_default=1 service_default=2
 while :; do
  rc=0
  case "$step" in
   1)
    choose_tty "$(say '01 / УРОВЕНЬ ТЕСТИРОВАНИЯ' '01 / TEST PROFILE')" "$profile_default" \
      "$(say 'I   ■□□□  Быстрый|Обзор без нагрузочных тестов' 'I   ■□□□  Quick|Inventory without load')|green" \
      "$(say 'II  ■■□□  Обычный|Расширенные сервисы, без fio (рекомендуется)' 'II  ■■□□  Standard|Wider services, no fio (recommended)')|cyan" \
      "$(say 'III ■■■□  Полный|CPU, криптография, диск, сеть и репутация' 'III ■■■□  Full|CPU, crypto, disk, network and reputation')|magenta" \
      "$(say 'IV  ■■■■  Максимальный|Увеличенные лимиты и полный каталог' 'IV  ■■■■  Maximum|Higher limits and whole catalog')|yellow" || rc=$?
    if ((rc==0)); then profile_default=$REPLY; case "$REPLY" in 1) mode=quick;;2) mode=standard;;3) mode=full;;4) mode=max;; esac; fi;;
   2)
    choose_tty "$(say '02 / СЕМЕЙСТВО IP' '02 / IP FAMILY')" "$family_default" 'IPv4 + IPv6' "$(say 'Только IPv4' 'IPv4 only')" "$(say 'Только IPv6' 'IPv6 only')" || rc=$?
    if ((rc==0)); then family_default=$REPLY; case "$REPLY" in 1) family_filter=;;2) family_filter=4;;3) family_filter=6;; esac; fi;;
   3)
    choose_tty "$(say '03 / СЕРВИСЫ' '03 / SERVICES')" "$service_default" \
      "$(say 'Базовые|Google, ChatGPT, Claude, Gemini, YouTube' 'Basic|Google, ChatGPT, Claude, Gemini, YouTube')" \
      "$(say 'Популярные|Netflix, Disney+, Spotify, Twitch и другие' 'Popular|Netflix, Disney+, Spotify, Twitch and others')" \
      "$(say 'Все|Расширенный каталог' 'All|Extended catalog')" "$(say 'Без сервисов|Только системные проверки' 'None|System checks only')" || rc=$?
    if ((rc==0)); then service_default=$REPLY; case "$REPLY" in 1) services_level=basic;;2) services_level=popular;;3) services_level=all;;4) services_level=none;; esac; fi;;
   4)
    if profile_heavy; then
     choose_tty "$(say '04 / НАСТРОЙКИ НАГРУЗКИ' '04 / LOAD SETTINGS')" 1 \
      "$(say 'Рекомендованные пределы' 'Profile limits')" "$(say 'Обычный режим' 'Standard profile')" "$(say 'Только обзор' 'Inventory only')" || rc=$?
     if ((rc==0)); then case "$REPLY" in 2) mode=standard; profile_default=2;;3) mode=quick; profile_default=1;; esac; fi
    fi;;
   5)
    printf '\n' >&9
    ui_start "$(say 'Параметр' 'Parameter')" 25 14 "$(say 'Значение' 'Value')" 30 12 >&9
    ui_cells "$(say 'Режим' 'Profile')" "" "$(profile_name)" "$CN" >&9
    ui_cells "IP" "" "IPv${family_filter:-4 + IPv6}" "" >&9
    ui_cells "$(say 'Сервисы' 'Services')" "" "$(services_name)" "" >&9
    ui_close >&9
    choose_tty "$(say '05 / ГОТОВО К ЗАПУСКУ' '05 / READY TO START')" 1 "$(say 'Запустить' 'Start')||green" "$(say 'Отмена' 'Cancel')" || rc=$?
    if ((rc==0)); then [ "$REPLY" = 1 ] || return 130; break; fi;;
  esac
  case "$rc" in
   0) step=$((step+1));;
   10) ((step>1)) && step=$((step-1)); if ((step==4)) && ! profile_heavy; then step=3; fi;;
   *) return "$rc";;
  esac
 done
 exec 9>&-
}
profile_name(){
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
 case "$mode" in quick) services_level=basic;;standard) services_level=popular;;*) services_level=all;; esac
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
curlopts=()
[ -n "$bind" ] && curlopts+=(--interface "$bind")
[ -n "$proxy" ] && curlopts+=(--proxy "$proxy")
curl_probe(){ command curl "${curlopts[@]}" "$@"; }
selected(){ [ -z "$family_filter" ] || [ "$family_filter" = "$1" ]; }
ui_columns
ui_colors

sys(){ sysctl -n "$1" 2>/dev/null || echo unknown; }
mod(){ if [ -d "/sys/module/$1" ]; then echo loaded; elif has modinfo && modinfo "$1" >/dev/null 2>&1; then echo available; else echo 'not detected'; fi; }
ipcheck(){ curl_probe "-$1" -fsSL --connect-timeout 3 --max-time 6 "https://api$1.ipify.org" 2>/dev/null | tr -d '\r\n' || true; }
valid(){ if [ "$1" = 4 ]; then [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; else [[ "$2" == *:* ]]; fi; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> "$tmp"; }
fio_size=128M; fio_seconds=6; fio_min_kib=300000; bench_seconds=4; crypto_seconds=2; dl_bytes=25000000; up_mib=10
if [ "$mode" = max ]; then
 fio_size=256M; fio_seconds=10; fio_min_kib=450000; bench_seconds=8; crypto_seconds=4; dl_bytes=100000000; up_mib=20
fi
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
 ui_note "$(profile_name) · IPv${family_filter:-4 + IPv6} · $(say 'Сервисы' 'Services'): $(services_name)" "$profile_color"
 ui_note "$(date -u '+%F %T UTC')" "$DM"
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
rec cpu_flags_entropy "$(cpu_group 'rdrand rdseed vmx svm hypervisor')"
if [ "$verbose" = 1 ]; then row 'CPU vector features' "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"
row 'CPU entropy & virtualization' "$(cpu_group 'rdrand rdseed vmx svm hypervisor')"; fi
rec cpu_flags_crypto "$(cpu_group 'aes pclmulqdq vpclmulqdq vaes sha_ni sha1 sha2 sha3 sha512 pmull crc32')"
rec cpu_flags_vector "$(cpu_group 'sse4_1 sse4_2 ssse3 avx avx2 avx512f asimd sve sve2 fma bmi1 bmi2')"

if has lscpu; then
 freq=$(lscpu 2>/dev/null | awk -F: '/^CPU max MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}')
 if [ -z "$freq" ]; then freq=$(lscpu 2>/dev/null | awk -F: '/^CPU MHz:/{gsub(/^[ ]+/,"",$2);print $2;exit}'); fi
 [ -n "$freq" ] && row 'Частота CPU (видимая)' "$freq $(say МГц MHz)"
fi
if has dmidecode && [ "$(id -u)" -eq 0 ]; then
 ddr=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Type: (DDR[345]|LPDDR[345])/ {gsub(/^ +/,"",$2);print $2;exit}')
 speed=$(dmidecode -t 17 2>/dev/null | awk -F: '/^[[:space:]]*Configured Memory Speed:/ {gsub(/^ +/,"",$2);print $2;exit}')
 if [ -n "$ddr" ]; then row 'Память (данные DMI)' "$ddr / $speed ($(say "данные гостевой ОС" "guest-visible"))"; fi
fi
up=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
if [[ "$up" =~ ^[0-9]+$ ]]; then
 row 'Uptime' "$((up/86400)) $(say 'д' 'd') $((up%86400/3600)) $(say 'ч' 'h') $((up%3600/60)) $(say 'мин' 'min')"
else row 'Uptime' unknown; fi
row 'Architecture' "$(uname -m)"
row 'Swap total' "$(awk '/SwapTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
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
 while IFS= read -r dev; do [ -z "$dev" ] || row "$(say 'Накопитель' 'Disk')" "$dev"; done < <(lsblk -dn -o NAME,SIZE,ROTA,MODEL 2>/dev/null | head -5)
fi
row "$(say 'Файловая система' 'Filesystem')" "$(df -hT / 2>/dev/null | tail -1 | awk '{printf "%s / %s", $2,$5}')"
has free && row 'Доступно ОЗУ' "$(free -h | awk '/^Mem:/ {print $7}')"
if has ip && has ethtool; then
 nic=$(ip -4 route show default 2>/dev/null | awk 'NR==1 {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1);exit}}')
 if [ -n "$nic" ]; then
  driver=$(ethtool -i "$nic" 2>/dev/null | awk -F: '/^driver:/ {gsub(/^ +/,"",$2);print $2}')
  [ -n "$driver" ] || driver=unknown
  row 'Сетевой адаптер' "$nic / $driver"
  rec nic_driver "$driver"
 fi
fi
ui_close
ui_note "$(say 'QEMU/VirtIO и ROTA не подтверждают физический HDD/SSD.' 'QEMU/VirtIO and ROTA do not identify the physical HDD/SSD.')" "$DM"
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
else ui_note "$(say 'Тест диска доступен в --full и --max.' 'Disk benchmark is available with --full and --max.')" "$DM"; fi
headr 03 'VPN / KERNEL FEATURES'
ui_note "$(say '✓ загружен · ○ доступен · — не обнаружен' '✓ loaded · ○ available · — not detected')" "$DM"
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
if [ -r "$kernel_conf" ]; then
 for flag in CONFIG_WIREGUARD CONFIG_CRYPTO_CHACHA20 CONFIG_CRYPTO_POLY1305 CONFIG_TUN CONFIG_NF_TABLES CONFIG_NF_CONNTRACK CONFIG_NETFILTER_XT_TARGET_TPROXY CONFIG_XFRM CONFIG_INET_ESP CONFIG_IPV6 CONFIG_TCP_CONG_BBR CONFIG_NET_SCH_CAKE CONFIG_TLS CONFIG_VIRTIO_NET; do
  setting=$(grep -m1 "^$flag=" "$kernel_conf" | cut -d= -f2)
  [ -n "$setting" ] || setting=unknown
  [ "$verbose" = 0 ] || row "$flag" "$setting"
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
   speed=$(awk '{printf "%.0f",$NF/1000}' <<< "$raw"); row "$algo" "$speed $(say "МБ/с" "MB/s")"; rec "$algo" "$speed"
  else row "$algo" unavailable; fi
 else [ "$verbose" = 0 ] || row "$algo" 'skipped (--full)'; fi
done
if ! profile_heavy && [ "$verbose" = 0 ]; then
 ui_close
 ui_note "$(say 'CPU и криптографические бенчмарки доступны в --full и --max.' 'CPU and crypto benchmarks are available with --full and --max.')" "$DM"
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
  [[ "$geo" =~ ^[A-Z]{2}$ ]] || geo=unknown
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
      row "IPv$family PeeringDB" "$info_type ($(say "самоописание оператора" "operator self-description"))"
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
 else row "IPv$family outbound" 'unavailable or probe failed'; rec "ipv$family" unavailable; fi
 if has ip; then
  target=1.1.1.1; [ "$family" = 6 ] && target=2606:4700:4700::1111
  route=$(ip "-$family" route get "$target" 2>/dev/null | head -1)
  [ "$verbose" = 0 ] || row "IPv$family route" "$route"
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
 ui_start IP 7 4 "$(say 'Адрес / DNS' 'Address / DNS')" 32 14 "$(say 'RTT, мс' 'RTT (ms)')" 13 7 "$(say 'Потери' 'Loss')" 11 6
 for target in '4 1.1.1.1' '4 8.8.8.8' '6 2606:4700:4700::1111'; do
  read -r fam host <<< "$target"
  selected "$fam" || continue
  pingbind=(); [ -n "$bind" ] && pingbind=(-I "$bind")
  result=$(ping "-$fam" "${pingbind[@]}" -n -c 3 -W 1 -w 4 "$host" 2>/dev/null || true)
  loss=$(awk '/packet loss/{for(i=1;i<=NF;i++) if($i=="packet") print $(i-1)}' <<< "$result" | tail -1)
  avg=$(awk -F/ '/^rtt|^round-trip/ {print $5}' <<< "$result")
  ui_cells "IPv$fam" "" "$host" "" "${avg:-—}" "$([ -n "$avg" ] || printf '%s' "$YL")" "${loss:-—}" "$([ -n "$loss" ] || printf '%s' "$YL")"
  rec "ping_rtt_$fam-$host" "${avg:-unknown}"
  rec "ping_loss_$fam-$host" "${loss:-unknown}"
 done
 ui_close
fi
if profile_heavy && has curl; then
 declare -A dl=() ul=()
 ui_note "$(say 'HTTP: Cloudflare, короткий тест, не эквивалент iPerf3.' 'HTTP: Cloudflare, short burst, not equivalent to iPerf3.')" "$DM"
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
    read -r status speed bytes <<< "$answer"
    if [[ "$status" =~ ^2[0-9][0-9]$ ]] && [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
     mbps=$(awk -v v="$speed" 'BEGIN{printf "%.1f",v*8/1000000}')
     ul[$fam]=$mbps; rec "upload_$fam" "$mbps"
    else ul[$fam]='—'; fi
   done
  fi
  rm -f -- "$payload"
 fi
 ui_start IP 7 4 "$(say '↑ Мбит/с' '↑ Mbps')" 12 8 "$(say '↓ Мбит/с' '↓ Mbps')" 12 8 "$(say 'Лимит ↑ / ↓' 'Limit ↑ / ↓')" 23 12
 for fam in "${families[@]}"; do
  upload=${ul[$fam]:-—}; download=${dl[$fam]:-—}
  up_color=$GN; down_color=$CN
  [ "$upload" != '—' ] || up_color=$YL
  [ "$download" != '—' ] || down_color=$YL
  ui_cells "IPv$fam" "" "$upload" "$up_color" "$download" "$down_color" "$up_mib MiB / $((dl_bytes/1000000)) MB" ""
 done
 ui_close
else ui_note "$(say 'Тест скорости доступен в --full и --max.' 'Throughput test is available with --full and --max.')" "$DM"; fi
if [ -n "$iperf_target" ]; then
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
  row 'Сетевые контрольные точки' "$healthy/$checked $(say "HTTP-ответов совпали с ожидаемыми (не доказательство доступа)" "expected HTTP responses (not proof of access)")"
fi
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
ui_close
ui_note "$(say 'Репутация: глобальный рейтинг не рассчитывается.' 'Reputation: no global score is calculated.')" "$DM"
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
if [ "$services_level" != none ] && has curl; then
 catalog='google youtube chatgpt claude gemini'
 if [ "$services_level" = popular ] || [ "$services_level" = all ]; then
  catalog="$catalog netflix disney spotify twitch reddit tiktok apple steam microsoft jetbrains ookla playstation"
 fi
 if [ "$services_level" = all ]; then
  catalog="$catalog primevideo hulu max youtube_premium google_search amazon grok qwen"
 fi
 if [ -n "$proxy" ]; then
  row 'SOCKS5h' "$(say 'Семейство выходного IP определяется прокси; IPv4/IPv6 в таблице не подтверждены' 'The proxy selects the exit family; IPv4/IPv6 in the table are unverified')"
 fi
 svc_headers=("$(say 'Сервис' 'Service')" 27 14)
 for fam in "${families[@]}"; do svc_headers+=("IPv$fam" 12 7); done
 ui_start "${svc_headers[@]}"
 total_services=0; for svc in $catalog; do total_services=$((total_services+1)); done
 svc_idx=0
 for svc in $catalog; do
  svc_idx=$((svc_idx+1))
  filled=$(((svc_idx-1)*8/total_services))
  bar="$(ui_repeat █ "$filled")$(ui_repeat ░ "$((8-filled))")"
  ui_progress "$bar $svc_idx/$total_services · $(((svc_idx-1)*100/total_services))% · $(region_label "$svc")"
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
  ui_clear
  cells=("$(region_label "$svc")" "")
  for fam in "${families[@]}"; do
   value=$r4; [ "$fam" = 4 ] || value=$r6
   if [[ "$value" =~ ^[A-Z]{2}$ ]]; then cells+=("✓ $value" "$GN"); else cells+=("—" "$YL"); fi
  done
  ui_cells "${cells[@]}"
 done
 ui_close
 ui_note "$( [ "$lang" = ru ] && echo 'Страна из ответа сервиса; отсутствие не означает блокировку.' || echo 'Service-provided country only; missing does not prove a block.' )" "$DM"
elif [ "$services_level" = none ]; then
 row 'Сервисы' "$(say 'отключены' 'disabled')"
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
 ui_note "$(say 'Браузерный тест не запрошен (--browser).' 'Browser test not requested (--browser).')" "$DM"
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
checks_count=$(awk -F '\t' '$1=="service_region"{n++} END{print n+0}' "$tmp")
unknown_services=$(awk -F '\t' '$1=="service_region" && $2 ~ /[|]unknown[|]/{n++} END{print n+0}' "$tmp")
if [ "$verbose" = 1 ]; then
 row 'Региональные проверки' "$((checks_count-unknown_services))/$checks_count $(say 'стран определено' 'countries identified')"
 row 'Время выполнения' "$((SECONDS-started_seconds)) $(say 'с' 's')"
 ui_close
else
 ui_note "$((checks_count-unknown_services))/$checks_count $(say 'стран определено' 'countries identified') · $((SECONDS-started_seconds)) $(say 'с' 's')" "$CN"
fi
if [ "$awg_status" = 'not detected' ]; then
 ui_note "$(say 'AmneziaWG: модуль не обнаружен; это не доказывает несовместимость ядра.' 'AmneziaWG: module not detected; kernel compatibility is not established.')" "$YL"
fi
if [ "$fw6" = 0 ] && valid 6 "$ip6_status"; then
 ui_note "$(say 'IPv6 VPN: внешний IPv6 есть, но IPv6 forwarding отключён.' 'IPv6 VPN: outbound IPv6 is available but forwarding is disabled.')" "$YL"
fi
ui_note "$(say 'Модуль ядра не означает рабочий VPN. Страна сервиса не подтверждает доступ к аккаунту.' 'A kernel module does not prove a working VPN. A country marker does not prove account access.')" "$DM"
ui_note "$(say 'Перед публикацией отчёта скройте IP и сетевые сведения.' 'Remove IP addresses and network details before sharing the report.')" "$DM"
rec elapsed_seconds "$((SECONDS-started_seconds))"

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
 'tool':{'name':'VPS Audit','version':'0.4.1'},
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
 if [ "$json" = "-" ]; then :; else ui_note "JSON: $json" "$DM"; fi
fi
