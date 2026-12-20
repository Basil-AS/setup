#!/usr/bin/env bash
# VPS Audit: bounded, read-only-first Linux VPS inspection.
set -u
VERSION=0.8.0
verbose=0; no_live=0; no_color=0; help_requested=0; started_seconds=$SECONDS
original_locale="${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}"
export LC_ALL=C
mode=quick; json=; family_filter=; bind=; proxy=; browser=0; browser_dir=; lang=ru; iperf_target=; speedtest_region=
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
 --ipv4|-4) family_filter=4;; --ipv6|-6) family_filter=6;; --both) family_filter=;;
 --lang=ru|--ru) lang=ru;; --lang=en|--en) lang=en;; --lang=auto) lang=auto;;
 --interface=*) bind=$(printf %s "$x" | cut -d= -f2-);;
 --interface) [ "$#" -gt 0 ] || exit 2; bind=$1; shift;;
 --proxy=*) proxy=$(printf %s "$x" | cut -d= -f2-);;
 --proxy) [ "$#" -gt 0 ] || exit 2; proxy=$1; shift;;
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
 printf '%s\n' '  --quick | --standard | --full | --max' '  --interactive | --non-interactive' '  --services=basic|popular|all|none' '  --lang=ru|en|auto  --color=auto|always|never' '  -4/--ipv4 | -6/--ipv6 | --both  --json[=FILE]  --no-color' '  --interface=IFACE_OR_IP  --proxy=socks5h://HOST:PORT' '  --iperf=HOST:PORT  --browser [--browser-dir=PATH]' '  --speedtest=ru|world|all (Ookla CLI)' '  --version'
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
'Hypervisor') echo 'Виртуализация';;
'CPU') echo 'Модель процессора (видимая)';;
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
 CHUNK_WIDTH=$w
}
# Buffer a table until its section closes; use the exact same Python renderer
# as MTS, without a runtime dependency on repository files.
ui_table=0
ui_file=
ui_close(){
 [ "$ui_table" -eq 1 ] || return 0
 ui_table=0
 local color=0
 [ -z "$R" ] || color=1
 python3 - "$UI_COLS" "$color" "$ui_file" "$verbose" "${ui_spec[@]}" <<'PYUI'
import sys
# BEGIN GENERATED TERMINAL UI
# Shared terminal renderer (embedded into both standalone tools).
import re, unicodedata

def clean_cell(value):
    return "".join(c for c in str(value) if c=="\n" or unicodedata.category(c) not in ("Cc","Cf","Cs"))

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR else s

def visible_width(value):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in value)

def pad(value, width, align="left"):
    spaces = " " * max(0, width-visible_width(value))
    return spaces+value if align == "right" else value+spaces

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский":"П.-Камчатский","Санкт-Петербург":"С.-Петербург", "Южно-Сахалинск":"Ю.-Сахалинск"}
    if visible_width(name)<=width:
        return name
    compact=aliases.get(name,name)
    if visible_width(compact)>width:
        compact={"Санкт-Петербург":"С.-Пб","Петропавловск-Камчатский":"П.-Камч.",
                 "Южно-Сахалинск":"Ю.-Сах.", "Saint Petersburg":"St Petersburg",
                 "Petropavlovsk-Kamchatsky":"P.-Kamch.", "Yuzhno-Sakhalinsk":"Y.-Sakhalinsk"}.get(name,compact)
    return compact

def wrap_cell(value, width):
    """Prefer whitespace boundaries, breaking tokens only when they cannot fit."""
    width=max(1,width)
    result=[]
    for paragraph in clean_cell(value).split("\n"):
        line=""
        for token in re.findall(r"\S+| +",paragraph):
            if token.isspace():
                if line: line+=token
                continue
            if line and visible_width(line+token)>width:
                result.append(line.rstrip())
                line=""
            while visible_width(token)>width:
                part=""
                for c in token:
                    if part and visible_width(part+c)>width: break
                    part+=c
                if line: result.append(line.rstrip());line=""
                result.append(part)
                token=token[len(part):]
            line+=token
        if line or not paragraph: result.append(line.rstrip())
    return result or [""]

def record_field(label,value,width=None,color=""):
    """Keep long identifiers/addresses on the next full-width line when needed."""
    width=WIDTH if width is None else width
    label=clean_cell(tr(label)); value=clean_cell(tr(value))
    prefix=label+": " if label else ""
    if visible_width(prefix+value)<=width and "\n" not in value:
        return [paint(prefix,"90")+(paint(value,color) if color else value)]
    result=[paint(x,"90") for x in wrap_cell(label,width)] if label else []
    indent="" if any(visible_width(token)>width-2 for token in value.split()) else "  "
    for part in wrap_cell(value,max(1,width-len(indent))):
        result.append(indent+(paint(part,color) if color else part))
    return result

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("▌ "+tr(title),WIDTH):
        print(paint(chunk, "1;36"))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers)!=len(ideal) or len(headers)!=len(minimum) or any(m<1 or i<m for i,m in zip(ideal,minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        if compact and len(headers)==2 and headers[0] in ("Параметр","Parameter"):
            self.widths[0]=max(minimum[0],min(24,self.widths[0]))
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact=compact
        self.key_value=compact and len(headers)==2 and headers[0] in ("Параметр","Parameter")
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator)*(len(headers)-1)+(0 if compact else 4)
        self.vertical = sum(minimum)+sep_width > self.limit
        while not self.vertical and sum(self.widths)+sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i:self.widths[i]-minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not self.compact:
            extra = self.limit - sum(self.widths)-sep_width
            flexible = max(range(len(headers)),key=lambda i:ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths)+sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left=="├":
                    return
            else:
                print(paint(left+middle.join("─"*(w+2) for w in self.widths)+right, "90"), flush=True)

    def start(self):
        if not self.vertical and not self.key_value:
            self.rule("┌","┬","┐")
            self.row([(h,"1;90" if self.compact else "1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])),c[1]) if isinstance(c,tuple) else (clean_cell(tr(c)),"") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.compact and self.key_value:
            label, value=values[0][0], values[1][0]
            color=values[1][1]
            values[0]=(label,"90")
            if (self.vertical or visible_width(label)>self.widths[0]
                    or any(visible_width(token)>self.widths[1] for token in value.split())):
                return record_field(label,value,self.limit,color)
        if self.compact and (self.vertical or any(
                any(visible_width(token)>w for token in value.split())
                for (value,_),w in zip(values,self.widths))):
            return [chunk for header,(value,color) in zip(self.headers,values)
                    if value for chunk in record_field(header,value,self.limit,color)]
        if self.vertical:
            return [paint(chunk,color) if color else chunk
                    for header,(value,color) in zip(self.headers,values)
                    for chunk in wrap_cell(header+": "+str(value), self.limit)]
        result = []
        def fit(value,w,h,i):
            value = compact_city(value,w) if h in ("Город","Лучший регион") else value
            if i in self.right and visible_width(str(value))>w and re.fullmatch(r"[0-9 ]+(?:,[0-9]+)?%?",str(value)):
                plain = str(value).replace(" ","")
                if len(plain)<=w:
                    return plain
                suffix = "%" if plain.endswith("%") else ""
                return f"{float(plain.rstrip('%').replace(',','.')):.1e}"+suffix
            return value
        chunks = [wrap_cell(fit(value,w,h,i),w)
                  for i,((value,_),w,h) in enumerate(zip(values,self.widths,self.headers))]
        for idx in range(max(map(len,chunks))):
            fields = []
            for j,(parts,w,(_,color)) in enumerate(zip(chunks,self.widths,values)):
                value = pad(parts[idx] if idx<len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value,color) if color else value)
            joined=paint(self.separator,"90").join(fields)
            result.append(joined.rstrip() if self.compact else paint("│ ","90")+joined+paint(" │","90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical and not self.compact:
            line(self.limit)

    def finish(self):
        self.rule("└","┴","┘")
# END GENERATED TERMINAL UI
WIDTH=int(sys.argv[1])
COLOR=sys.argv[2]=='1'
tr=str
path=sys.argv[3]
spec=sys.argv[5:]
headers=spec[::3]; ideal=list(map(int,spec[1::3])); minimum=list(map(int,spec[2::3]))
with open(path,'rb') as f: fields=f.read().decode('utf-8',errors='replace').split(chr(0))
if fields and fields[-1]=='': fields.pop()
table=Table(headers,ideal,minimum,compact=sys.argv[4]!="1")
table.start()
stride=2*len(headers)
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
 rm -f -- "$ui_file"; ui_file=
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
 printf '%s▰ VPS Audit%s  %sv%s%s\n' "$CY" "$R" "$DM" "$VERSION" "$R"
}
ui_heading(){
 ui_close
 printf '\n'
 ui_note "▌ $1" "$CY"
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
 if [ "$verbose" = 0 ]; then
  local loaded="" ready="" absent=""
  for m in $names; do
   if [ "$kind" = module ]; then status=$(mod "$m"); else if has "$m"; then status=available; else status=not_detected; fi; fi
   rec "${kind}_$m" "$status"
   case "$status" in loaded|enabled) loaded+=" $m";; available) ready+=" $m";; *) absent+=" $m";; esac
  done
  [ -z "$loaded" ] || ui_note "✓ ${loaded# }" "$GN"
  [ -z "$ready" ] || ui_note "○ ${ready# }" "$CN"
  [ -z "$absent" ] || ui_note "— ${absent# }" "$DM"
  return 0
 fi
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
row "$(say 'Swap (занято / всего)' 'Swap (used / total)')" "$swap_usage"; rec swap_usage "$swap_usage"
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
row "$(say 'Корневой раздел (занято / всего)' 'Root filesystem (used / total)')" "$disk_usage"; rec root_usage "$disk_usage"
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
ui_close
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
    [ -n "$candidate" ] && [ "$candidate" != "$default6" ] || continue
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
  row "IPv$family outbound" "$addr$([ -z "$proxy" ] || printf ' (proxy family unverified)')"; rec "ipv$family" "$addr"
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
  if has python3; then
   info=$(curl_probe "-$family" -fsSL --max-time 7 "https://ipwho.is/$addr" 2>/dev/null || true)
   read -r cc asn < <(printf '%s' "$info" | python3 -c 'import json,sys
try:
 d=json.load(sys.stdin)
 if d.get("success") is True: print(d.get("country_code") or "unknown", (d.get("connection") or {}).get("asn") or "unknown")
 else: print("unknown unknown")
except (ValueError,TypeError,AttributeError): print("unknown unknown")')
   [[ "$cc" =~ ^[A-Z]{2}$ ]] || cc=unknown
   [[ "$asn" =~ ^[0-9]+$ ]] || asn=unknown
   row "IPv$family ipwho.is country" "$cc"; row "IPv$family ASN" "$asn"
   rec "asn_$family" "$asn"; rec "country_ipwho_$family" "$cc"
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
 ui_close
 ui_note "$(say 'DNS · контрольные запросы к резолверам' 'DNS · resolver control queries')" "$CY"
 ui_start "$(say 'Резолвер' 'Resolver')" 25 14 "$(say 'Протокол' 'Protocol')" 10 5 "$(say 'Ответ' 'Response')" 40 14
 for entry in '4 8.8.8.8 id.server CH TXT' '4 208.67.222.222 which.opendns.com IN TXT' '6 2001:4860:4860::8888 id.server CH TXT'; do
  read -r fam host qname class qtype <<< "$entry"
  selected "$fam" || continue
  for proto in UDP TCP; do
   args=(); [ "$proto" != TCP ] || args+=(+tcp)
   # A named bind interface cannot be passed to dig -b; skip rather than leak via default route.
   [ -z "$bind" ] || continue
   answer=$(dig "-$fam" "@$host" "$qname" "$qtype" "$class" +time=2 +tries=1 +short "${args[@]}" 2>/dev/null | head -3 | paste -sd ' ' -)
   ui_cells "$host" "" "$proto" "" "${answer:-—}" "$([ -n "$answer" ] || printf '%s' "$YL")"
   rec "dns_control_${fam}_${proto}_$host" "${answer:-unknown}"
  done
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
fi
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
  row 'Сетевые контрольные точки' "$healthy/$checked $(say "ожидаемых HTTP-ответов" "expected HTTP responses")"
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
headr 07 'IP REPUTATION / SERVICES'
if [ -n "$proxy" ]; then row Proxy "SOCKS5: target IP family may be selected by proxy"; rec proxy_family "unverified"; fi
if [ -n "$bind" ]; then row Interface "selected (local routing must support binding)"; fi
ui_close
if profile_heavy && has dig && selected 4 && [ -z "$proxy" ] && [ -z "$bind" ]; then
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
 addr4=$(awk -F '\t' '$1=="ipv4"{print $2;exit}' "$tmp")
 addr6=$(awk -F '\t' '$1=="ipv6"{print $2;exit}' "$tmp")
 live=0
 if [ -t 2 ] && [ "$no_live" = 0 ] && [ "${TERM:-}" != dumb ]; then live=1; fi
 probe_file=$(mktemp) || exit 1
 trap 'rm -f -- "$tmp" "${ui_file:-}" "${probe_file:-}"' EXIT
 python3 - "$level" "${families[*]}" "$bind" "$proxy" "$service_timeout" "$addr4" "$addr6" "$live" "$auto_bind6" > "$probe_file" <<'PYPROBES'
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
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, replace
from html.parser import HTMLParser
from urllib.parse import urlsplit, urlunsplit, parse_qs

# Generated ISO 3166-1 pairs and English names, not a GeoIP database.
ISO_DATA = [('AW', 'ABW', 'Aruba'), ('AF', 'AFG', 'Afghanistan', 'Islamic Republic of Afghanistan'), ('AO', 'AGO', 'Angola', 'Republic of Angola'), ('AI', 'AIA', 'Anguilla'), ('AX', 'ALA', 'Åland Islands'), ('AL', 'ALB', 'Albania', 'Republic of Albania'), ('AD', 'AND', 'Andorra', 'Principality of Andorra'), ('AE', 'ARE', 'United Arab Emirates'), ('AR', 'ARG', 'Argentina', 'Argentine Republic'), ('AM', 'ARM', 'Armenia', 'Republic of Armenia'), ('AS', 'ASM', 'American Samoa'), ('AQ', 'ATA', 'Antarctica'), ('TF', 'ATF', 'French Southern Territories'), ('AG', 'ATG', 'Antigua and Barbuda'), ('AU', 'AUS', 'Australia'), ('AT', 'AUT', 'Austria', 'Republic of Austria'), ('AZ', 'AZE', 'Azerbaijan', 'Republic of Azerbaijan'), ('BI', 'BDI', 'Burundi', 'Republic of Burundi'), ('BE', 'BEL', 'Belgium', 'Kingdom of Belgium'), ('BJ', 'BEN', 'Benin', 'Republic of Benin'), ('BQ', 'BES', 'Bonaire, Sint Eustatius and Saba'), ('BF', 'BFA', 'Burkina Faso'), ('BD', 'BGD', 'Bangladesh', "People's Republic of Bangladesh"), ('BG', 'BGR', 'Bulgaria', 'Republic of Bulgaria'), ('BH', 'BHR', 'Bahrain', 'Kingdom of Bahrain'), ('BS', 'BHS', 'Bahamas', 'Commonwealth of the Bahamas'), ('BA', 'BIH', 'Bosnia and Herzegovina', 'Republic of Bosnia and Herzegovina'), ('BL', 'BLM', 'Saint Barthélemy'), ('BY', 'BLR', 'Belarus', 'Republic of Belarus'), ('BZ', 'BLZ', 'Belize'), ('BM', 'BMU', 'Bermuda'), ('BO', 'BOL', 'Bolivia, Plurinational State of', 'Bolivia', 'Plurinational State of Bolivia'), ('BR', 'BRA', 'Brazil', 'Federative Republic of Brazil'), ('BB', 'BRB', 'Barbados'), ('BN', 'BRN', 'Brunei Darussalam'), ('BT', 'BTN', 'Bhutan', 'Kingdom of Bhutan'), ('BV', 'BVT', 'Bouvet Island'), ('BW', 'BWA', 'Botswana', 'Republic of Botswana'), ('CF', 'CAF', 'Central African Republic'), ('CA', 'CAN', 'Canada'), ('CC', 'CCK', 'Cocos (Keeling) Islands'), ('CH', 'CHE', 'Switzerland', 'Swiss Confederation'), ('CL', 'CHL', 'Chile', 'Republic of Chile'), ('CN', 'CHN', 'China', "People's Republic of China"), ('CI', 'CIV', "Côte d'Ivoire", "Republic of Côte d'Ivoire"), ('CM', 'CMR', 'Cameroon', 'Republic of Cameroon'), ('CD', 'COD', 'Congo, The Democratic Republic of the'), ('CG', 'COG', 'Congo', 'Republic of the Congo'), ('CK', 'COK', 'Cook Islands'), ('CO', 'COL', 'Colombia', 'Republic of Colombia'), ('KM', 'COM', 'Comoros', 'Union of the Comoros'), ('CV', 'CPV', 'Cabo Verde', 'Republic of Cabo Verde'), ('CR', 'CRI', 'Costa Rica', 'Republic of Costa Rica'), ('CU', 'CUB', 'Cuba', 'Republic of Cuba'), ('CW', 'CUW', 'Curaçao'), ('CX', 'CXR', 'Christmas Island'), ('KY', 'CYM', 'Cayman Islands'), ('CY', 'CYP', 'Cyprus', 'Republic of Cyprus'), ('CZ', 'CZE', 'Czechia', 'Czech Republic'), ('DE', 'DEU', 'Germany', 'Federal Republic of Germany'), ('DJ', 'DJI', 'Djibouti', 'Republic of Djibouti'), ('DM', 'DMA', 'Dominica', 'Commonwealth of Dominica'), ('DK', 'DNK', 'Denmark', 'Kingdom of Denmark'), ('DO', 'DOM', 'Dominican Republic'), ('DZ', 'DZA', 'Algeria', "People's Democratic Republic of Algeria"), ('EC', 'ECU', 'Ecuador', 'Republic of Ecuador'), ('EG', 'EGY', 'Egypt', 'Arab Republic of Egypt'), ('ER', 'ERI', 'Eritrea', 'the State of Eritrea'), ('EH', 'ESH', 'Western Sahara'), ('ES', 'ESP', 'Spain', 'Kingdom of Spain'), ('EE', 'EST', 'Estonia', 'Republic of Estonia'), ('ET', 'ETH', 'Ethiopia', 'Federal Democratic Republic of Ethiopia'), ('FI', 'FIN', 'Finland', 'Republic of Finland'), ('FJ', 'FJI', 'Fiji', 'Republic of Fiji'), ('FK', 'FLK', 'Falkland Islands (Malvinas)'), ('FR', 'FRA', 'France', 'French Republic'), ('FO', 'FRO', 'Faroe Islands'), ('FM', 'FSM', 'Micronesia, Federated States of', 'Federated States of Micronesia'), ('GA', 'GAB', 'Gabon', 'Gabonese Republic'), ('GB', 'GBR', 'United Kingdom', 'United Kingdom of Great Britain and Northern Ireland'), ('GE', 'GEO', 'Georgia'), ('GG', 'GGY', 'Guernsey'), ('GH', 'GHA', 'Ghana', 'Republic of Ghana'), ('GI', 'GIB', 'Gibraltar'), ('GN', 'GIN', 'Guinea', 'Republic of Guinea'), ('GP', 'GLP', 'Guadeloupe'), ('GM', 'GMB', 'Gambia', 'Republic of the Gambia'), ('GW', 'GNB', 'Guinea-Bissau', 'Republic of Guinea-Bissau'), ('GQ', 'GNQ', 'Equatorial Guinea', 'Republic of Equatorial Guinea'), ('GR', 'GRC', 'Greece', 'Hellenic Republic'), ('GD', 'GRD', 'Grenada'), ('GL', 'GRL', 'Greenland'), ('GT', 'GTM', 'Guatemala', 'Republic of Guatemala'), ('GF', 'GUF', 'French Guiana'), ('GU', 'GUM', 'Guam'), ('GY', 'GUY', 'Guyana', 'Republic of Guyana'), ('HK', 'HKG', 'Hong Kong', 'Hong Kong Special Administrative Region of China'), ('HM', 'HMD', 'Heard Island and McDonald Islands'), ('HN', 'HND', 'Honduras', 'Republic of Honduras'), ('HR', 'HRV', 'Croatia', 'Republic of Croatia'), ('HT', 'HTI', 'Haiti', 'Republic of Haiti'), ('HU', 'HUN', 'Hungary'), ('ID', 'IDN', 'Indonesia', 'Republic of Indonesia'), ('IM', 'IMN', 'Isle of Man'), ('IN', 'IND', 'India', 'Republic of India'), ('IO', 'IOT', 'British Indian Ocean Territory'), ('IE', 'IRL', 'Ireland'), ('IR', 'IRN', 'Iran, Islamic Republic of', 'Iran', 'Islamic Republic of Iran'), ('IQ', 'IRQ', 'Iraq', 'Republic of Iraq'), ('IS', 'ISL', 'Iceland', 'Republic of Iceland'), ('IL', 'ISR', 'Israel', 'State of Israel'), ('IT', 'ITA', 'Italy', 'Italian Republic'), ('JM', 'JAM', 'Jamaica'), ('JE', 'JEY', 'Jersey'), ('JO', 'JOR', 'Jordan', 'Hashemite Kingdom of Jordan'), ('JP', 'JPN', 'Japan'), ('KZ', 'KAZ', 'Kazakhstan', 'Republic of Kazakhstan'), ('KE', 'KEN', 'Kenya', 'Republic of Kenya'), ('KG', 'KGZ', 'Kyrgyzstan', 'Kyrgyz Republic'), ('KH', 'KHM', 'Cambodia', 'Kingdom of Cambodia'), ('KI', 'KIR', 'Kiribati', 'Republic of Kiribati'), ('KN', 'KNA', 'Saint Kitts and Nevis'), ('KR', 'KOR', 'Korea, Republic of', 'South Korea'), ('KW', 'KWT', 'Kuwait', 'State of Kuwait'), ('LA', 'LAO', "Lao People's Democratic Republic", 'Laos'), ('LB', 'LBN', 'Lebanon', 'Lebanese Republic'), ('LR', 'LBR', 'Liberia', 'Republic of Liberia'), ('LY', 'LBY', 'Libya'), ('LC', 'LCA', 'Saint Lucia'), ('LI', 'LIE', 'Liechtenstein', 'Principality of Liechtenstein'), ('LK', 'LKA', 'Sri Lanka', 'Democratic Socialist Republic of Sri Lanka'), ('LS', 'LSO', 'Lesotho', 'Kingdom of Lesotho'), ('LT', 'LTU', 'Lithuania', 'Republic of Lithuania'), ('LU', 'LUX', 'Luxembourg', 'Grand Duchy of Luxembourg'), ('LV', 'LVA', 'Latvia', 'Republic of Latvia'), ('MO', 'MAC', 'Macao', 'Macao Special Administrative Region of China'), ('MF', 'MAF', 'Saint Martin (French part)'), ('MA', 'MAR', 'Morocco', 'Kingdom of Morocco'), ('MC', 'MCO', 'Monaco', 'Principality of Monaco'), ('MD', 'MDA', 'Moldova, Republic of', 'Moldova', 'Republic of Moldova'), ('MG', 'MDG', 'Madagascar', 'Republic of Madagascar'), ('MV', 'MDV', 'Maldives', 'Republic of Maldives'), ('MX', 'MEX', 'Mexico', 'United Mexican States'), ('MH', 'MHL', 'Marshall Islands', 'Republic of the Marshall Islands'), ('MK', 'MKD', 'North Macedonia', 'Republic of North Macedonia'), ('ML', 'MLI', 'Mali', 'Republic of Mali'), ('MT', 'MLT', 'Malta', 'Republic of Malta'), ('MM', 'MMR', 'Myanmar', 'Republic of Myanmar'), ('ME', 'MNE', 'Montenegro'), ('MN', 'MNG', 'Mongolia'), ('MP', 'MNP', 'Northern Mariana Islands', 'Commonwealth of the Northern Mariana Islands'), ('MZ', 'MOZ', 'Mozambique', 'Republic of Mozambique'), ('MR', 'MRT', 'Mauritania', 'Islamic Republic of Mauritania'), ('MS', 'MSR', 'Montserrat'), ('MQ', 'MTQ', 'Martinique'), ('MU', 'MUS', 'Mauritius', 'Republic of Mauritius'), ('MW', 'MWI', 'Malawi', 'Republic of Malawi'), ('MY', 'MYS', 'Malaysia'), ('YT', 'MYT', 'Mayotte'), ('NA', 'NAM', 'Namibia', 'Republic of Namibia'), ('NC', 'NCL', 'New Caledonia'), ('NE', 'NER', 'Niger', 'Republic of the Niger'), ('NF', 'NFK', 'Norfolk Island'), ('NG', 'NGA', 'Nigeria', 'Federal Republic of Nigeria'), ('NI', 'NIC', 'Nicaragua', 'Republic of Nicaragua'), ('NU', 'NIU', 'Niue'), ('NL', 'NLD', 'Netherlands', 'Kingdom of the Netherlands'), ('NO', 'NOR', 'Norway', 'Kingdom of Norway'), ('NP', 'NPL', 'Nepal', 'Federal Democratic Republic of Nepal'), ('NR', 'NRU', 'Nauru', 'Republic of Nauru'), ('NZ', 'NZL', 'New Zealand'), ('OM', 'OMN', 'Oman', 'Sultanate of Oman'), ('PK', 'PAK', 'Pakistan', 'Islamic Republic of Pakistan'), ('PA', 'PAN', 'Panama', 'Republic of Panama'), ('PN', 'PCN', 'Pitcairn'), ('PE', 'PER', 'Peru', 'Republic of Peru'), ('PH', 'PHL', 'Philippines', 'Republic of the Philippines'), ('PW', 'PLW', 'Palau', 'Republic of Palau'), ('PG', 'PNG', 'Papua New Guinea', 'Independent State of Papua New Guinea'), ('PL', 'POL', 'Poland', 'Republic of Poland'), ('PR', 'PRI', 'Puerto Rico'), ('KP', 'PRK', "Korea, Democratic People's Republic of", 'North Korea', "Democratic People's Republic of Korea"), ('PT', 'PRT', 'Portugal', 'Portuguese Republic'), ('PY', 'PRY', 'Paraguay', 'Republic of Paraguay'), ('PS', 'PSE', 'Palestine, State of', 'the State of Palestine'), ('PF', 'PYF', 'French Polynesia'), ('QA', 'QAT', 'Qatar', 'State of Qatar'), ('RE', 'REU', 'Réunion'), ('RO', 'ROU', 'Romania'), ('RU', 'RUS', 'Russian Federation'), ('RW', 'RWA', 'Rwanda', 'Rwandese Republic'), ('SA', 'SAU', 'Saudi Arabia', 'Kingdom of Saudi Arabia'), ('SD', 'SDN', 'Sudan', 'Republic of the Sudan'), ('SN', 'SEN', 'Senegal', 'Republic of Senegal'), ('SG', 'SGP', 'Singapore', 'Republic of Singapore'), ('GS', 'SGS', 'South Georgia and the South Sandwich Islands'), ('SH', 'SHN', 'Saint Helena, Ascension and Tristan da Cunha'), ('SJ', 'SJM', 'Svalbard and Jan Mayen'), ('SB', 'SLB', 'Solomon Islands'), ('SL', 'SLE', 'Sierra Leone', 'Republic of Sierra Leone'), ('SV', 'SLV', 'El Salvador', 'Republic of El Salvador'), ('SM', 'SMR', 'San Marino', 'Republic of San Marino'), ('SO', 'SOM', 'Somalia', 'Federal Republic of Somalia'), ('PM', 'SPM', 'Saint Pierre and Miquelon'), ('RS', 'SRB', 'Serbia', 'Republic of Serbia'), ('SS', 'SSD', 'South Sudan', 'Republic of South Sudan'), ('ST', 'STP', 'Sao Tome and Principe', 'Democratic Republic of Sao Tome and Principe'), ('SR', 'SUR', 'Suriname', 'Republic of Suriname'), ('SK', 'SVK', 'Slovakia', 'Slovak Republic'), ('SI', 'SVN', 'Slovenia', 'Republic of Slovenia'), ('SE', 'SWE', 'Sweden', 'Kingdom of Sweden'), ('SZ', 'SWZ', 'Eswatini', 'Kingdom of Eswatini'), ('SX', 'SXM', 'Sint Maarten (Dutch part)'), ('SC', 'SYC', 'Seychelles', 'Republic of Seychelles'), ('SY', 'SYR', 'Syrian Arab Republic', 'Syria'), ('TC', 'TCA', 'Turks and Caicos Islands'), ('TD', 'TCD', 'Chad', 'Republic of Chad'), ('TG', 'TGO', 'Togo', 'Togolese Republic'), ('TH', 'THA', 'Thailand', 'Kingdom of Thailand'), ('TJ', 'TJK', 'Tajikistan', 'Republic of Tajikistan'), ('TK', 'TKL', 'Tokelau'), ('TM', 'TKM', 'Turkmenistan'), ('TL', 'TLS', 'Timor-Leste', 'Democratic Republic of Timor-Leste'), ('TO', 'TON', 'Tonga', 'Kingdom of Tonga'), ('TT', 'TTO', 'Trinidad and Tobago', 'Republic of Trinidad and Tobago'), ('TN', 'TUN', 'Tunisia', 'Republic of Tunisia'), ('TR', 'TUR', 'Türkiye', 'Republic of Türkiye'), ('TV', 'TUV', 'Tuvalu'), ('TW', 'TWN', 'Taiwan, Province of China', 'Taiwan'), ('TZ', 'TZA', 'Tanzania, United Republic of', 'Tanzania', 'United Republic of Tanzania'), ('UG', 'UGA', 'Uganda', 'Republic of Uganda'), ('UA', 'UKR', 'Ukraine'), ('UM', 'UMI', 'United States Minor Outlying Islands'), ('UY', 'URY', 'Uruguay', 'Eastern Republic of Uruguay'), ('US', 'USA', 'United States', 'United States of America'), ('UZ', 'UZB', 'Uzbekistan', 'Republic of Uzbekistan'), ('VA', 'VAT', 'Holy See (Vatican City State)'), ('VC', 'VCT', 'Saint Vincent and the Grenadines'), ('VE', 'VEN', 'Venezuela, Bolivarian Republic of', 'Venezuela', 'Bolivarian Republic of Venezuela'), ('VG', 'VGB', 'Virgin Islands, British', 'British Virgin Islands'), ('VI', 'VIR', 'Virgin Islands, U.S.', 'Virgin Islands of the United States'), ('VN', 'VNM', 'Viet Nam', 'Vietnam', 'Socialist Republic of Viet Nam'), ('VU', 'VUT', 'Vanuatu', 'Republic of Vanuatu'), ('WF', 'WLF', 'Wallis and Futuna'), ('WS', 'WSM', 'Samoa', 'Independent State of Samoa'), ('YE', 'YEM', 'Yemen', 'Republic of Yemen'), ('ZA', 'ZAF', 'South Africa', 'Republic of South Africa'), ('ZM', 'ZMB', 'Zambia', 'Republic of Zambia'), ('ZW', 'ZWE', 'Zimbabwe', 'Republic of Zimbabwe')]
COUNTRIES = {token.casefold(): row[0] for row in ISO_DATA for token in row}
COUNTRIES.update({'united states of america':'US','usa':'US','uk':'GB','united kingdom':'GB',
                  'russia':'RU','south korea':'KR','north korea':'KP','vietnam':'VN',
                  'taiwan':'TW','iran':'IR','czech republic':'CZ','turkey':'TR','bolivia':'BO'})

def country(value):
    return COUNTRIES.get(value.strip().casefold()) if isinstance(value,str) else None

def at(obj, path):
    try:
        for key in path.split('.'):
            obj = obj[int(key)] if isinstance(obj,list) else obj[key]
        return obj
    except (KeyError, IndexError, TypeError, ValueError):
        return None

def decode(body):
    try:
        return json.loads((body[4:] if body.startswith(")]}'") else body).strip())
    except (ValueError, TypeError):
        return None

def match(pattern, body):
    values = set(re.findall(pattern,body,re.I))
    return next(iter(values)) if len(values)==1 else None

class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.regions=[]
        self.footer=[]
        self.footer_depth=0
        self.text=[]
    def handle_starttag(self,tag,attrs):
        attrs=dict(attrs)
        if tag=='input' and attrs.get('name')=='region':
            self.regions.append(attrs.get('value',''))
        if self.footer_depth:
            if tag not in ('area','base','br','col','embed','hr','img','input','link','meta','param','source','track','wbr'): self.footer_depth+=1
        elif 'uU7dJb' in attrs.get('class','').split():
            self.footer_depth=1
    def handle_endtag(self,tag):
        if self.footer_depth:
            self.footer_depth-=1
    def handle_data(self,data):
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

def P(s,l,m,u,p='http',k='service_region',n=2,**kw):
    return Probe(s,l,m,u,p,k,n,**kw)

CATALOG = [
 P('ipify','ipify','observed_ip','https://api64.ipify.org?format=json','http','egress',1),
 P('ifconfig','ifconfig.co','observed_ip','https://ifconfig.co/json','http','egress',2),
 P('ipinfo_exit','IPinfo','observed_ip','https://ipinfo.io/json','http','egress',2),
 P('cloudflare_exit','Cloudflare','observed_ip','https://www.cloudflare.com/cdn-cgi/trace','http','egress',1),
 P('google','Google Accounts','accounts_region','https://accounts.google.com/v3/signin/identifier?flowName=GlifSetupAndroid','accounts',n=1),
 P('youtube','YouTube','sw_data','https://www.youtube.com/sw.js_data','json',n=1,path='0.2.0.0.1'),
 P('youtube','YouTube','html_region','https://www.youtube.com/','regex',n=1,path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('gemini','Gemini','rpc_location','https://gemini.google.com/_/BardChatUi/data/batchexecute','rpc',n=1,
   data='f.req='+json.dumps([[["K4WWud",json.dumps([[0],["en-US"]],separators=(',',':')),None,"generic"]]],separators=(',',':')),
   headers=('Content-Type: application/x-www-form-urlencoded',)),
 P('gemini','Gemini','html_alpha3','https://gemini.google.com/','regex',n=1,path=r',2,1,200,"([A-Z]{3})"'),
 P('google_terms','Google Terms','country_version','https://policies.google.com/terms?hl=en','terms','service_region',1),
 P('google_search','Google Search','homepage_footer','https://www.google.com/?hl=en','footer',n=2),
 P('google_search','Google Search','serp_ip_location','https://www.google.com/search?q=weather&hl=en&pws=0','serp',n=2),
 P('google_play','Google Play','footer','https://play.google.com/store','play',n=2),
 P('chatgpt','ChatGPT','bootstrap_region','https://ab.chatgpt.com/v1/initialize','json',n=1,path='derived_fields.country',data='{}',headers=('Content-Type: application/json','Statsig-Api-Key: client-zUdXdSTygXJdzoE0sWTkP8GKTVsUMF2IRM7ShVO2JAG')),
 P('chatgpt','ChatGPT','web','https://chatgpt.com/','http','availability',1),
 P('claude','Claude','bootstrap','https://claude.ai/api/bootstrap','json',n=1,path='statsig.user.country',headers=('Anthropic-Client-Platform: android','User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('claude','Claude','web','https://claude.ai/','http','availability',1),
 P('netflix','Netflix','title_region','https://www.netflix.com/title/81280792','regex',path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('netflix','Netflix / Fast','client_location','https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1','json',path='client.location.country',n=1),
 P('spotify','Spotify','accounts_status','https://accounts.spotify.com/status','regex',path=r'"geoLocationCountryCode"\s*:\s*"([A-Z]{2})"',n=1),
 P('spotify','Spotify','signup_region','https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6','json',path='country',headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 # Public frontend application identifiers, not account/session credentials.
 P('twitch','Twitch','graphql_region','https://gql.twitch.tv/gql','json',path='0.data.requestInfo.countryCode',n=1,
   headers=('Content-Type: application/json','Client-Id: kimne78kx3ncx6brgo4mv6wki5h1ko'),
   data='[{"operationName":"VerifyEmail_CurrentUser","variables":{},"extensions":{"persistedQuery":{"version":1,"sha256Hash":"f9e7dcdf7e99c314c82d8f7f725fab5f99d1df3d7359b53c9ae122deec590198"}}}]'),
 P('reddit','Reddit','chat_widget','https://www.reddit.com/svc/shreddit/reddit-chat','regex',path=r'country="([A-Z]{2})"'),
 P('twitch','Twitch','page_region','https://www.twitch.tv/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('reddit','Reddit','not_found_region','https://www.reddit.com/api/v1/not-found','regex',path=r'country code:\s*([A-Z]{2})'),
 P('tiktok','TikTok','privacy_region','https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988','json',path='body.appProps.region'),
 P('apple','Apple','gcc','https://gspe1-ssl.ls.apple.com/pep/gcc','plain'),
 P('steam','Steam','country_cookie','https://store.steampowered.com/','cookie',path=r'(?im)^set-cookie:\s*steamCountry=([A-Z]{2})(?:%|;|$)'),
 P('microsoft','Microsoft','login_country','https://login.live.com/','regex',path=r'"sRequestCountry"\s*:\s*"([A-Z]{2})"'),
 P('bing','Bing','page_region','https://www.bing.com/search?q=weather','regex',path=r'\bRegion\s*:\s*"([A-Z]{2})"'),
 P('jetbrains','JetBrains','geo','https://data.services.jetbrains.com/geo','json',path='code'),
 P('ookla','Ookla','sdk_location','https://www.speedtest.net/api/js/config-sdk','json',path='location.countryCode'),
 P('playstation','PlayStation','country_cookie','https://www.playstation.com/','cookie',path=r'(?im)^set-cookie:\s*country=([A-Z]{2})(?:;|$)'),
 P('primevideo','Prime Video','territory','https://www.primevideo.com/','regex',path=r'"currentTerritory"\s*:\s*"([A-Z]{2})"'),
 P('deezer','Deezer','offers_region','https://www.deezer.com/en/offers','regex',path=r"'country':\s*'([A-Z]{2})'"),
 P('paramount','Paramount+','redirect_territory','https://www.paramountplus.com/','redirect_country',n=3),
 P('disney','Disney+','page_country','https://www.disneyplus.com/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('max','HBO Max','page_territory','https://www.max.com/','regex',n=3,path=r'"currentLocationTerritory"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','landing','https://www.youtube.com/premium','http','availability'),
 P('youtube_music','YouTube Music','landing','https://music.youtube.com/','http','availability'),
 P('google_search','Google Search','search_http','https://www.google.com/search?q=weather&hl=en&pws=0','http','availability'),
 P('gemini','Gemini','web','https://gemini.google.com/','http','availability',1),
 P('aistudio','Google AI Studio','web','https://aistudio.google.com/','http','availability'),
 P('notebooklm','NotebookLM','web','https://notebooklm.google.com/','http','availability'),
 P('youtube_cdn','YouTube CDN','mapping','https://redirector.googlevideo.com/report_mapping?di=no','cdn_node','cdn',2),
 P('cloudflare_geo','Cloudflare GeoIP','trace_country','https://www.cloudflare.com/cdn-cgi/trace','regex','geoip',2,path=r'(?m)^loc=([A-Z]{2})$'),
 P('cloudflare_cdn','Cloudflare CDN','trace','https://www.cloudflare.com/cdn-cgi/trace','trace_cdn','cdn',2),
]
for s,l,u in [
 ('gemini_api','Gemini API','https://generativelanguage.googleapis.com/v1beta/models'),
 ('openai_api','OpenAI API','https://api.openai.com/v1/models'),
 ('anthropic_api','Anthropic API','https://api.anthropic.com/v1/models'),
 ('grok_api','Grok API','https://api.x.ai/v1/models'),
 ('qwen_api','Qwen API','https://dashscope-intl.aliyuncs.com/compatible-mode/v1/models'),
 ('qwen_cn','Qwen CN API','https://dashscope.aliyuncs.com/compatible-mode/v1/models'),
 ('kimi_api','Kimi API','https://api.moonshot.ai/v1/models'),
 ('kimi_cn','Kimi CN API','https://api.moonshot.cn/v1/models'),
 ('glm_api','GLM API','https://api.z.ai/api/paas/v4/models'),
 ('glm_cn','GLM CN API','https://open.bigmodel.cn/api/paas/v4/models'),
 ('minimax_api','MiniMax API','https://api.minimax.io/v1/models'),
 ('minimax_cn','MiniMax CN API','https://api.minimaxi.com/v1/models'),
 ('doubao_api','Doubao API','https://ark.cn-beijing.volces.com/api/v3/models'),
 ('siliconflow_api','SiliconFlow API','https://api.siliconflow.cn/v1/models'),
 ('deepseek_api','DeepSeek API','https://api.deepseek.com/models'),
 ('mistral_api','Mistral API','https://api.mistral.ai/v1/models'),
 ('perplexity_api','Perplexity API','https://api.perplexity.ai/models'),
]:
    CATALOG.append(P(s,l,'api_http',u,'http','availability',3 if s not in ('gemini_api','openai_api','anthropic_api','grok_api') else 2,
                     headers=('anthropic-version: 2023-06-01',) if s=='anthropic_api' else ()))

for s,l,u,n in [
 ('disney','Disney+','https://www.disneyplus.com/',2),('netflix','Netflix','https://www.netflix.com/',2),
 ('spotify','Spotify','https://open.spotify.com/',2),('spotify_signup','Spotify Signup','https://www.spotify.com/signup',2),
 ('reddit_guest','Reddit Guest','https://www.reddit.com/',2),('hulu','Hulu','https://www.hulu.com/',3),
 ('max','HBO Max','https://www.max.com/',3),('amazon','Amazon','https://www.amazon.com/',3),
 ('grok','Grok','https://grok.com/',3),('qwen','Qwen','https://chat.qwen.ai/',3),
 ('perplexity','Perplexity','https://www.perplexity.ai/',3),('deepseek','DeepSeek','https://chat.deepseek.com/',3),
 ('mistral','Le Chat','https://chat.mistral.ai/',3),('copilot','Copilot','https://copilot.microsoft.com/',3),
 ('dazn','DAZN','https://www.dazn.com/',3),('paramount','Paramount+','https://www.paramountplus.com/',3),
 ('bbc','BBC iPlayer','https://www.bbc.co.uk/iplayer',3),('itvx','ITVX','https://www.itv.com/',3),
 ('peacock','Peacock','https://www.peacocktv.com/',3),('crunchyroll','Crunchyroll','https://www.crunchyroll.com/',3),
 ('apple_tv','Apple TV','https://tv.apple.com/',3),('discovery','Discovery+','https://www.discoveryplus.com/',3),
 ('bilibili','Bilibili','https://www.bilibili.com/',3),('iqiyi','iQIYI','https://www.iq.com/',3),
 ('abema','ABEMA','https://abema.tv/',3),('tver','TVer','https://tver.jp/',3),
 ('niconico','Niconico','https://www.nicovideo.jp/',3),('viu','Viu','https://www.viu.com/',3),
 ('hotstar','JioHotstar','https://www.hotstar.com/',3),('sonyliv','SonyLIV','https://www.sonyliv.com/',3),
 ('ivi','Ivi','https://www.ivi.ru/',3),('kinopoisk','Kinopoisk','https://www.kinopoisk.ru/',3),
 ('vk','VK Video','https://vkvideo.ru/',3),('rutube','Rutube','https://rutube.ru/',3),
 ('pandora','Pandora','https://www.pandora.com/',3),('tidal','Tidal','https://tidal.com/',3),
 ('soundcloud','SoundCloud','https://soundcloud.com/',3),('bandcamp','Bandcamp','https://bandcamp.com/',3),
 ('espn','ESPN','https://www.espn.com/',3),('nba','NBA','https://www.nba.com/',3),
 ('f1','F1 TV','https://f1tv.formula1.com/',3),('fubo','Fubo','https://www.fubo.tv/',3),
 ('crave','Crave','https://www.crave.ca/',3),('stan','Stan','https://www.stan.com.au/',3),
 ('tvnz','TVNZ','https://www.tvnz.co.nz/',3),('showmax','Showmax','https://www.showmax.com/',3),
 ('wavve','Wavve','https://www.wavve.com/',3),('tving','TVING','https://www.tving.com/',3),
 ('coupang','Coupang Play','https://www.coupangplay.com/',3),('mytv','myTV SUPER','https://www.mytvsuper.com/',3),
 ('now','NOW','https://www.nowtv.com/',3),('sky','Sky','https://www.sky.com/',3),
 ('joyn','Joyn','https://www.joyn.de/',3),('rtl','RTL+','https://plus.rtl.de/',3),
 ('arte','ARTE','https://www.arte.tv/',3),('canal','CANAL+','https://www.canalplus.com/',3),
]:
    CATALOG.append(P(s,l,'landing',u,'http','availability',n))


# Only public, read-only provider metadata endpoints. Do not copy credential,
# device-registration, playback token or login attempts from upstream scripts.
# Alternate methods run independently even if a landing page has answered.
CATALOG += [
 P('abema','ABEMA','ip_check','https://api.abema.io/v1/ip/check?device=android','field',n=3,path='isoCountryCode'),
 P('dazn','DAZN','startup','https://startup.core.indazn.com/misl/v5/Startup','json',n=3,path='Region.GeolocatedCountry',
   data=json.dumps({'LandingPageKey':'generic','Languages':'en','Platform':'web','PlatformAttributes':{},'Manufacturer':'','PromoCode':'','Version':'2'}),
   headers=('Content-Type: application/json',)),
 P('sling','Sling TV','geo','https://p-geo.movetv.com/geo','json',n=3,path='country'),
 P('iqiyi','iQIYI','client_header','https://www.iq.com/','header',n=3,path=r'(?im)^x-custom-client-ip:[^\r\n]*:([A-Z]{2})\s*$'),
 P('catchplay','Catchplay+','geo','https://sunapi.catchplay.com/geo','field',n=3,path='isoCode'),
 P('hboasia','HBO GO Asia','geog','https://api2.hbogoasia.com/v1/geog','field',n=3,path='country'),
 P('francetv','France TV','edge_geo','https://geo-info.ftven.fr/ws/edgescape.json','json',n=3,path='reponse.geo_info.country_code'),
 P('tvb','TVBAnywhere','geoip','https://uapisfm.tvbanywhere.com.sg/geoip/check/platform/android','json',n=3,path='country'),
 P('sbs','SBS on Demand','network','https://www.sbs.com.au/api/v3/network','field',n=3,path='country_code'),
 P('crackle','Crackle','region_header','https://prod-api.crackle.com/appconfig','header',n=3,path=r'(?im)^x-crackle-region:\s*([A-Z]{2})\s*$'),
 P('nhk','NHK+','geoip','https://location-plus.nhk.jp/geoip/area.json','field',n=3,path='country_code'),
 P('bilibili','Bilibili','zone','https://api.bilibili.com/x/web-interface/zone','bilibili',n=3),
 P('fubo','Fubo','location','https://api.fubo.tv/v3/location','field',n=3,path='country_code2',headers=('Origin: https://www.fubo.tv','Referer: https://www.fubo.tv/')),
 P('rakuten','Rakuten TV','market','https://gizmo.rakuten.tv/v3/me/start?device_identifier=web','field',n=3,path='iso3166_code'),
 P('mytv','myTV SUPER','session_region','https://www.mytvsuper.com/api/auth/getSession/self/','field',n=3,path='country_code'),
 P('hotstar','JioHotstar','geo_cookie','https://www.hotstar.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bgeo=([A-Z]{2})(?:[,;\s]|$)'),
 P('zee5','ZEE5','country_cookie','https://www.zee5.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('eurosport','Eurosport','country_cookie','https://www.eurosport.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\beurosport_country_code=([A-Z]{2})(?:[;,\s]|$)'),
 P('skyshowtime','SkyShowtime','active_territory','https://www.skyshowtime.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bactiveTerritory=([A-Z]{2})(?:[;,\s]|$)'),
 P('discovery','Discovery+','territory','https://global-prod.disco-api.com/bootstrapInfo','field',n=3,path='mainTerritoryCode'),
 P('sonyliv','SonyLIV','user_location','https://apiv2.sonyliv.com/AGL/1.4/A/ENG/WEB/ALL/USER/ULD','field',n=3,path='country_code'),
 P('youtube_music','YouTube Music','page_region','https://music.youtube.com/','regex',path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','page_region','https://www.youtube.com/premium','regex',path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('sora','Sora','web','https://sora.com/','http','availability',2),
 P('chatgpt','ChatGPT','edge_client_location','https://chatgpt.com/cdn-cgi/trace','regex','service_edge_geo',1,path=r'(?m)^loc=([A-Z]{2})$'),
 P('claude','Claude','edge_client_location','https://claude.ai/cdn-cgi/trace','regex','service_edge_geo',1,path=r'(?m)^loc=([A-Z]{2})$'),
 P('sora','Sora','edge_client_location','https://sora.com/cdn-cgi/trace','regex','service_edge_geo',2,path=r'(?m)^loc=([A-Z]{2})$'),
 P('chatgpt','ChatGPT','compliance','https://api.openai.com/compliance/cookie_requirements','http','availability',2),
 P('grok','Grok','web_region','https://grok.com/','response_region',n=2),
 P('claude','Claude','bootstrap_country','https://claude.ai/api/bootstrap','response_region',n=2,headers=('Anthropic-Client-Platform: android','User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
]
# Geographic breadth from the regional references; country parsing is attempted
# for each actual service response, not inferred from its brand, domain or market.
for s,l,u in [
 ('britbox','BritBox','https://www.britbox.com/'),('channel4','Channel 4','https://www.channel4.com/'),
 ('rai','RaiPlay','https://www.raiplay.it/'),('skygo','Sky Go','https://www.sky.com/watch/sky-go'),
 ('dmm','DMM TV','https://tv.dmm.com/'),('unext','U-NEXT','https://video.unext.jp/'),
 ('hulu_jp','Hulu Japan','https://www.hulu.jp/'),('radiko','Radiko','https://radiko.jp/'),
 ('wowow','WOWOW','https://www.wowow.co.jp/'),('fod','FOD','https://fod.fujitv.co.jp/'),
 ('lemino','Lemino','https://lemino.docomo.ne.jp/'),('kktv','KKTV','https://www.kktv.me/'),
 ('litv','LiTV','https://www.litv.tv/'),('hami','Hami Video','https://hamivideo.hinet.net/'),
 ('bahamut','Bahamut Anime','https://ani.gamer.com.tw/'),('linetv','LINE TV','https://www.linetv.tw/'),
 ('viutv','ViuTV','https://viu.tv/'),('nowe','Now E','https://www.nowe.com/'),
 ('naver','Naver TV','https://tv.naver.com/'),('soop','SOOP / Afreeca','https://www.sooplive.co.kr/'),
 ('kocowa','KOCOWA','https://www.kocowa.com/'),('watcha','Watcha','https://watcha.com/'),
 ('binge','Binge','https://binge.com.au/'),('abciview','ABC iview','https://iview.abc.net.au/'),
 ('7plus','7plus','https://7plus.com.au/'),('neon','Neon','https://www.neontv.co.nz/'),
 ('skynz','Sky NZ','https://www.sky.co.nz/'),('threenow','ThreeNow','https://www.threenow.co.nz/'),
 ('kayo','Kayo Sports','https://kayosports.com.au/'),('directvgo','DGO','https://www.directvgo.com/'),
 ('mewatch','meWATCH','https://www.mewatch.sg/'),('vidio','Vidio','https://www.vidio.com/'),
 ('trueid','TrueID','https://www.trueid.net/'),('aisplay','AIS PLAY','https://aisplay.ais.co.th/'),
 ('tv360','TV360','https://tv360.vn/'),('myvideo','MyVideo','https://www.myvideo.net.tw/'),
 ('viaplay','Viaplay','https://viaplay.com/'),('molotov','Molotov','https://www.molotov.tv/'),
 ('zdf','ZDF','https://www.zdf.de/'),('nlziet','NLZIET','https://www.nlziet.nl/'),
 ('videoland','Videoland','https://www.videoland.com/'),('npo','NPO Start','https://npo.nl/start'),
 ('movistar','Movistar Plus+','https://www.movistarplus.es/'),('tubi','Tubi','https://tubitv.com/'),
 ('pluto','Pluto TV','https://pluto.tv/'),('philo','Philo','https://www.philo.com/'),
 ('starz','Starz','https://www.starz.com/'),('shudder','Shudder','https://www.shudder.com/'),
 ('amcplus','AMC+','https://www.amcplus.com/'),('fox','FOX','https://www.fox.com/'),
 ('cbcg','CBC Gem','https://gem.cbc.ca/'),('acorn','Acorn TV','https://acorn.tv/'),
 ('dstv','DStv','https://www.dstv.com/'),('bein','beIN Sports','https://www.beinsports.com/'),
 ('setanta','Setanta Sports','https://setantasports.com/'),('nfl','NFL+','https://www.nfl.com/plus'),
 ('megogo','MEGOGO','https://megogo.net/'),('amediateka','Amediateka','https://www.amediateka.ru/'),
 ('yandex_music','Yandex Music','https://music.yandex.ru/'),('sound','Zvuk','https://zvuk.com/'),
 ('vk_music','VK Music','https://music.vk.com/'),('telegram','Telegram Web','https://web.telegram.org/'),
 ('discord','Discord','https://discord.com/'),('x','X','https://x.com/'),
 ('instagram','Instagram','https://www.instagram.com/'),('facebook','Facebook','https://www.facebook.com/'),
 ('threads','Threads','https://www.threads.net/'),('github','GitHub','https://github.com/'),
 ('google_drive','Google Drive','https://drive.google.com/'),('google_maps','Google Maps','https://maps.google.com/'),
 ('gmail','Gmail','https://mail.google.com/'),('google_news','Google News','https://news.google.com/'),
 ('google_shopping','Google Shopping','https://shopping.google.com/'),('google_translate','Google Translate','https://translate.google.com/'),
 ('huggingface','Hugging Face','https://huggingface.co/'),('poe','Poe','https://poe.com/'),
 ('meta_ai','Meta AI','https://www.meta.ai/'),('kimi','Kimi','https://www.kimi.com/'),
 ('qwen_web','Qwen Web','https://chat.qwen.ai/'),('glm','GLM','https://chat.z.ai/'),
 ('minimax','MiniMax','https://www.minimax.io/'),('doubao','Doubao','https://www.doubao.com/'),
]:
    CATALOG.append(P(s,l,'landing',u,'http','availability',3))

# Direct product metadata, not language selectors or third-party GeoIP.
CATALOG += [
 P('disney','Disney+','request_location','https://www.disneyplus.com/','response_region',n=2),
 P('disney','Disney+','market_redirect','https://www.disneyplus.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})-([a-z]{2})(?:/|$)'),
 P('max','HBO Max','country_cookie','https://www.max.com/','cookie',n=2,follow=False,path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max','HBO Max','country_cookie_new','https://www.hbomax.com/','cookie',n=2,follow=False,path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max','HBO Max','market_redirect','https://www.hbomax.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})/([a-z]{2})(?:/|$)'),
 P('paramount','Paramount+','market_redirect','https://www.paramountplus.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})(?:/|$)'),
 P('spotify_signup','Spotify Signup','signup_region','https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6','json',path='country',headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('reddit_guest','Reddit Guest','chat_widget','https://www.reddit.com/svc/shreddit/reddit-chat','regex',path=r'country="([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','purchase_country','https://www.youtube.com/premium','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('youtube_music','YouTube Music','settings_country','https://music.youtube.com/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('ookla','Ookla','client_config_xml','https://www.speedtest.net/speedtest-config.php','xml_client_country'),
 P('bing','Bing','redirect_market','https://www.bing.com/search?q=weather','bing_redirect'),
 P('playstation','PlayStation','store_country_cookie','https://store.playstation.com/','cookie',path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:;|$)'),
 P('primevideo','Prime Video','current_country','https://www.primevideo.com/','field',path='currentCountryCode'),
 P('netflix','Netflix','request_country','https://www.netflix.com/','regex',path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('google_search','Google Search','search_context','https://www.google.com/search?q=weather&hl=en&pws=0','country_context',n=2),
 P('aistudio','Google AI Studio','request_context','https://aistudio.google.com/','country_context',n=2),
 P('notebooklm','NotebookLM','request_context','https://notebooklm.google.com/','country_context',n=2),
 P('google_search','Google Search','homepage_geo','https://www.google.com/','footer',n=2),
 P('sbs','SBS on Demand','network_context','https://www.sbs.com.au/api/v3/network?context=odwebsite','field',n=3,path='country_code'),
]
# An edge observation is not the application's region. Only accept genuine
# trace replies from the service's own host, with an IP and valid PoP marker.
# No other service or external GeoIP is used as a fallback.
known_edge={q.service for q in CATALOG if q.kind=='service_edge_geo'}
for q in tuple(CATALOG):
    if q.kind not in ('availability','service_region','storefront_region') or q.service in known_edge:
        continue
    # Prefer the user-facing/actual API host if present, not a secondary metadata host.
    primary=next((x for x in CATALOG if x.service==q.service and x.kind=='availability'),q)
    host=urlsplit(primary.url).hostname
    if not host or host.endswith(('.google.com','.youtube.com','.googleapis.com')): continue
    CATALOG.append(P(q.service,primary.label,'host_edge_trace','https://'+host+'/cdn-cgi/trace',
                     'trace_country','service_edge_geo',primary.level))
    known_edge.add(q.service)
# Always observe the AI API exits independently from the web endpoints, even
# if a service already returned its own country. No authorization required.
AI_EGRESS={'chatgpt','claude','sora','openai_api','anthropic_api','grok','grok_api'}
CATALOG=[replace(q,parser='trace_country',method='edge_client_location' if q.service in AI_EGRESS else q.method)
         if q.kind=='service_edge_geo' else q for q in CATALOG]

# Net.Coffee's public-facing score is an external IP reputation claim, not
# a platform country or a promise of account eligibility. On failure, query
# a separately identified provider, IPQuery, with its own risk scale.
def reputation_probe(addr,label,provider):
    if provider=='netcoffee':
        return P(provider,label,'explicit_ip','https://ip.net.coffee/api/iprisk/'+str(addr),'reputation','ip_reputation')
    if provider=='ipnet':
        return P(provider,label,'explicit_ip','https://ipnet.coffee/api/v1/ip/'+str(addr)+'?scenarios=claude,gpt,grok','reputation','ip_reputation')
    return P(provider,label,'explicit_ip','https://api.ipquery.io/'+str(addr),'reputation','ip_reputation')


# Response-derived region attempts use a single request for both observations.
# A generic language, storefront link, country catalogue, CDN PoP, ccTLD or
# location of another service is deliberately never accepted.
REGION_JSON_PATHS=('client.country','client.countryCode','client.country_code',
    'client.location.country','client.location.country_code','request.country','request.countryCode',
    'request.country_code','request.geolocation.country','geo.countryCode','geo.country_code',
    'geolocation.country','geolocation.countryCode','visitor.country','visitor.countryCode',
    'session.countryCode','session.location.countryCode','user.countryCode',
    'clientCountry','clientCountryCode','client_country','client_country_code','requestCountry',
    'requestCountryCode','request_country','request_country_code','currentRequestCountry','visitorCountry',
    'visitorCountryCode','visitor_country','userCountry','userCountryCode','ipCountry',
    'ipCountryCode','ip_country','ip_country_code','geoLocationCountryCode','geolocatedCountry',
    'GeolocatedCountry','currentLocationTerritory','extensions.sdk.session.location.countryCode','data.attributes.currentLocationTerritory')
REGION_CONTEXT_FIELDS=('clientCountry','clientCountryCode','client_country','client_country_code',
    'requestCountry','requestCountryCode','request_country','request_country_code',
    'visitorCountry','visitorCountryCode','visitor_country','ipCountry','ipCountryCode',
    'ip_country','ip_country_code','geoLocationCountryCode','geolocatedCountry',
    'GeolocatedCountry','currentLocationTerritory')
REGION_HEADERS=('x-client-country','x-client-country-code','x-visitor-country',
    'x-visitor-country-code','x-request-country','x-request-country-code','x-ip-country','x-ip-country-code')

# Explicit-IP databases. These never fill missing service country markers.
GEO = [
 ('country_is','country.is','https://api.country.is/{ip}','country'),
 ('geojs','GeoJS','https://get.geojs.io/v1/ip/geo/{ip}.json','country_code'),
 ('ipapi_co','ipapi.co','https://ipapi.co/{ip}/json/','country_code'),
 ('ipapi_is','ipapi.is','https://api.ipapi.is/?q={ip}','location.country_code'),
 ('ipinfo','IPinfo','https://ipinfo.io/{ip}/json','country'),
 ('ipquery','IPQuery','https://api.ipquery.io/{ip}','location.country_code'),
 ('ipwho','ipwho.is','https://ipwho.is/{ip}','country_code'),
 ('ip2location','IP2Location','https://api.ip2location.io/?ip={ip}','country_code'),
 ('ipapi_demo','IP-API demo','https://demo.ip-api.com/json/{ip}','countryCode'),
 ('ripe','RIPE registry','https://rdap.db.ripe.net/ip/{ip}','country'),
 ('ipbase','IPbase','https://api.ipbase.com/v2/info?ip={ip}','data.location.country.alpha2'),
 ('rdap','RDAP registry','https://rdap.org/ip/{ip}','country'),
]

def extract(p,body,headers,effective=None):
    val=city=node=None
    obj=decode(body)
    if p.parser=='json':
        val=at(obj,p.path)
        if p.kind in ('geoip','registry') and isinstance(obj,dict) and (obj.get('success') is False or obj.get('error')): return None,None,None
        if p.service=='ipapi_is':
            val=val or at(obj,'location.country_code')
        if p.service=='claude':
            val=val or at(obj,'country') or at(obj,'region.country')
        city=at(obj,'city') or at(obj,'location.city')
    elif p.parser=='country_context':
        values=[]
        for key in ('requestCountry','clientCountry','geoCountryCode','ipCountryCode','visitorCountry'):
            values+=re.findall(r'"'+key+r'"\s*:\s*"([A-Z]{2,3})"',body)
        vals={country(v) for v in values if country(v)}
        val=next(iter(vals)) if len(vals)==1 else None
    elif p.parser=='field':
        # A provider-specific documented key, reject disagreements anywhere.
        val=match(r'"'+re.escape(p.path)+r'"\s*:\s*"([^"]{1,80})"',body)
    elif p.parser=='header':
        val=match(p.path,headers)
    elif p.parser=='bilibili':
        val={86:'CN',886:'TW',852:'HK',853:'MO'}.get(at(obj,'data.country_code'))
        if not val:
            val=at(obj,'data.country')
            val={'中国':'CN','中国大陆':'CN','中国台湾':'TW','中国香港':'HK','中国澳门':'MO'}.get(val,val)
    elif p.parser=='response_region':
        values=[]
        for path in REGION_JSON_PATHS:
            v=at(obj,path)
            if isinstance(v,dict): v=v.get('id') or v.get('code')
            values.append(v)
        for key in REGION_CONTEXT_FIELDS:
            values.extend(re.findall(r'"'+re.escape(key)+r'"\s*:\s*"([^"]{1,80})"',body))
        for key in REGION_HEADERS:
            values.extend(re.findall(r'(?im)^'+re.escape(key)+r':\s*([^\r\n]+)',headers))
        codes={country(x) for x in values if country(x)}
        val=next(iter(codes)) if len(codes)==1 else None
    elif p.parser=='regex':
        val=match(p.path,body)
    elif p.parser=='cookie':
        val=match(p.path,headers)
    elif p.parser=='plain':
        val=body.strip()
    elif p.parser=='rpc':
        locations=set()
        for line in body.splitlines():
            if 'K4WWud' not in line: continue
            rows=decode(line)
            if not isinstance(rows,list): continue
            for row in rows:
                if isinstance(row,list) and len(row)>2 and row[1]=='K4WWud':
                    loc=at(decode(row[2]),'0.0')
                    if isinstance(loc,str):
                        bits=loc.rsplit(',',1)
                        locations.add((country(bits[-1]),bits[0].strip() if len(bits)>1 else None))
        locations={x for x in locations if x[0]}
        if len(locations)==1: val,city=next(iter(locations))
    elif p.parser in ('accounts','footer','terms','serp','play'):
        page=Page(); page.feed(body)
        txt=' '.join(' '.join(page.text).split())
        if p.parser=='accounts':
            vals={country(v) for v in page.regions if country(v)}
            val=next(iter(vals)) if len(vals)==1 else None
        elif p.parser=='footer':
            val=' '.join(' '.join(page.footer).split())
            if not country(val):
                val=match(r'<(?:div|span)[^>]*class=["\'][^"\']*\buU7dJb\b[^"\']*["\'][^>]*>\s*([^<>]+)',body)

        elif p.parser=='terms':
            # Google may split the label and country into separate HTML nodes.
            candidates=set()
            for near in re.split(r'Country version:\s*',txt,flags=re.I)[1:]:
                direct=country(near.strip())
                if direct: candidates.add(direct); continue
                names=[token for token in COUNTRIES if len(token)>3 and
                       (near.casefold()==token or near.casefold().startswith(token+' '))]
                if names: candidates.add(COUNTRIES[max(names,key=len)])
                else:
                    first=near.split(' ',1)[0].strip()
                    if country(first): candidates.add(country(first))
            val=next(iter(candidates)) if len(candidates)==1 else None
        elif p.parser=='serp':
            # Only explicit attribution, never locale or language.
            loc=match(r'([^<>]{1,100})</[^>]+>\s*[^<]{0,20}<[^>]+>\s*From your internet address',body)
            if not loc:
                parts=[' '.join(x.split()) for x in page.text if x.strip()]
                for i,x in enumerate(parts):
                    if x.casefold()=='from your internet address' and i:
                        candidate=parts[i-1].strip()
                        if country(candidate.rsplit(',',1)[-1]): loc=candidate
            if loc:
                bits=loc.rsplit(',',1); val=bits[-1]; city=bits[0] if len(bits)>1 else None
        elif p.parser=='play': val=match(r'<div class="yVZQTb">([^<(]+)',body)
    elif p.parser=='xml_client_country':
        import xml.etree.ElementTree as ET
        try:
            root=ET.fromstring(body)
            client=root.find('.//client')
            if client is not None: val=client.get('country')
        except ET.ParseError: pass
    elif p.parser=='market_redirect':
        dest=urlsplit(effective or '')
        origin=urlsplit(p.url)
        if dest.hostname==origin.hostname and dest.path!=origin.path:
            m=re.match(p.path,dest.path,re.I)
            if m: val=m.group(2) if p.service=='disney' else m.group(1)
    elif p.parser=='bing_redirect':
        if urlsplit(effective or '').hostname=='cn.bing.com': val='CN'
    elif p.parser=='trace_country':
        if urlsplit(effective or p.url).hostname==urlsplit(p.url).hostname:
            ip=match(r'(?m)^ip=([^\r\n]+)\r?$',body)
            pop=match(r'(?m)^colo=([A-Z]{3})\r?$',body)
            try:
                ipaddress.ip_address(ip)
                if pop: val=match(r'(?m)^loc=([A-Z]{2})\r?$',body)
            except (TypeError,ValueError): pass
    elif p.parser=='redirect_country':
        dest=urlsplit(effective or '')
        if dest.hostname in ('www.paramountplus.com','paramountplus.com'):
            prefix=dest.path.strip('/').split('/')[0]
            val=prefix if len(prefix)==2 else None
    elif p.parser=='cdn_node':
        node=match(r'=>\s*([a-z0-9._-]+)',body)
    elif p.parser=='trace_cdn':
        node=match(r'(?m)^colo=([A-Z]{3})$',body)
    return country(val), city if isinstance(city,str) and country(val) else None, node

CHALLENGE=('cf_chl_opt','cf-browser-verification','<title>just a moment','unusual traffic from your computer network','blocked by network security','id="captcha-form"')
BLOCK=('unsupported_country_region_territory','country, region, or territory not supported',
       'not available in your country','not available in your region','not offered in your country',
       'not available in your area','forbidden location','user location is not supported','location is not supported')

def classify(p,family,code,body,headers,error=None,ms=None,effective=None,proxy=False,transport='native'):
    r=dict(service=p.service,label=p.label,method=p.method,kind=p.kind,source=p.url,http_method='POST' if p.data else 'GET',
           country=None,city=None,node=None,ip_version=family,family='IPv'+str(family),http_status=code,
           latency_ms=ms,status='unknown',error=error,parser_version='5',effective_url=effective,
           family_verified=not proxy,transport_family=family,signal_scope=('service_edge_client_location' if p.kind=='service_edge_geo' else 'storefront_redirect_market' if p.kind=='storefront_region' else 'edge' if p.kind=='cdn' else ('explicit_ip_database' if p.method=='explicit_ip' else 'provider_observed_location') if p.kind=='geoip' else 'registration' if p.kind=='registry' else 'observed_exit' if p.kind=='egress' else 'http_only' if p.kind=='availability' else 'service_signaled_region'),transport=transport,checked_at_utc=dt.datetime.now(dt.timezone.utc).isoformat())
    # Redirect query strings can contain ephemeral identifiers; export only origin/path.
    if effective:
        u=urlsplit(effective)
        r['effective_url']=urlunsplit((u.scheme,u.netloc,u.path,'',''))
    obj=decode(body)
    observed=at(obj,'ip') or at(obj,'query') or at(obj,'client.ip') or at(obj,'location.ip')
    if p.service.startswith('cloudflare_') or p.kind=='service_edge_geo':
        observed=match(r'(?m)^ip=([^\r\n]+)\r?$',body)
    try: r['observed_ip']=str(ipaddress.ip_address(observed))
    except (ValueError,TypeError): r['observed_ip']=None
    if p.method=='explicit_ip':
        # The URL is constructed solely from a validated IP address.
        r['queried_ip']=None
        for part in re.split(r'[/=?&]',p.url):
            try: r['queried_ip']=str(ipaddress.ip_address(part));break
            except ValueError: pass
        if r['observed_ip'] and r['queried_ip'] and r['observed_ip']!=r['queried_ip']:
            r['error']='provider_ip_mismatch';return r
    lower=body.lower()
    if error: return r
    if any(x in lower for x in CHALLENGE) or (effective and urlsplit(effective).path.startswith('/sorry/')):
        r['error']='challenge'; return r
    if effective and urlsplit(effective).hostname in ('consent.google.com','consent.youtube.com'):
        r['error']='consent_required'; return r
    if p.kind=='egress':
        if code==200 and r['observed_ip']:
            observed_family=ipaddress.ip_address(r['observed_ip']).version
            r.update(status='ip_observed',error=None,family_verified=observed_family==family)
        else: r['error']='observed_ip_unavailable'
        return r
    # Keep provider flags independent of the region and numeric reputation score.
    if code==200 and isinstance(obj,dict) and obj.get('success') is not False and not obj.get('error'):
        traits={}
        if p.service=='ipapi_is':
            traits={name:obj[key] for name,key in (
                ('hosting','is_datacenter'),('vpn','is_vpn'),('proxy','is_proxy'),
                ('tor','is_tor'),('abuser','is_abuser'),('mobile','is_mobile'))
                if type(obj.get(key)) is bool}
        elif p.service=='ipquery':
            traits={name:at(obj,'risk.'+key) for name,key in (
                ('hosting','is_datacenter'),('vpn','is_vpn'),('proxy','is_proxy'),
                ('tor','is_tor'),('abuser','is_abuser'))
                if type(at(obj,'risk.'+key)) is bool}
        if traits: r['ip_traits']=traits
    if p.kind=='ip_reputation':
        # No generic HTML or unvalidated values become a numeric score.
        if code!=200 or not isinstance(obj,dict) or obj.get('success') is False or obj.get('error'):
            r['error']='http_'+str(code) if code!=200 else 'reputation_unavailable';return r
        score=at(obj,'trustScore') if p.service=='netcoffee' else at(obj,'score') if p.service=='ipnet' else at(obj,'risk.risk_score')
        if type(score) not in (int,float) or not 0<=score<=100:
            r['error']='reputation_score_unavailable';return r
        r.update(status='reputation_observed',error=None,reputation_score=score,
                 score_direction='higher_risk' if p.service=='ipquery' else 'higher_trust',
                 trust_score=100-score if p.service=='ipquery' else score,
                 reputation_complete=at(obj,'data_complete') if p.service=='ipnet' else None,
                 reputation_flags={k:v for k,v in (at(obj,'risk' if p.service=='ipquery' else 'flags') or {}).items() if type(v) is bool} if isinstance(at(obj,'risk' if p.service=='ipquery' else 'flags'),dict) else {},
                 reputation_scenarios={k:v.get('verdict') for k,v in (at(obj,'scenarios') or {}).items() if isinstance(v,dict) and isinstance(v.get('verdict'),str)} if isinstance(at(obj,'scenarios'),dict) else {},
                 reputation_type=at(obj,'type') if isinstance(at(obj,'type'),str) else None,
                 signal_scope='third_party_ip_reputation',country=None)
        return r
    if p.kind=='availability':
        dest=urlsplit(effective or '')
        path=dest.path.casefold()
        if p.service=='notebooklm' and 'unsupported' in parse_qs(dest.query).get('location',[]):
            r.update(status='region_rejected',error='restriction_redirect');return r
        if p.service in ('notebooklm','aistudio') and dest.hostname=='accounts.google.com':
            r.update(status='auth_required',error='sign_in_required');return r
        if any(x in path for x in ('/servicerestricted','/unavailable','/geo-blocked','/region-restricted','/unsupported-country','/unsupported_country')):
            r.update(status='region_rejected',error='restriction_redirect'); return r
        if any(x in lower for x in BLOCK): r.update(status='region_rejected',error='explicit_region_message')
        elif code==401: r.update(status='auth_required',error='credentials_not_supplied')
        elif code and 200<=code<300: r.update(status='http_reachable',error='account_or_playback_not_verified')
        else: r['error']='http_'+str(code)
        return r
    if code in (401,403,429) or not code or not (200<=code<300 or (p.service=='reddit' and code==404) or (not p.follow and p.parser=='cookie' and 300<=code<400)):
        r['error']='http_'+str(code); return r
    if p.parser in ('response_region','country_context') and effective:
        original=urlsplit(p.url).hostname or ''
        final=urlsplit(effective).hostname or ''
        # Only the exact host or a direct www/non-www counterpart.
        if re.sub(r'^www\.', '',original)!=re.sub(r'^www\.', '',final):
            r['error']='cross_origin_redirect'; return r
    try: c,city,node=extract(p,body,headers,effective)
    except (ValueError,TypeError,AttributeError,IndexError): c=city=node=None
    if p.kind=='service_edge_geo' and r['observed_ip']:
        r['family_verified']=ipaddress.ip_address(r['observed_ip']).version==family
        if not proxy and not r['family_verified']:
            r['error']='observed_family_mismatch';return r
    if c or node:
        r.update(country=c,city=city,node=node,status='marker_observed',error=None)
    else: r['error']='marker_unavailable'
    return r

class NativeHTTP:
    """libcurl easy API. Each request starts with a fresh handle, no cookie jar."""
    def __init__(self,ca_file=None):
        self.ca_file=ca_file
        lib=ctypes.util.find_library('curl')
        if not lib: raise RuntimeError('libcurl unavailable')
        self.lib=C.CDLL(lib)
        self.lib.curl_global_init.argtypes=[C.c_long]
        if self.lib.curl_global_init(3): raise RuntimeError('libcurl initialization failed')
        self.lib.curl_easy_init.restype=C.c_void_p
        self.lib.curl_easy_setopt.argtypes=[C.c_void_p,C.c_int]
        self.lib.curl_easy_getinfo.argtypes=[C.c_void_p,C.c_int]
        self.lib.curl_easy_perform.argtypes=[C.c_void_p]
        self.lib.curl_easy_cleanup.argtypes=[C.c_void_p]
        self.lib.curl_slist_append.argtypes=[C.c_void_p,C.c_char_p]
        self.lib.curl_slist_append.restype=C.c_void_p
        self.lib.curl_slist_free_all.argtypes=[C.c_void_p]
        self.lib.curl_easy_strerror.argtypes=[C.c_int]
        self.lib.curl_easy_strerror.restype=C.c_char_p

    def request(self,p,family,bind,proxy,timeout):
        start=time.monotonic(); lib=self.lib; handle=lib.curl_easy_init()
        if not handle: return None,'','','init_failed',0,None
        body=bytearray(); headers=bytearray(); slist=None; keepalive=[]
        CALLBACK=C.CFUNCTYPE(C.c_size_t,C.c_void_p,C.c_size_t,C.c_size_t,C.c_void_p)
        @CALLBACK
        def on_body(ptr,size,n,_):
            count=size*n
            if len(body)+count>12_000_000: return 0
            body.extend(C.string_at(ptr,count)); return count
        @CALLBACK
        def on_header(ptr,size,n,_):
            count=size*n
            data=C.string_at(ptr,count)
            if data.startswith(b'HTTP/'):
                headers.clear(); body.clear()
            if len(headers)+count>100_000: return 0
            headers.extend(data); return count
        def opt(key,value):
            if isinstance(value,str):
                value=C.c_char_p(value.encode()); keepalive.append(value)
            if isinstance(value,int): value=C.c_long(value)
            if lib.curl_easy_setopt(handle,key,value): raise RuntimeError('libcurl_setopt_'+str(key))
        try:
            # CURLOPT_* ABI constants. TLS verification remains enabled.
            for k,v in [(10002,p.url),(10004,proxy or ''),(10177,''),(113,1 if family==4 else 2),
                        (99,1),(155,timeout*1000),(156,min(7,timeout)*1000),(52,int(p.follow)),(68,4),
                        (181,2),(182,2),(10018,'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'),(10102,''),(20011,on_body),(20079,on_header)]:
                opt(k,v)
            if self.ca_file: opt(10065,self.ca_file)
            if bind: opt(10062,bind)
            for h in ('Accept-Language: en-US',*p.headers):
                new=lib.curl_slist_append(slist,h.encode())
                if not new: raise RuntimeError('header_allocation_failed')
                slist=new
            opt(10023,C.c_void_p(slist))
            if p.data:
                opt(10015,p.data); opt(60,len(p.data.encode()))
            rc=lib.curl_easy_perform(handle)
            code=C.c_long(); url=C.c_char_p()
            lib.curl_easy_getinfo(handle,0x200002,C.byref(code))
            lib.curl_easy_getinfo(handle,0x100001,C.byref(url))
            error=lib.curl_easy_strerror(rc).decode(errors='replace') if rc else None
            return code.value or None,body.decode(errors='replace'),headers.decode(errors='replace'),error,round((time.monotonic()-start)*1000),url.value.decode(errors='replace') if url.value else None
        except RuntimeError as e:
            return None,'','',str(e),round((time.monotonic()-start)*1000),None
        finally:
            lib.curl_easy_cleanup(handle)
            if slist: lib.curl_slist_free_all(slist)

def execute(p,family,http,bind='',proxy='',timeout=8,fixture=None,allow_db_v4=False):
    transport_family=family
    if fixture is not None:
        data=fixture.get(p.service+'/'+p.method+'/'+str(family),fixture.get(p.service+'/'+p.method,{}))
        args=(data.get('code'),data.get('body',''),data.get('headers',''),data.get('error','fixture_missing' if not data else None),0,data.get('effective_url',p.url))
    elif http is None:
        args=(None,'','','libcurl_unavailable',None,None)
    else:
        args=http.request(p,family,bind,proxy,timeout)
        # Some databases accept an explicitly named IPv6 target but only
        # expose IPv4 transport. Never use this fallback for service probes.
        if (p.method=='explicit_ip' and family==6 and (not bind or allow_db_v4) and not proxy and args[3]):
            args=http.request(p,4,'','',timeout)
            transport_family=4
    opts=dict(proxy=bool(proxy),transport='fixture' if fixture is not None else 'native')
    primary=classify(p,family,*args,**opts)
    primary['transport_family']=transport_family
    if transport_family!=family: primary['family_verified']=False
    if p.kind=='availability':
        regional=replace(p,kind='service_region',method=p.method+'_region',parser='response_region')
        return [primary,classify(regional,family,*args,**opts)]
    return [primary]

def run(level,families,bind,proxy,timeout,addresses,emit,progress=lambda done,total:None,fixture=None,bind6=''):
    selected=[(p,f) for p in CATALOG if p.level<=level for f in families]
    egress=[(p,f) for p,f in selected if p.kind=='egress']
    remaining=[(p,f) for p,f in selected if p.kind!='egress' and p.method!='host_edge_trace']
    fallbacks=[(p,f) for p,f in selected if p.method=='host_edge_trace']
    try: http=NativeHTTP() if fixture is None else None
    except (OSError,RuntimeError): http=None

    def safe_execute(p,f):
        try:
            chosen_bind=bind or (bind6 if f==6 and not proxy else '')
            if f==6 and p.service=='ipinfo_exit':
                p=replace(p,url='https://v6.ipinfo.io/json')
            records=execute(p,f,http,chosen_bind,proxy,timeout,fixture,allow_db_v4=bool(bind6 and not bind))
            for r in records:
                r['source_bind']=chosen_bind or None if r['transport_family']==f else None
                if r['transport_family']!=f: r['requested_source_bind']=chosen_bind or None
            return records
        except Exception:
            records=execute(p,f,None,bind,proxy,timeout,fixture={})
            for r in records: r.update(error='probe_internal_error',transport='native' if fixture is None else 'fixture')
            return records

    # Discover observed exits first, including disagreement between providers.
    # Limit explicit database lookups to two distinct addresses per family.
    with ThreadPoolExecutor(max_workers=8) as pool:
        initial=list(pool.map(lambda job:safe_execute(*job),egress))
        if level>=2 and not proxy:
            for f in families:
                candidates=[addresses.get(f,'')]+[r['observed_ip'] for group in initial for r in group
                    if r['ip_version']==f and r['status']=='ip_observed' and r['family_verified']]
                valid=[]
                for candidate in candidates:
                    try:addr=ipaddress.ip_address(candidate)
                    except (ValueError,TypeError):continue
                    if addr.version==f and addr not in valid:valid.append(addr)
                for addr in valid[:2]:
                    for s,l,u,path in GEO:
                        label=l+(' · '+str(addr) if len(valid)>1 else '')
                        p=P(s,label,'explicit_ip',u.format(ip=addr),'json','registry' if s in ('ripe','rdap') else 'geoip',path=path)
                        remaining.append((p,f))
        total=len(egress)+len(remaining)+len(fallbacks)
        progress(len(egress),total)
        results=[None]*len(remaining)
        pending={pool.submit(safe_execute,p,f):i for i,(p,f) in enumerate(remaining)}
        for done,job in enumerate(as_completed(pending),len(egress)+1):
            results[pending[job]]=job.result()
            progress(done,total)
        own={(r['service'],r['ip_version']) for group in results for r in group
             if r['kind']=='service_region' and r['country']}
        responding={(r['service'],r['ip_version']) for group in results for r in group
             if r['http_status']}
        edge_pending={}
        edge_results=[None]*len(fallbacks)
        completed=len(egress)+len(remaining)
        for i,(p,f) in enumerate(fallbacks):
            if (p.service,f) in own or (p.service,f) not in responding:
                why='own_region_observed' if (p.service,f) in own else 'service_no_http_response'
                edge_results[i]=[classify(p,f,None,'','',error=why,proxy=bool(proxy),transport='fixture' if fixture is not None else 'native')]
                edge_results[i][0]['source_bind']=bind or (bind6 if f==6 and not proxy else None)
                completed+=1
                continue
            edge_pending[pool.submit(safe_execute,p,f)]=i
        progress(completed,total)
        for done,job in enumerate(as_completed(edge_pending),completed+1):
            edge_results[edge_pending[job]]=job.result()
            progress(done,total)
        # Rate each observed AI or general egress once, without attributing
        # a general exit to a service that did not report it.
        intelligence=[]
        if level>=1:
            exits={}
            for group in results+edge_results:
                for r in group:
                    if (r['service'] in AI_EGRESS and r['kind']=='service_edge_geo'
                        and r['status']=='marker_observed' and r['observed_ip'] and r['family_verified']):
                        addr=ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'],addr),set()).add(r['label'])
            for group in initial:
                for r in group:
                    if r['status']=='ip_observed' and r['observed_ip'] and r['family_verified']:
                        addr=ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global: exits.setdefault((r['ip_version'],addr),set())
            if not proxy and fixture is None:
                for family in families:
                    try:addr=ipaddress.ip_address(addresses.get(family,''))
                    except (ValueError,TypeError):continue
                    if addr.version==family and addr.is_global:exits.setdefault((family,addr),set())
            def rate(addr,labels,family):
                records=[]
                for provider,title in (('netcoffee','Net.Coffee'),('ipnet','ipnet.coffee'),('ipquery','IPQuery')):
                    group=safe_execute(reputation_probe(addr,str(addr)+' · '+title,provider),family)
                    for r in group:r['ai_services']=sorted(labels)
                    records.extend(group)
                    if any(r['status']=='reputation_observed' for r in group): break
                return records
            jobs=[]
            for family in families:
                targets=[(addr,labels) for (f,addr),labels in exits.items() if f==family][:(1 if level==1 else 4)]
                jobs.extend(pool.submit(rate,addr,labels,family) for addr,labels in targets)
            for job in as_completed(jobs):intelligence.extend(job.result())
    for records in initial+results+edge_results:
        for r in records:emit(r)
    for r in intelligence:emit(r)

def main():
    level,families,bind,proxy,timeout,addr4,addr6,live,*extra=sys.argv[1:]
    fixture_path=os.environ.get('VPS_AUDIT_OFFLINE_FIXTURE')
    fixture=None
    if fixture_path:
        with open(fixture_path,encoding='utf-8') as fp: fixture=json.load(fp)
    def progress(done,total):
        if live=='1':
            width=8; fill=done*width//max(total,1)
            print('\r'+'█'*fill+'░'*(width-fill)+f' {done}/{total} · {done*100//max(total,1)}%',end='',file=sys.stderr,flush=True)
    run(int(level),[int(f) for f in families.split()],bind,proxy,int(timeout),{4:addr4,6:addr6},
        lambda r:print(json.dumps(r,ensure_ascii=False,separators=(',',':'))),progress,fixture,bind6=extra[0] if extra else '')
    if live=='1': print('\r'+' '*45+'\r',end='',file=sys.stderr,flush=True)

if __name__=='__main__':
    main()
# END GENERATED SERVICE PROBES
PYPROBES
 if [ "$?" -ne 0 ]; then
  ui_note "$(say 'Ошибка модуля региональных проверок.' 'Region probe backend failed.')" "$YL"
 fi
 if [ -n "${VPS_AUDIT_OFFLINE_FIXTURE:-}" ]; then
  ui_note "$(say 'ТЕСТОВЫЙ РЕЖИМ: сервисные ответы из фикстуры, не из сети.' 'TEST MODE: service responses are fixtures, not live network data.')" "$YL"
 fi
 # Keep full structured records separately from compact display rows.
 view_families=("${families[@]}")
 if [ "$verbose" = 0 ] && [ "${#families[@]}" = 2 ]; then
  read -r active4 active6 < <(python3 - "$probe_file" <<'PYFAMILIES'
import json,sys
seen={4:False,6:False}
for line in open(sys.argv[1]):
 r=json.loads(line)
 if r.get('http_status') and r.get('transport_family')==r.get('ip_version'):
  seen[r['ip_version']]=True
print(int(seen[4]),int(seen[6]))
PYFAMILIES
  )
  if [ "$active4" = 1 ] && [ "$active6" = 0 ]; then
   view_families=(4)
   ui_note "$(say 'IPv6: нет HTTP-ответов.' 'IPv6: no HTTP responses.')" "$YL"
  elif [ "$active4" = 0 ] && [ "$active6" = 1 ]; then
   view_families=(6)
   ui_note "$(say 'IPv4: нет HTTP-ответов.' 'IPv4: no HTTP responses.')" "$YL"
  fi
 fi
 while IFS= read -r record; do rec probe_json "$record"; done < "$probe_file"
 while IFS=$'\t' read -r kind label r4 r6; do
  if [ "$kind" = note ]; then ui_note "$label" "$CN"; continue; fi
  if [ "$kind" = section ]; then
   ui_close
   case "$label" in
    egress) ui_note "$(say 'Наблюдаемые исходящие IP' 'Observed egress addresses')" "$CY";;
    ai_services) ui_heading "$(say 'AI / регионы' 'AI / regions')";;
    google_services) ui_heading "Google / YouTube";;
    media_services) ui_heading "$(say 'Медиа / регионы' 'Media / regions')";;
    service_region) ui_heading "$(say 'Другие сервисы' 'Other services')";;
    availability) ui_note "$(say 'HTTP / доступность (без аккаунта)' 'HTTP / availability (no account)')" "$CY";;
    geoip) ui_note "$(say 'GeoIP — адрес / наблюдение провайдера' 'GeoIP — explicit IP / provider observation')" "$CY";;
    registry) ui_note "$(say 'Регистрация сети' 'Network registration')" "$CY";;
    storefront_region) ui_note "$(say 'Регион витрины (редирект)' 'Storefront market (redirect)')" "$CY";;
    service_edge_geo) ui_note "$(say 'Геолокация клиента на edge сервиса' 'Service edge client geolocation')" "$CY";;
    ip_reputation) ui_note "$(say 'Репутация фактических IP выхода AI (внешние оценки)' 'Observed AI exit IP reputation (external scores)')" "$CY";;
    cdn) ui_note CDN "$CY";;
   esac
   svc_headers=("$(say 'Сервис' 'Service')" 23 14)
   for fam in "${view_families[@]}"; do svc_headers+=("IPv$fam" 19 10); done
   ui_start "${svc_headers[@]}"
   continue
  fi
  cells=("$label" "")
  for fam in "${view_families[@]}"; do
   value=$r4; [ "$fam" = 4 ] || value=$r6
   color=$YL
   case "$value" in '✓ '*) color=$GN;; '○ '*) color=$CN;; '✕ '*) color=$RD;; esac
   cells+=("$value" "$color")
  done
  ui_cells "${cells[@]}"
 done < <(python3 - "$probe_file" "$lang" "$verbose" <<'PYVIEW'
import json,sys
from collections import defaultdict
path,lang,verbose=sys.argv[1:]
def tr(ru,en): return ru if lang=='ru' else en
groups=defaultdict(dict)
labels={}
reputation_rows=defaultdict(list)
exits=defaultdict(list)
for line in open(path,encoding='utf-8'):
 r=json.loads(line)
 kind=r['kind']
 if verbose!='1' and kind=='ip_reputation':
  reputation_rows[(r['ip_version'],r.get('queried_ip'))].append(r);continue
 if verbose!='1' and kind=='egress':
  exits[r['ip_version']].append(r);continue
 if verbose!='1' and kind in ('service_region','availability','service_edge_geo','storefront_region'):
  service=r['service']
  if service in ('chatgpt','claude','sora','gemini','aistudio','notebooklm','grok','mistral','copilot','qwen','perplexity','deepseek','huggingface','poe','meta_ai','kimi','glm','minimax','doubao','qwen_web') or service.endswith('_api') or service.endswith('_cn'):kind='ai_services'
  elif service.startswith(('google','youtube')) or service=='gmail':kind='google_services'
  elif service in ('netflix','spotify','spotify_signup','twitch','disney','max','paramount','primevideo','deezer','hulu','dazn','bbc','itvx','peacock','crunchyroll','apple_tv','discovery'):kind='media_services'
  else:kind='service_region'
  label=labels.setdefault(service,r['label'])
 else: label=r['label']+(' · '+r['method'] if verbose=='1' else '')
 key=(r['service'],label)
 groups[kind].setdefault(key,defaultdict(list))[r['ip_version']].append(r)
def view(rows):
 if not rows:return '—'
 countries=sorted({r['country'] for r in rows if r['country'] and r['kind'] not in ('service_edge_geo','storefront_region')})
 edge=sorted({r['country'] for r in rows if r['country'] and r['kind']=='service_edge_geo'})
 market=sorted({r['country'] for r in rows if r['country'] and r['kind']=='storefront_region'})
 cities=sorted({r['city'] for r in rows if r['city']})
 nodes=sorted({r['node'] for r in rows if r['node']})
 suffix=('*' if not all(r['family_verified'] for r in rows) else '')
 ips=sorted({r['observed_ip'] for r in rows if r['kind']=='egress' and r['status']=='ip_observed'})
 availability=[r for r in rows if r['kind']=='availability']
 regional=[r for r in rows if r['kind']=='service_region']
 reputation=[r for r in rows if r.get('status')=='reputation_observed']
 if reputation:
  r=reputation[0]
  value='○ '+str(r['reputation_score'])+'/100 · '+(tr('доверие','trust') if r['score_direction']=='higher_trust' else tr('риск','risk'))+' · '+({'netcoffee':'Net.Coffee','ipnet':'ipnet.coffee','ipquery':'IPQuery'}[r['service']])+suffix
 elif ips: value='✓ '+', '.join(ips)+suffix
 elif countries:
  value=('✓ ' if len(countries)==1 else '— ')+ '/'.join(countries)+suffix
  if cities and (verbose=='1' or rows[0]['kind'] in ('geoip','registry')):value+=' · '+', '.join(cities)
 elif market: value='○ '+ '/'.join(market)+' [shop]'+suffix
 elif edge: value='○ '+ '/'.join(edge)+' [edge]'+suffix
 elif nodes: value='○ '+', '.join(nodes)+suffix
 else:
  reasons={r.get('error') or '' for r in rows if r['kind']!='service_edge_geo'}
  if 'challenge' in reasons: why=tr('защита','challenge')
  elif reasons and all('resolve' in e.lower() for e in reasons): why='DNS'
  elif reasons and all('connect' in e.lower() or 'timed out' in e.lower() for e in reasons): why=tr('сеть','network')
  elif 'marker_unavailable' in reasons: why='' if verbose!='1' else tr('нет региона','no region')
  else: why=''
  value='—'+(' '+why if why else '')+suffix
 traits={}
 for r in rows:
  for key,val in r.get('ip_traits',{}).items():
   traits.setdefault(key,set()).add(val)
 if traits:
  value+=' · '+', '.join(k+(' +' if v=={True} else ' −' if v=={False} else ' ?') for k,v in sorted(traits.items()))
 if availability:
  states={r['status'] for r in availability}
  if verbose!='1':
   codes=sorted({str(r['http_status']) for r in availability if r['http_status']})
   if 'region_rejected' in states: outcome='✕ '+tr('регион','region')
   elif 'auth_required' in states: outcome=tr('вход','sign-in')
   elif 'http_reachable' in states: outcome=tr('HTTP доступен','HTTP reachable')
   elif 'challenge' in {r.get('error') for r in availability}: outcome=tr('защита','challenge')
   else: outcome=''
   if not (countries or edge or market):
    if outcome:value+=' · '+outcome
   elif 'region_rejected' in states: value+=' · '+outcome
   return value.replace('\t',' ').replace('\n',' ')
  if 'region_rejected' in states:
   outcome='✕ '+tr('регион','region')
  elif 'auth_required' in states:outcome='○ '+tr('нужен ключ','auth required')+' (401)'
  elif 'http_reachable' in states:outcome='○ HTTP '+str(next(r['http_status'] for r in availability if r['status']=='http_reachable'))
  else:
   codes=sorted({str(r['http_status']) for r in availability if r['http_status']})
   outcome='— HTTP '+ '/'.join(codes) if codes else '— HTTP'
  value=(value+' · '+outcome) if regional and (countries or edge or market or value!='—'+suffix) else outcome+suffix
 if verbose=='1':
  r=rows[0];value+=' · '+str(r['http_status'] or '—')+' · '+(str(r['latency_ms'])+' ms' if r['latency_ms'] is not None else '—')
  if r['error']:value+=' · '+r['error']
 return value.replace('\t',' ').replace('\n',' ')
if verbose!='1':
 for family,rows in sorted(exits.items()):
  ips=sorted({r['observed_ip'] for r in rows if r.get('observed_ip') and r['status']=='ip_observed'})
  if ips:
   print('note',f'IPv{family} · '+', '.join(ips),'—','—',sep='\t')
 if reputation_rows:
  print('note',tr('IP SCORE · доверие / 100','IP SCORE · trust / 100'),'—','—',sep='\t')
 for (family,addr),rows in sorted(reputation_rows.items()):
  best=next((r for r in rows if r['status']=='reputation_observed'),None)
  if not addr:continue
  if best:
   name={'netcoffee':'Net.Coffee','ipnet':'ipnet.coffee','ipquery':'IPQuery'}[best['service']]
   score=best['trust_score']
   detail=f"{score:g}/100 · {name}"
   if best['score_direction']=='higher_risk': detail+=f" · risk {best['reputation_score']:g}"
   if best.get('reputation_complete') is False:detail+=' · '+tr('неполные данные','partial')
   if best.get('reputation_type'):detail+=' · '+best['reputation_type']
  else: detail=tr('— нет оценки','— no score')
  print('note',f'IPv{family}  {detail}','—','—',sep='\t')
  if len([k for k in reputation_rows if k[0]==family])>1 or not any(r.get('observed_ip')==addr for r in exits[family]):print('note',addr,'—','—',sep='\t')
  if best and best.get('ai_services'):print('note',f"AI: {len(best['ai_services'])} "+tr('сервисов с этим IP','services on this IP'),'—','—',sep='\t')
for kind in ('egress','ai_services','google_services','media_services','service_region','availability','storefront_region','service_edge_geo','geoip','registry','cdn','ip_reputation'):
 if not groups[kind]:continue
 print('section',kind,'—','—',sep='\t')
 for (_,label),families in groups[kind].items():
  print('row',label,view(families.get(4,[])),view(families.get(6,[])),sep='\t')
PYVIEW
 )
 ui_close
 if python3 - "$probe_file" <<'PYEXIT'
import json,sys
from collections import defaultdict
ips=defaultdict(set)
for line in open(sys.argv[1]):
 r=json.loads(line)
 if r['kind']=='egress' and r['status']=='ip_observed': ips[r['ip_version']].add(r['observed_ip'])
sys.exit(0 if any(len(x)>1 for x in ips.values()) else 1)
PYEXIT
 then ui_note "$(say 'Обнаружено несколько исходящих IP.' 'Multiple egress addresses detected.')" "$YL"
 fi
 # Compare the direct provider country with independent service markers.
 # Disagreement is evidence of different classifications, not proof of routing manipulation.
 while IFS=$'\t' read -r fam baseline detail; do
  [ -n "$detail" ] || continue
  ui_note "IPv$fam · Cloudflare GeoIP $baseline · $(say 'другие региональные маркеры' 'differing service markers'): $detail" "$YL"
 done < <(python3 - "$probe_file" "$verbose" <<'PYDIFF'
import json,sys
from collections import defaultdict
rows=[json.loads(line) for line in open(sys.argv[1])]
base={r['ip_version']:r['country'] for r in rows if r['service']=='cloudflare_geo' and r['country']}
different=defaultdict(set)
for r in rows:
 if r['kind']=='service_region' and r['country'] and r['ip_version'] in base and r['country']!=base[r['ip_version']]:
  different[r['ip_version']].add(r['label']+' '+r['country'])
for f,items in sorted(different.items()):
 print(f,base[f],', '.join(sorted(items)) if sys.argv[2]=='1' else ', '.join(f'{c} ×{sum(x.endswith(" "+c) for x in items)}' for c in sorted({x.rsplit(" ",1)[-1] for x in items})),sep='\t')
PYDIFF
 )
 rm -f -- "$probe_file"
 ui_note "$(say '✓ регион · ○ edge/витрина · — неизвестно' '✓ region · ○ edge/storefront · — unknown')" "$DM"
 [ -z "$proxy" ] || ui_note "$(say '* Семейство выхода SOCKS или транспорта запроса не подтверждено.' '* SOCKS exit or query transport family unverified.')" "$YL"
elif [ "$services_level" = none ]; then
 row 'Сервисы' "$(say 'отключены' 'disabled')"
else
 row 'Сервисы' 'Python 3 is not installed'
fi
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
 ui_close
else
 coverage=""
 for fam in "${families[@]}"; do
  count=$sum4; [ "$fam" = 4 ] || count=$sum6
  coverage+="IPv$fam $count · "
 done
 ui_note "$(say 'Регионы сервисов' 'Service regions'): ${coverage}$((SECONDS-started_seconds)) $(say 'с' 's')" "$CN"
 [ "$conflict_count" = 0 ] || ui_note "$(say 'Противоречивые региональные маркеры' 'Conflicting country markers'): $conflict_count" "$YL"
fi
if [ "$awg_status" = 'not detected' ]; then
 ui_note "$(say 'AmneziaWG: модуль не найден.' 'AmneziaWG: module not detected.')" "$YL"
fi
if [ "$fw6" = 0 ] && valid 6 "$ip6_status"; then
 ui_note "$(say 'IPv6 VPN: внешний IPv6 есть, но IPv6 forwarding отключён.' 'IPv6 VPN: outbound IPv6 is available but forwarding is disabled.')" "$YL"
fi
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
obj={
 'schema_version':2,
 'tool':{'name':'VPS Audit','version':'0.8.0'},
 'generated_at_utc':datetime.now(timezone.utc).isoformat(),
 'profile':sys.argv[3],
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
if sys.argv[2]=='-':
 print(json.dumps(obj,indent=2,ensure_ascii=False))
else:
 fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: json.dump(obj,f,indent=2,ensure_ascii=False)

PY
 if [ "$json" = "-" ]; then :; else ui_note "JSON: $json" "$DM"; fi
fi
