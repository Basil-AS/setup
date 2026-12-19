#!/usr/bin/env bash
# Самодостаточный клиент тестовых узлов МТС; Bash + Python 3 (stdlib).
if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' 'Ошибка: требуется Python 3. Debian/Ubuntu: apt install -y python3 iperf3' >&2
    exit 2
fi
PYTHONIOENCODING=utf-8 python3 - "$@" <<'PYTHON'
import argparse
import csv
import datetime
import errno
import ipaddress
import json
import math
import os
import platform
import re
import shutil
import selectors
import socket
import statistics
import subprocess
import sys
import time
import textwrap
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

VERSION = "2.1.0"
PROFILES = {"quick":"Быстрый", "standard":"Обычный", "full":"Полный", "max":"Максимальный"}
SERVERS = [
    ("msk", "Москва", "st.mtsws.net", "Moscow", "433st.st.mtsws.net", "speedtest.mtu.ru", "librarian.comstar.ru", "vologdast.st.mtsws.net", "novosibirskst.st.mtsws.net"),
    ("reutov", "Реутов", "mskst.st.mtsws.net", "Reutov"),
    ("spb", "Санкт-Петербург", "spbst.st.mtsws.net", "Saint-Petersburg"),
    ("vol", "Вологда", "volst.st.mtsws.net", "Vologda"),
    ("yar", "Ярославль", "yarst.st.mtsws.net", "Yaroslavl"),
    ("knd", "Краснодар", "kndst.st.mtsws.net", "Krasnodar"),
    ("kaz", "Казань", "kazst.st.mtsws.net", "Kazan"),
    ("tum", "Тюмень", "tumst.st.mtsws.net", "Tyumen"),
    ("nor", "Норильск", "norst.st.mtsws.net", "Norilsk"),
    ("nsk", "Новосибирск", "nskst.st.mtsws.net", "Novosibirsk"),
    ("irk", "Иркутск", "irkst.st.mtsws.net", "Irkutsk"),
    ("ykt", "Якутск", "yktst.st.mtsws.net", "Yakutsk"),
    ("vldv", "Владивосток", "vldvst.st.mtsws.net", "Vladivostok"),
    ("sah", "Южно-Сахалинск", "sahst.st.mtsws.net", "Sakhalin"),
    ("pk", "Петропавловск-Камчатский", "pkst.st.mtsws.net", "Kamchatka"),
]
LABEL = {"upload": "Отдача", "download": "Приём", "bidir": "Дуплекс", "check": "Порт"}
ST = {"OK": "Готово", "BUSY": "Занят", "FAIL": "Ошибка", "TIMEOUT": "Таймаут",
      "NO_DNS": "Нет DNS", "DNS_TIMEOUT": "DNS таймаут", "NO_ROUTE": "Нет маршрута",
      "REFUSED": "Отказ", "UNSUPPORTED": "Не поддерж.", "CANCELLED": "Отменён"}
PALETTE = {"OK": "32", "BUSY": "33", "FAIL": "31", "TIMEOUT": "31",
           "NO_DNS": "33", "DNS_TIMEOUT": "33", "NO_ROUTE": "33", "REFUSED": "31",
           "UNSUPPORTED": "33", "CANCELLED": "90"}
FIELDS = ["city", "hostname", "ip_family", "address", "protocol", "mode", "streams",
          "status", "attempts", "udp_rate", "upload_mbps", "download_mbps", "upload_retransmits",
          "download_retransmits", "upload_sender_mbps", "download_sender_mbps", "upload_bytes", "download_bytes", "udp_lost_percent",
          "udp_jitter_ms", "rtt_ms", "local_cpu_percent", "remote_cpu_percent",
          "test_seconds", "error"]
COLOR = False
WIDTH = 79
LIVE = False

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR else s

def visible_width(value):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in value)

def pad(value, width, align="left"):
    spaces = " " * max(0, width-visible_width(value))
    return spaces+value if align == "right" else value+spaces

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский":"П.-Камчатский","Санкт-Петербург":"С.-Петербург", "Южно-Сахалинск":"Ю.-Сахалинск"}
    return aliases.get(name,name) if visible_width(name)>width else name

def wrap_cell(value, width):
    """Wrap without dropping long addresses or status text."""
    parts, part = [], ""
    for c in str(value):
        if c == "\n":
            parts.append(part)
            part = ""
        elif visible_width(part+c) > width and part:
            parts.append(part)
            part = c
        else:
            part += c
    parts.append(part)
    return parts

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    print(paint(title, "1;36"))
    line()

def status_cell(status):
    return (ST.get(status, status) if status else "—", PALETTE.get(status, "90"))

def status_text(status):
    return paint(*status_cell(status))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None):
        self.headers = headers
        self.widths = list(ideal)
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.separator = " │ "
        sep_width = visible_width(self.separator)*(len(headers)-1)+4
        self.vertical = sum(minimum)+sep_width > self.limit
        while not self.vertical and sum(self.widths)+sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i:self.widths[i]-minimum[i])
            self.widths[pos] -= 1
        if not self.vertical:
            extra = self.limit - sum(self.widths)-sep_width
            flexible = max(range(len(headers)),key=lambda i:ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths)+sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            print(paint(left+middle.join("─"*(w+2) for w in self.widths)+right, "90"), flush=True)

    def start(self):
        if not self.vertical:
            self.rule("┌","┬","┐")
            self.row([(h,"1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [c if isinstance(c,tuple) else (str(c),"") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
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
            result.append(paint("│ ", "90")+paint(self.separator, "90").join(fields)+paint(" │", "90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical:
            line(self.limit)

    def finish(self):
        self.rule("└","┴","┘")

def short_note(text, color=""):
    for chunk in textwrap.wrap(text, width=max(10,WIDTH-2), break_long_words=True, break_on_hyphens=False) or [""]:
        print("  "+(paint(chunk,color) if color else chunk), flush=True)

def metric_cell(value, digits=1, color=""):
    return (number(value,digits),color or ("90" if value is None else ""))

def measurement_cell(row, key):
    if not row:
        return ("—", "90")
    if row.get("status") != "OK":
        return status_cell(row.get("status"))
    return metric_cell(row.get(key),1,"32")

def number(value, digits=1):
    if value is None:
        return "—"
    return f"{value:,.{digits}f}".replace(",", " ").replace(".", ",")

def rate(value):
    return number(value, 1)

def human_bytes(value):
    for scale, unit in [(2**40, "ТиБ"), (2**30, "ГиБ"), (2**20, "МиБ"), (2**10, "КиБ")]:
        if value >= scale:
            return f"{number(value/scale, 2)} {unit}"
    return f"{number(value, 0)} Б"

def duration(seconds):
    sec = max(0, round(seconds))
    return f"{sec//60} мин {sec%60:02d} с" if sec >= 60 else f"{sec} с"

def bounded(low, high):
    def convert(raw):
        try:
            val = int(raw, 10)
        except ValueError:
            raise argparse.ArgumentTypeError("требуется целое число")
        if not low <= val <= high:
            raise argparse.ArgumentTypeError(f"допустимо {low}–{high}")
        return val
    return convert

class Parser(argparse.ArgumentParser):
    def format_usage(self):
        return super().format_usage().replace("usage:", "Запуск:", 1)

    def format_help(self):
        return super().format_help().replace("usage:", "Запуск:", 1)

    def error(self, message):
        for en, ru in (("unrecognized arguments:", "неизвестные параметры:"), ("expected one argument", "требуется значение"), ("not allowed with argument", "несовместим с параметром"), ("argument ", "параметр ")):
            message = message.replace(en, ru)
        self.print_usage(sys.stderr)
        self.exit(2, f"Ошибка параметров: {message}\n")

def parse_args(argv):
    p = Parser(prog="iperf-mts.sh", add_help=False,
               usage="iperf-mts.sh [--all | --server ИМЯ] [-4 | -6] [параметры]",
               description="Тест сети МТС. Без параметров — меню в терминале; без терминала — Москва, IPv4/IPv6, TCP.")
    p._positionals.title = "Аргументы"
    p._optionals.title = "Параметры"
    p.add_argument("-h", "--help", action="help", help="справка")
    p.add_argument("--version", action="version", version=VERSION, help="версия")
    p.add_argument("--all", action="store_true", help="все 15 регионов, последовательно")
    p.add_argument("--server", action="append", default=[], metavar="ИМЯ", help="город, короткий код или домен (можно повторять)")
    p.add_argument("--list", action="store_true", help="список серверов")
    family = p.add_mutually_exclusive_group()
    family.add_argument("-4", "--ipv4", dest="family", action="store_const", const=4, help="только IPv4")
    family.add_argument("-6", "--ipv6", dest="family", action="store_const", const=6, help="только IPv6")
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--upload", dest="mode", action="store_const", const="upload", help="только отдача")
    mode.add_argument("--download", dest="mode", action="store_const", const="download", help="только приём")
    mode.add_argument("--bidir", dest="mode", action="store_const", const="bidir", help="TCP в обе стороны одновременно")
    profiles = p.add_mutually_exclusive_group()
    for flag, profile, help_text in [
        ("--quick", "quick", "один TCP-дуплекс, 5 с"),
        ("--standard", "standard", "TCP-дуплекс и раздельные направления (по умолчанию)"),
        ("--full", "full", "TCP-дуплекс, TCP 1 и N потоков, UDP в обе стороны"),
        ("--max", "max", "TCP 1/4/N потоков, дуплекс, два уровня UDP"),
    ]:
        profiles.add_argument(flag, dest="profile", action="store_const", const=profile, help=help_text)
    p.set_defaults(profile="standard")
    p.add_argument("--interactive", action="store_true", help="открыть меню")
    p.add_argument("--non-interactive", action="store_true", help="без меню, даже без других параметров")
    p.add_argument("--udp", action="store_true", help="добавить UDP (один поток; при --bidir отдельно отдача/приём)")
    p.add_argument("--udp-rate", default=None, metavar="СКОРОСТЬ", help="верхняя скорость UDP (100M; максимум 250M по умолчанию)")
    p.add_argument("-t", "--time", type=bounded(1, 300), default=None, metavar="СЕК", help="время теста (5 с быстрый, остальные 10 с)")
    p.add_argument("-P", "--parallel", type=bounded(1, 32), default=None, metavar="N", help="TCP-потоки (4; максимум 8 по умолчанию)")
    p.add_argument("--port", type=bounded(1, 65535), default=3333, metavar="ПОРТ", help="порт iPerf3, по умолчанию 3333")
    p.add_argument("--retries", type=bounded(0, 20), default=5, metavar="N", help="число повторов при занятости, по умолчанию 5")
    p.add_argument("--retry-delay", type=bounded(1, 300), default=15, metavar="СЕК", help="начальное ожидание BUSY, по умолчанию 15 с")
    p.add_argument("--precheck", action="store_true", help="только DNS, ICMP и TCP-порт, без нагрузки")
    p.add_argument("--no-ping", action="store_true", help="не измерять ICMP RTT")
    zero = p.add_mutually_exclusive_group()
    zero.add_argument("--zero-copy", dest="zero_copy", action="store_true", help="TCP zero-copy (-Z)")
    zero.add_argument("--no-zero-copy", dest="zero_copy", action="store_false", help="не использовать TCP zero-copy")
    p.set_defaults(zero_copy=None)
    p.add_argument("--omit", type=bounded(0, 30), default=0, metavar="СЕК", help="разогрев TCP перед измерением")
    p.add_argument("--no-live", action="store_true", help="без текущей скорости в терминале")
    p.add_argument("--out", metavar="КАТАЛОГ", help="сохранить CSV, JSON и журналы в отдельный каталог запуска")
    p.add_argument("--no-color", action="store_true", help="без ANSI-цветов")
    a = p.parse_args(argv)
    if a.profile in ("full","max") and a.mode:
        p.error("--full/--max нельзя сочетать с выбором направления")
    if a.interactive and a.non_interactive:
        p.error("--interactive и --non-interactive несовместимы")
    if a.time is None:
        a.time = 5 if a.profile == "quick" else 10
    if a.parallel is None:
        a.parallel = 8 if a.profile == "max" else 4
    if a.udp_rate is None:
        a.udp_rate = "250M" if a.profile == "max" else "100M"
    if a.zero_copy is None:
        a.zero_copy = a.profile == "max"
    if not re.fullmatch(r"[1-9][0-9]{0,8}[KMG]?", a.udp_rate):
        p.error("--udp-rate: число с необязательным суффиксом K, M или G")
    return a

def interactive_menu(tty):
    """Read from the controlling terminal: stdin contains the downloaded script."""
    def ask(prompt, default, validate=lambda x: True):
        while True:
            print(f"  {prompt} [{default}]: ",end="",flush=True)
            answer = tty.readline()
            if not answer:
                raise KeyboardInterrupt
            answer = answer.strip() or str(default)
            if answer.casefold() in ("q", "quit", "выход"):
                raise KeyboardInterrupt
            if validate(answer):
                return answer
            print("  Некорректный выбор. Повторите или q для выхода.",flush=True)
    def choose(title, options, default="1"):
        section(title)
        table = Table(["№", "Вариант"], [3, min(70, WIDTH-6)], [2, 15], right=(0,))
        table.start()
        for i, option in enumerate(options,1):
            table.row([i,option])
        table.finish()
        return int(ask("Выбор", default, lambda x: x.isascii() and x.isdigit() and 1 <= int(x) <= len(options)))
    def integer(prompt, default, lo, hi):
        return ask(prompt, default, lambda x: x.isascii() and x.isdigit() and lo <= int(x) <= hi)
    def city_numbers(raw):
        selected = []
        try:
            for token in re.split(r"[,\s]+", raw.strip()):
                if not re.fullmatch(r"[0-9]+(?:-[0-9]+)?",token):
                    return []
                first, _, last = token.partition("-")
                lo, hi = int(first), int(last or first)
                if not 1 <= lo <= hi <= len(SERVERS):
                    return []
                selected.extend(range(lo,hi+1))
        except ValueError:
            return []
        return list(dict.fromkeys(selected))
    title_banner()
    short_note("Enter — вариант по умолчанию; q — выход на любом этапе.")
    args = []
    region = choose("01 / ГЕОГРАФИЯ", ["Москва", "Москва и Реутов", "Все 15 регионов", "Выбрать города вручную",
        "Европейская часть (7 узлов)", "Урал и Сибирь (4 узла)", "Дальний Восток (4 узла)"])
    if region == 2:
        args += ["--server","msk","--server","reutov"]
    elif region == 3:
        args += ["--all"]
    elif region == 4:
        listing = Table(["№","Город","Узел"],[3,24,30],[2,12,14],right=(0,))
        listing.start()
        for i, (_,city,host,*_) in enumerate(SERVERS,1):
            listing.row([i,city,host])
        listing.finish()
        raw = ask("Номера через запятую или диапазон (1,3,7-10)", "1", lambda x: bool(city_numbers(x)))
        for i in city_numbers(raw):
            args += ["--server",SERVERS[i-1][0]]
    elif region in (5,6,7):
        group = {5:SERVERS[:7],6:SERVERS[7:11],7:SERVERS[11:]}[region]
        for server in group:
            args += ["--server",server[0]]
    family = choose("02 / СЕМЕЙСТВО IP", ["IPv4 + IPv6","Только IPv4","Только IPv6"])
    if family != 1:
        args.append("-4" if family == 2 else "-6")
    profile = choose("03 / РЕЖИМ И ПОЛНОТА", [
        "Быстрый — TCP-дуплекс, один замер на IP",
        "Обычный — дуплекс + отдельные отдача и приём",
        "Полный — TCP 1/N потоков + дуплекс + UDP",
        "Максимальный — все TCP-направления 1/4/N + два уровня UDP",
        "Только отдача TCP", "Только приём TCP",
        "Только доступность (DNS / TCP / ICMP)",
        "Настроить вручную"], default="2")
    flags = {1:"--quick",2:"--standard",3:"--full",4:"--max",5:"--upload",6:"--download",7:"--precheck"}
    if profile in flags:
        args.append(flags[profile])
    if profile == 8:
        d = choose("04 / НАПРАВЛЕНИЕ TCP", ["Дуплекс и раздельные замеры","Только дуплекс","Только отдача","Только приём"])
        args += {1:[],2:["--bidir"],3:["--upload"],4:["--download"]}[d]
        if choose("UDP",["Без UDP","UDP в выбранных направлениях"]) == 2:
            args.append("--udp")
    if profile != 7:
        section("ПАРАМЕТРЫ ИЗМЕРЕНИЯ")
        args += ["-t",integer("Секунд на замер (1–300)",5 if profile==1 else 10,1,300)]
        args += ["-P",integer("TCP-потоки (1–32)",8 if profile==4 else 4,1,32)]
        if profile in (3,4) or "--udp" in args:
            args += ["--udp-rate", ask("Целевой лимит UDP", "250M" if profile==4 else "100M",
                        lambda x: bool(re.fullmatch(r"[1-9][0-9]{0,8}[KMG]?",x)))]
        if profile == 8:
            if choose("ZERO-COPY",["Обычный TCP","Zero-copy (-Z)"]) == 2:
                args.append("--zero-copy")
            args += ["--omit",integer("Разогрев TCP, секунд (0–30)",0,0,30)]
        args += ["--retries",integer("Повторов при занятости (0–20)",5,0,20)]
    if choose("ДИАГНОСТИКА ICMP",["Измерить пинг после скорости","Не измерять пинг"]) == 2:
        args.append("--no-ping")
    if choose("СОХРАНЕНИЕ ОТЧЁТА",["Только терминал","CSV, JSON и журналы в ./mts-reports"]) == 2:
        args += ["--out","mts-reports"]
    a = parse_args(args)
    servers = select_servers(a)
    count = len(plan_tasks(servers,a))
    section("ПОДТВЕРЖДЕНИЕ")
    settings_table(a, servers, count)
    if not a.precheck:
        short_note("TCP без ограничения скорости; тест расходует сетевой трафик. Время ожидания BUSY не включено.","33")
    confirm = choose("ЗАПУСК",["Начать тестирование","Вернуться к началу","Отмена"])
    if confirm == 1:
        return a
    if confirm == 3:
        raise KeyboardInterrupt
    return None


def select_servers(a):
    if not a.server:
        return SERVERS if a.all else SERVERS[:1]
    result = []
    for name in a.server:
        for entry in SERVERS:
            if name.casefold() in [x.casefold() for x in entry]:
                if entry not in result:
                    result.append(entry)
                break
        else:
            raise ValueError(f"Неизвестный сервер: {name}. Используйте --list.")
    return result

def output_of(cmd, timeout):
    return subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8",
                          errors="replace", timeout=timeout, env={**os.environ, "LC_ALL": "C"})

def resolve(host, family):
    # Ограничиваем время DNS даже при зависшем системном резолвере.
    code = "import socket,sys,json; print(json.dumps(sorted(set(a[4][0] for a in socket.getaddrinfo(sys.argv[1],None,int(sys.argv[2]),socket.SOCK_STREAM)))))"
    try:
        proc = output_of([sys.executable, "-c", code, host, str(socket.AF_INET if family == 4 else socket.AF_INET6)], 6)
        addresses = json.loads(proc.stdout) if proc.returncode == 0 else []
        addresses = [x for x in addresses if ipaddress.ip_address(x).version == family]
        return ("OK", addresses) if addresses else ("NO_DNS", [])
    except subprocess.TimeoutExpired:
        return "DNS_TIMEOUT", []
    except (OSError, ValueError, TypeError):
        return "NO_DNS", []

def probe(addr, port, family):
    try:
        with socket.socket(socket.AF_INET if family == 4 else socket.AF_INET6, socket.SOCK_STREAM) as s:
            s.settimeout(3)
            start = time.monotonic()
            s.connect((addr, port))
            return "OK", (time.monotonic()-start)*1000, ""
    except socket.timeout:
        return "TIMEOUT", None, "Истекло время подключения"
    except OSError as e:
        status = "REFUSED" if e.errno == errno.ECONNREFUSED else "NO_ROUTE" if e.errno in (errno.ENETUNREACH, errno.EHOSTUNREACH) else "FAIL"
        return status, None, str(e)

def ping(addr, family):
    if not shutil.which("ping"):
        return None, None
    cmd = ["ping", f"-{family}", "-n", "-c", "3"]
    if platform.system() == "Linux":
        cmd += ["-W", "1", "-w", "4"]
    cmd.append(addr)
    try:
        p = output_of(cmd, 6)
        output = p.stdout
    except subprocess.TimeoutExpired as e:
        output = (e.stdout or b"").decode("utf-8","replace") if isinstance(e.stdout,bytes) else e.stdout or ""
    except OSError:
        return None, None
    loss = re.search(r"([0-9.]+)% packet loss", output)
    avg = re.search(r"(?:rtt|round-trip).*?=\s*[0-9.]+/([0-9.]+)/", output)
    return float(avg[1]) if avg else None, float(loss[1]) if loss else None

def metric(d, key):
    value = d.get(key) if isinstance(d, dict) else None
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0 else None

def speed(d):
    bps = metric(d, "bits_per_second")
    return bps/1e6 if bps is not None else None

def error_status(message):
    msg = message.lower()
    if re.search(r"server (?:is )?busy", msg):
        return "BUSY"
    if "timed out" in msg or "timeout" in msg:
        return "TIMEOUT"
    if "network is unreachable" in msg or "no route to host" in msg:
        return "NO_ROUTE"
    if "connection refused" in msg:
        return "REFUSED"
    if any(x in msg for x in ("unrecognized option", "unknown option", "unsupported", "not supported")):
        return "UNSUPPORTED"
    return "FAIL"

def interpret(stdout, stderr, rc, task):
    row = {**task, "status": "OK", "error": ""}
    try:
        obj = json.loads(stdout)
        if not isinstance(obj, dict):
            obj = {}
    except (ValueError, TypeError):
        obj = {}
    err = str(obj.get("error") or "")
    combined = "\n".join((err, stderr, stdout if not obj else ""))
    if err or rc or error_status(combined) == "BUSY":
        message = err or stderr.strip() or (stdout.strip() if not obj else "") or f"iPerf3 завершился с кодом {rc}"
        row.update(status="TIMEOUT" if rc == 124 else error_status(combined), error=message)
        return row
    e = obj.get("end")
    if not isinstance(e, dict):
        row.update(status="FAIL", error="Нет корректной итоговой секции JSON")
        return row
    sent = e.get("sum_sent") or {}
    recv = e.get("sum_received") or {}
    mode = task["mode"]
    if task["protocol"] == "TCP":
        # Для обеих сторон используем полученную, а не отправленную скорость.
        for direction, s, r in (
            ("upload", sent, recv),
            ("download", sent if mode == "download" else e.get("sum_sent_bidir_reverse") or {},
             recv if mode == "download" else e.get("sum_received_bidir_reverse") or {}),
        ):
            if mode not in (direction, "bidir"):
                continue
            row[direction+"_mbps"] = speed(r)
            row[direction+"_sender_mbps"] = speed(s)
            row[direction+"_bytes"] = metric(r, "bytes")
            row[direction+"_retransmits"] = metric(s, "retransmits")
    else:
        # Старые версии показывают только end.sum; не выдаём sender-only за receiver.
        # Legacy sum may combine sender bitrate with receiver loss. Only use it
        # if it is explicitly a receiver aggregate.
        legacy = e.get("sum") or {}
        r = recv if speed(recv) is not None and metric(recv, "lost_percent") is not None else legacy if legacy.get("sender") is False else {}
        if metric(r, "lost_percent") is not None:
            row[mode+"_mbps"] = speed(r)
            row[mode+"_bytes"] = metric(r, "bytes")
            row["udp_lost_percent"] = metric(r, "lost_percent")
            row["udp_jitter_ms"] = metric(r, "jitter_ms")
    directions = ("upload", "download") if mode == "bidir" else (mode,)
    if any(row.get(x+"_mbps") is None for x in directions):
        row.update(status="UNSUPPORTED" if task["protocol"] == "UDP" else "FAIL", error="Нет подтверждённой скорости получателя в JSON; см. исходный отчёт")
        return row
    # mean_rtt — TCP RTT отправителя в микросекундах, обычно доступен для локального sender.
    rtts = [metric(x.get("sender"), "mean_rtt") for x in (e.get("streams") or []) if isinstance(x, dict)]
    rtts = [x for x in rtts if x is not None and x > 0]
    row["rtt_ms"] = statistics.mean(rtts)/1000 if rtts else None
    cpu = e.get("cpu_utilization_percent") or {}
    row["local_cpu_percent"] = metric(cpu, "host_total")
    row["remote_cpu_percent"] = metric(cpu, "remote_total")
    row["test_seconds"] = metric(recv, "seconds")
    return row

def udp_rates(a):
    if a.profile != "max":
        return [a.udp_rate]
    raw = a.udp_rate
    cap = int(raw.rstrip("KMG")) * {"K":1000,"M":10**6,"G":10**9}.get(raw[-1],1)
    # Two explicitly bounded target levels; no unlimited UDP.
    return list(dict.fromkeys([str(max(1,cap//2)), str(cap)]))

def tasks_for(server, family, addr, a):
    code, city, host, *_ = server
    if a.precheck:
        settings = [("TCP", "check", 0, None)]
    else:
        modes = [a.mode] if a.mode else ["bidir"] if a.profile == "quick" else ["bidir","upload","download"]
        # Duplex at N streams first. Extra single-stream baselines follow.
        settings = [("TCP", mode, a.parallel, None) for mode in modes]
        if a.profile == "full":
            settings += [("TCP",mode,1,None) for mode in ("upload","download") if a.parallel != 1]
        elif a.profile == "max":
            for n in dict.fromkeys([1,min(4,a.parallel)]):
                if n != a.parallel:
                    settings += [("TCP",mode,n,None) for mode in ("bidir","upload","download")]
        if a.udp or a.profile in ("full","max"):
            udp_modes = modes if a.mode in ("upload","download") else ["upload","download"]
            settings += [("UDP",mode,1,target) for target in udp_rates(a) for mode in udp_modes]
    return [dict(code=code,city=city,hostname=host,ip_family=family,address=addr,
                 protocol=protocol,mode=mode,streams=n,udp_rate=target)
            for protocol,mode,n,target in settings]

def plan_tasks(servers, a):
    batches = [tasks_for(server,family,None,a) for server in servers
               for family in ([a.family] if a.family else [4,6])]
    # Round-robin across endpoints: get a speed result from each before deep tests.
    return [batch[i] for i in range(max(map(len,batches),default=0)) for batch in batches if i<len(batch)]

def task_seconds(task,a):
    return 0 if task["mode"]=="check" else a.time + (a.omit if task["protocol"]=="TCP" else 0)

def stream_run(cmd, timeout, on_interval):
    """Drain both pipes; reconstruct the standard JSON from streaming events."""
    obj, raw, errors = {}, [], []
    deadline = time.monotonic()+timeout
    with subprocess.Popen(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,
                          env={**os.environ,"LC_ALL":"C"}) as proc:
        pending = b""
        def consume(line):
            text = line.decode("utf-8","replace")
            raw.append(text)
            try:
                event = json.loads(text)
                kind, data = event.get("event"),event.get("data")
            except (ValueError,AttributeError):
                return
            if kind == "interval" and isinstance(data,dict):
                obj.setdefault("intervals",[]).append(data)
                on_interval(data)
            elif kind in ("start","end") and isinstance(data,dict):
                obj[kind] = data
            elif kind == "error":
                obj["error"] = data.get("error",str(data)) if isinstance(data,dict) else str(data)
            elif isinstance(event,dict) and event.get("error"):
                obj["error"] = event["error"]
        try:
            with selectors.DefaultSelector() as selector:
                selector.register(proc.stdout,selectors.EVENT_READ,"out")
                selector.register(proc.stderr,selectors.EVENT_READ,"err")
                while selector.get_map():
                    remaining = deadline-time.monotonic()
                    if remaining <= 0:
                        raise subprocess.TimeoutExpired(cmd,timeout)
                    for key,_ in selector.select(remaining):
                        chunk = os.read(key.fileobj.fileno(),65536)
                        if not chunk:
                            selector.unregister(key.fileobj)
                            continue
                        if key.data == "err":
                            errors.append(chunk)
                        else:
                            pending += chunk
                            while b"\n" in pending:
                                one,pending = pending.split(b"\n",1)
                                consume(one)
                if pending:
                    consume(pending)
            rc = proc.wait(timeout=max(0.1,deadline-time.monotonic()))
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
            rc = 124
            errors.append("Истекло время выполнения iPerf3".encode())
        except BaseException:
            proc.kill()
            proc.wait()
            raise
    return json.dumps(obj), b"".join(errors).decode("utf-8","replace"), rc, "\n".join(raw)

def test_task(task, a, attempt, out, on_interval=None):
    if task["mode"] == "check":
        status, rtt, error = probe(task["address"], a.port, task["ip_family"])
        return {**task, "status": status, "rtt_ms": rtt, "error": error}
    cmd = ["iperf3", "-c", task["address"], "-p", str(a.port), f"-{task['ip_family']}",
           "-t", str(a.time), "--connect-timeout", "3000"]
    if task["protocol"] == "TCP":
        cmd += ["-P", str(task["streams"])]
        if a.zero_copy:
            cmd += ["-Z"]
        if a.omit:
            cmd += ["-O",str(a.omit)]
    else:
        cmd += ["-u", "-b", task["udp_rate"] or a.udp_rate]
    if task["mode"] == "download":
        cmd.append("-R")
    elif task["mode"] == "bidir":
        cmd.append("--bidir")
    stream = on_interval is not None
    raw = None
    try:
        if stream:
            stdout,stderr,rc,raw = stream_run(cmd+["--json-stream","--forceflush"],task_seconds(task,a)+30,on_interval)
        else:
            p = output_of(cmd+["-J"],task_seconds(task,a)+30)
            stdout, stderr, rc = p.stdout, p.stderr, p.returncode
    except subprocess.TimeoutExpired as e:
        stdout = (e.stdout or b"").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else e.stdout or ""
        stderr = "Истекло время выполнения iPerf3"
        rc = 124
    except OSError as e:
        stdout, stderr, rc = "", str(e), 1
    if out:
        target = "_b"+task["udp_rate"] if task.get("udp_rate") else ""
        name = f"{task['code']}_ipv{task['ip_family']}_{task['protocol'].lower()}_{task['mode']}_p{task['streams']}{target}_a{attempt}"
        (out / (name+".json")).write_text(stdout, encoding="utf-8")
        (out / (name+".stderr")).write_text(stderr, encoding="utf-8")
        if raw is not None:
            (out/(name+".jsonl")).write_text(raw,encoding="utf-8")
    return interpret(stdout, stderr, rc, task)

def task_label(r):
    if r["mode"]=="check":
        return "TCP порт"
    if r["protocol"]=="UDP":
        target = r.get("udp_rate") or ""
        if target.isdigit():
            target = f"{int(target)/1e6:g}M"
        return f"UDP {target} {'↑' if r['mode']=='upload' else '↓'}"
    return f"TCP P{r['streams']} "+{"bidir":"↕","upload":"↑","download":"↓"}[r["mode"]]

def results_table():
    return Table(["№","Город","IP","Тест","↑ Мбит/с","↓ Мбит/с","Статус"],
                 [7,24,4,14,13,13,14],[7,13,4,9,8,8,7],right=(0,4,5))

def result_cells(row, index, temporary=False):
    ok = temporary or row.get("status")=="OK"
    return [index,row["city"],f"IPv{row['ip_family']}",task_label(row),
            metric_cell(row.get("upload_mbps") if ok else None,1,"32" if ok else ""),
            metric_cell(row.get("download_mbps") if ok else None,1,"36" if ok else ""),
            (row["status"],"33") if temporary else ({"NO_ROUTE":"Нет сети","DNS_TIMEOUT":"DNS сбой","UNSUPPORTED":"Не подд.","CANCELLED":"Отмена"}.get(row.get("status"),ST.get(row.get("status"),row.get("status","—"))),PALETTE.get(row.get("status"),"90"))]

class Progress:
    def __init__(self, total=None):
        self.total = total
        self.table = results_table()
        self.table.start()
        self.active = False
        self.live = LIVE and not self.table.vertical
    def clear(self):
        if self.active:
            print("\r"+" "*self.table.total+"\r",end="",flush=True)
            self.active = False
    def label(self,index):
        return f"{index}/{self.total}" if self.total else index
    def update(self,task,index,status,data=None):
        if not self.live:
            return
        row = {**task,"status":status}
        if data:
            mode = task["mode"]
            for direction in ("upload","download"):
                if mode in (direction,"bidir"):
                    key = "sum_bidir_reverse" if mode=="bidir" and direction=="download" else "sum"
                    row[direction+"_mbps"] = speed(data.get(key))
        lines = self.table.render(result_cells(row,self.label(index),True))
        self.clear()
        if len(lines)==1:
            print("\r"+lines[0],end="",flush=True)
            self.active = True
    def done(self,row,index):
        self.clear()
        self.table.row(result_cells(row,self.label(index)))
    def finish(self):
        self.clear()
        self.table.finish()

def run_queue(tasks, a, runner, rows, clock=time.monotonic, sleep=time.sleep, on_result=None, progress=None):
    ready = defaultdict(float)
    busy_streak = Counter()
    queue = [(t, 1) for t in tasks]
    total = len(tasks)
    done = 0
    progress = progress or Progress(total)
    try:
        while queue:
            now = clock()
            index = next((i for i,(t,_) in enumerate(queue) if ready[t["code"]] <= now),None)
            if index is None:
                wait = max(0.1,min(ready[t["code"]] for t,_ in queue)-now)
                progress.update(queue[0][0],done+1,"Ждём "+str(math.ceil(wait))+"с")
                sleep(wait)
                continue
            task, attempt = queue.pop(index)
            progress.update(task,done+1,"Тест "+str(attempt))
            row = runner(task,attempt)
            row.setdefault("attempts",attempt)
            if row["status"]=="BUSY":
                busy_streak[task["code"]] += 1
                delay = min(300,a.retry_delay*busy_streak[task["code"]])
                ready[task["code"]] = clock()+delay
                if attempt <= a.retries:
                    queue.append((task,attempt+1))
                    continue
            else:
                busy_streak[task["code"]] = 0
                ready[task["code"]] = 0
            rows.append(row)
            done += 1
            progress.done(row,done)
            if on_result:
                on_result(rows)
    finally:
        progress.finish()

def summarize(rows, endpoints, elapsed, a):
    section("ИТОГОВАЯ СВОДКА")
    counts = Counter(r["status"] for r in rows)
    key_value_table([("Всего замеров",str(len(rows))),("Успешно",str(counts["OK"])),
                     ("Заняты после повторов",str(counts["BUSY"]))]+
                    [(ST.get(k,k),str(v)) for k,v in counts.items() if k not in ("OK","BUSY")])
    tcp_rows = [r for r in rows if r["protocol"] == "TCP" and r["mode"] in ("upload", "download")]
    tcp = [r for r in tcp_rows if r["status"] == "OK"]
    if a.precheck:
        short_note(f"Проверка порта: {counts.get('OK', 0)}/{len(rows)} доступно. Это не тест скорости.")
        t = Table(["Город","IP","TCP-порт","RTT, мс"],[24,4,13,9],[12,4,8,7],right=(3,))
        t.start()
        for r in rows:
            t.row([r["city"],f"IPv{r['ip_family']}",status_cell(r["status"]),metric_cell(r.get("rtt_ms"),2)])
        t.finish()
    if tcp_rows:
        section("TCP / РАЗДЕЛЬНЫЕ НАПРАВЛЕНИЯ")
        t = Table(["Город","IP","Пот.","↑ Мбит/с","↓ Мбит/с","Повт. ↑","Повт. ↓"],
                  [24,4,4,13,13,12,12],[12,4,4,8,8,7,7],right=(2,3,4,5,6))
        groups = defaultdict(dict)
        for r in tcp_rows:
            groups[(r["city"],r["ip_family"],r["streams"])][r["mode"]] = r
        cities = {entry[1]: i for i,entry in enumerate(SERVERS)}
        t.start()
        for (city,ip,n),ds in sorted(groups.items(),key=lambda x:(cities.get(x[0][0],999),x[0][1],x[0][2])):
            up,down = ds.get("upload",{}),ds.get("download",{})
            t.row([city,f"IPv{ip}",n,measurement_cell(up,"upload_mbps"),measurement_cell(down,"download_mbps"),
                metric_cell(up.get("upload_retransmits") if up.get("status")=="OK" else None,0),
                metric_cell(down.get("download_retransmits") if down.get("status")=="OK" else None,0)])
        t.finish()
    duplex = [r for r in rows if r["mode"]=="bidir"]
    if duplex:
        section("TCP / ДУПЛЕКС")
        t = Table(["Город","IP","Пот.","↑ Мбит/с","↓ Мбит/с","Повт. ↑","Повт. ↓"],
                  [24,4,4,13,13,12,12],[12,4,4,8,8,7,7],right=(2,3,4,5,6))
        t.start()
        for r in duplex:
            ok = r["status"]=="OK"
            t.row([r["city"],f"IPv{r['ip_family']}",r["streams"],measurement_cell(r,"upload_mbps"),
                   measurement_cell(r,"download_mbps") if ok else ("—","90"),
                   metric_cell(r.get("upload_retransmits") if ok else None,0),
                   metric_cell(r.get("download_retransmits") if ok else None,0)])
        t.finish()
    # Do not mix directions, stream counts or duplex with simplex.
    aggregate = []
    successful_tcp = tcp + [r for r in duplex if r["status"]=="OK"]
    for ip,n,mode in sorted({(r["ip_family"],r["streams"],r["mode"]) for r in successful_tcp}):
        for direction,arrow in (("upload","↑"),("download","↓")):
            if mode not in (direction,"bidir"):
                continue
            subset = [r for r in successful_tcp if r["ip_family"]==ip and r["streams"]==n and r["mode"]==mode]
            key = direction+"_mbps"
            values = [r[key] for r in subset]
            best = max(subset,key=lambda r:r[key])
            aggregate.append([f"IPv{ip}",f"P{n} "+("↕"+arrow if mode=="bidir" else arrow),
                              metric_cell(min(values)),metric_cell(statistics.median(values)),
                              metric_cell(max(values),1,"32"),best["city"],len(values)])
    if aggregate and len({r["city"] for r in successful_tcp})>1:
        section("TCP / СТАТИСТИКА ПО РЕГИОНАМ")
        short_note("Мбит/с · только сопоставимые успешные замеры; ↕ — одновременная нагрузка.")
        t = Table(["IP","Режим","Мин.","Медиана","Макс.","Лучший регион","N"],
                  [4,8,11,11,11,24,3],[4,6,6,7,6,12,2],right=(2,3,4,6))
        t.start()
        for item in aggregate:
            t.row(item)
        t.finish()
    udp = [r for r in rows if r["protocol"]=="UDP"]
    if udp:
        section("UDP")
        t = Table(["Город","IP","Тест","Мбит/с","Потери","Джиттер, мс"],
                  [24,4,14,12,10,12],[13,4,9,8,7,10],right=(3,4,5))
        t.start()
        for r in udp:
            ok = r["status"]=="OK"
            loss = r.get("udp_lost_percent") if ok else None
            t.row([r["city"],f"IPv{r['ip_family']}",task_label(r),measurement_cell(r,r["mode"]+"_mbps"),
                   (number(loss,2)+"%" if loss is not None else "—","32" if loss==0 else "33" if loss is not None else "90"),
                   metric_cell(r.get("udp_jitter_ms") if ok else None,2)])
        t.finish()
    failed = defaultdict(list)
    for r in rows:
        if r["status"]!="OK" and r["status"]!="CANCELLED":
            failed[(r["city"],r["ip_family"],r["status"])].append(r)
    if failed:
        section("ОШИБКИ И НЕДОСТУПНЫЕ УЗЛЫ")
        t = Table(["Город","IP","Статус","N","Причина"],[24,4,14,4,48],[13,4,8,2,12],right=(3,))
        t.start()
        for (city,ip,status),group in failed.items():
            message = next((str(r.get("error")) for r in group if r.get("error")),ST.get(status,status))
            message = " ".join("".join(c if c.isprintable() else " " for c in message).split())[:160]
            t.row([city,f"IPv{ip}",status_cell(status),len(group),message])
        t.finish()
    good = [r for r in rows if r["status"] == "OK"]
    sent_bytes = sum(r.get("upload_bytes") or 0 for r in good)
    read_bytes = sum(r.get("download_bytes") or 0 for r in good)
    ret = [r.get(d+"_retransmits") for r in good for d in ("upload","download") if r.get(d+"_retransmits") is not None]
    section("КАЧЕСТВО И ОБЪЁМ")
    metrics = []
    if not a.precheck:
        metrics += [("Полезные данные ↑",human_bytes(sent_bytes)),("Полезные данные ↓",human_bytes(read_bytes))]
    if ret:
        metrics.append(("TCP-повторы",number(sum(ret),0)))
        for direction, arrow in [("upload","↑"),("download","↓")]:
            pairs = [(r[direction+"_retransmits"],r[direction+"_bytes"]) for r in good if r.get(direction+"_retransmits") is not None and r.get(direction+"_bytes")]
            if pairs:
                metrics.append(("Повторы на ГиБ "+arrow,number(sum(n for n,_ in pairs)/(sum(b for _,b in pairs)/2**30),0)))
    rtt = [r["rtt_ms"] for r in good if r.get("rtt_ms") is not None and r["mode"]!="check"]
    if rtt:
        metrics.append(("TCP RTT, медиана",number(statistics.median(rtt),2)+" мс"))
    peaks = [r["local_cpu_percent"] for r in good if r.get("local_cpu_percent") is not None]
    if peaks:
        metrics.append(("CPU клиента, максимум",number(max(peaks),1)+"%"))
    metrics += [("Повторные попытки",str(sum(max(0,r.get("attempts",0)-1) for r in rows))),("Время",duration(elapsed))]
    key_value_table(metrics)
    if ret and sum(ret)>0:
        short_note("TCP-повторы не равны потерям пакетов; сравните результаты с одним потоком.","33")
    if any(r["status"]!="OK" for r in rows):
        short_note("Неуспешные замеры исключены из статистики. См. статусы и журналы.","33")
    print()

def key_value_table(items):
    t = Table(["Параметр","Значение"],[27,min(78,max(20,WIDTH-30))],[14,12])
    t.start()
    for key,value in items:
        t.row([key,value])
    t.finish()

def title_banner():
    title = f"МТС  /  iPerf3  •  v{VERSION}"
    print(paint("╔"+"═"*(WIDTH-2)+"╗","36"))
    for chunk in wrap_cell(title,WIDTH-4):
        print(paint("║ "+pad(chunk,WIDTH-4)+" ║","1;36"))
    print(paint("╚"+"═"*(WIDTH-2)+"╝","36"))

def settings_table(a,servers,count):
    items = [
        ("Регионы", f"{len(servers)} из {len(SERVERS)}" if len(servers)>3 else ", ".join(s[1] for s in servers)),
        ("IP / порт", ("IPv"+str(a.family) if a.family else "IPv4 + IPv6")+f" / {a.port}"),
        ("Режим","Доступность" if a.precheck else PROFILES[a.profile] + (" / "+LABEL[a.mode] if a.mode else "")),
        ("Количество замеров",str(count))]
    if not a.precheck:
        items += [("TCP",f"{a.time} с / P{a.parallel}"+(" / zero-copy" if a.zero_copy else "")+(f" / разогрев {a.omit} с" if a.omit else "")),
                  ("UDP",a.udp_rate+" максимум" if a.udp or a.profile in ("full","max") else "Нет"),
                  ("Чистое время",duration(sum(task_seconds(t,a) for t in plan_tasks(servers,a)))),
                  ("Повторы BUSY",str(a.retries))]
    items.append(("ICMP","Нет" if a.no_ping else "После измерений"))
    key_value_table(items)


def save(out, rows, endpoints, elapsed, a):
    if not out:
        return
    with (out/"summary.csv").open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)
    (out/"summary.json").write_text(json.dumps({"version": VERSION, "elapsed_seconds": elapsed,
        "parameters": vars(a), "endpoints": endpoints, "results": rows}, ensure_ascii=False, indent=2), encoding="utf-8")

def main(argv):
    global COLOR, WIDTH, LIVE
    started = time.monotonic()
    a = parse_args(argv)
    WIDTH = min(112,max(25,shutil.get_terminal_size((80,24)).columns-1))
    COLOR = sys.stdout.isatty() and not a.no_color and "NO_COLOR" not in os.environ and os.environ.get("TERM")!="dumb"
    if (not argv or a.interactive) and not a.non_interactive and sys.stdout.isatty():
        try:
            tty = open("/dev/tty","r",encoding="utf-8")
        except OSError:
            tty = None
        if tty:
            try:
                with tty:
                    while True:
                        selected = interactive_menu(tty)
                        if selected:
                            selected.no_color = a.no_color
                            selected.no_live = a.no_live
                            a = selected
                            break
            except KeyboardInterrupt:
                print("\nОтменено.")
                return 130
        elif a.interactive:
            print("Ошибка: для меню нужен управляющий терминал.",file=sys.stderr)
            return 2
    elif a.interactive:
        print("Ошибка: для меню нужен терминал.",file=sys.stderr)
        return 2
    LIVE = sys.stdout.isatty() and not a.no_live and os.environ.get("TERM")!="dumb"
    if a.list:
        t = Table(["Код","Город","Узел"],[8,24,30],[4,12,15])
        t.start()
        for code,city,host,*_ in SERVERS:
            t.row([code,city,host])
        t.finish()
        return 0
    try:
        servers = select_servers(a)
    except ValueError as e:
        print(f"Ошибка: {e}",file=sys.stderr)
        return 2
    if not a.precheck and not shutil.which("iperf3"):
        print("Ошибка: iPerf3 не установлен. Debian/Ubuntu: apt install -y iperf3",file=sys.stderr)
        return 2
    out = None
    if a.out:
        root = Path(a.out).expanduser()
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        try:
            root.mkdir(parents=True,exist_ok=True)
            out = root/f"mts-{stamp}-{os.getpid()}"
            out.mkdir()
        except OSError as e:
            print(f"Ошибка создания каталога: {e}",file=sys.stderr)
            return 2
    planned = plan_tasks(servers,a)
    title_banner()
    settings_table(a,servers,len(planned))
    streaming = False
    if not a.precheck:
        try:
            ver = output_of(["iperf3","--version"],3).stdout.splitlines()[0]
        except (OSError,IndexError,subprocess.TimeoutExpired):
            ver = "iPerf3"
        if LIVE:
            try:
                streaming = "--json-stream" in output_of(["iperf3","--help"],3).stdout
            except (OSError,subprocess.TimeoutExpired):
                pass
        short_note(f"{ver} · {platform.system()} {platform.machine()} · CPU: {os.cpu_count() or '—'}")
        short_note("Замеры последовательно. TCP без ограничения; UDP с лимитом. Тест расходует трафик.","33")
    rows, endpoints, cache = [], [], {}
    section("ИЗМЕРЕНИЯ" if not a.precheck else "ПРОВЕРКА ПОРТА")
    if not a.precheck:
        short_note("↕ одновременно · ↑ отдача · ↓ приём · P — число TCP-потоков")
        if streaming:
            short_note("Во время теста — текущая скорость интервала; в итоговой строке — скорость получателя.","90")
    progress = Progress(len(planned))
    def runner(task,attempt):
        key = (task["code"],task["ip_family"])
        if key not in cache:
            dns,addresses = resolve(task["hostname"],task["ip_family"])
            cache[key] = dict(city=task["city"],hostname=task["hostname"],ip_family=task["ip_family"],
                dns_status=dns,addresses=addresses,icmp_rtt_ms=None,icmp_loss_percent=None)
            endpoints.append(cache[key])
        endpoint = cache[key]
        addr = endpoint["addresses"][0] if endpoint["addresses"] else None
        task["address"] = addr
        if not addr:
            return {**task,"status":endpoint["dns_status"],"attempts":0,"error":"Нет DNS-адреса данного семейства"}
        return test_task(task,a,attempt,out,
            on_interval=(lambda data:progress.update(task,len(rows)+1,"Замер",data)) if streaming and progress.live else None)
    try:
        run_queue(planned,a,runner,rows,on_result=lambda rs:save(out,rs,endpoints,time.monotonic()-started,a),progress=progress)
        section("СЕТЕВАЯ ДОСТУПНОСТЬ")
        scan = Table(["Город","IP","Адрес / DNS","RTT, мс","Потери"],[24,4,39,9,9],[13,4,13,7,7],right=(3,4))
        scan.start()
        for endpoint in endpoints:
            addr = endpoint["addresses"][0] if endpoint["addresses"] else None
            family = endpoint["ip_family"]
            rtt,loss = ping(addr,family) if addr and not a.no_ping else (None,None)
            endpoint.update(icmp_rtt_ms=rtt,icmp_loss_percent=loss)
            address_cell = (addr,"32") if addr else status_cell(endpoint["dns_status"])
            rtt_cell = metric_cell(rtt,2) if rtt is not None else (("Нет отв.","33") if loss==100 else ("—","90"))
            loss_cell = (number(loss,1)+"%","32" if loss==0 else "33") if loss is not None else ("—","90")
            scan.row([endpoint["city"],f"IPv{family}",address_cell,rtt_cell,loss_cell])
        scan.finish()
        short_note("—: нет данных ICMP. Отсутствие ICMP не означает недоступность iPerf3.","90")
    except KeyboardInterrupt:
        progress.clear()
        print("\n"+paint("Прервано. Сохранены завершённые замеры.","33"))
        def key(t):
            return tuple(t.get(x) for x in ("code","ip_family","protocol","mode","streams","udp_rate"))
        completed_keys = {key(r) for r in rows}
        for t in planned:
            if key(t) not in completed_keys:
                rows.append({**t,"status":"CANCELLED","attempts":0,"error":"Прервано"})
        summarize(rows,endpoints,time.monotonic()-started,a)
        save(out,rows,endpoints,time.monotonic()-started,a)
        return 130
    except OSError as e:
        print(f"Ошибка ввода-вывода: {e}",file=sys.stderr)
        return 2
    elapsed = time.monotonic()-started
    summarize(rows,endpoints,elapsed,a)
    save(out,rows,endpoints,elapsed,a)
    if out:
        short_note(f"Отчёт и исходные данные: {out}")
    return 0 if rows and all(r["status"]=="OK" for r in rows) else 1

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
PYTHON
