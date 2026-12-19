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
import socket
import statistics
import subprocess
import sys
import time
import textwrap
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

VERSION = "2.0.1"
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
          "status", "attempts", "upload_mbps", "download_mbps", "upload_retransmits",
          "download_retransmits", "upload_sender_mbps", "download_sender_mbps", "upload_bytes", "download_bytes", "udp_lost_percent",
          "udp_jitter_ms", "rtt_ms", "local_cpu_percent", "remote_cpu_percent",
          "test_seconds", "error"]
COLOR = False
WIDTH = 79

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
        sep_width = visible_width(self.separator)*(len(headers)-1)
        self.vertical = sum(minimum)+sep_width > self.limit
        while not self.vertical and sum(self.widths)+sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i:self.widths[i]-minimum[i])
            self.widths[pos] -= 1
        self.total = sum(self.widths)+sep_width

    def rule(self):
        if not self.vertical:
            print(paint("─┼─".join("─"*w for w in self.widths), "90"), flush=True)

    def start(self):
        if not self.vertical:
            self.row([(h,"1;36") for h in self.headers])
            self.rule()

    def row(self, cells):
        values = [c if isinstance(c,tuple) else (str(c),"") for c in cells]
        if self.vertical:
            for header,(value,color) in zip(self.headers,values):
                for i,chunk in enumerate(wrap_cell(header+": "+str(value), self.limit)):
                    print(paint(chunk,color) if color else chunk, flush=True)
            line(self.limit)
            return
        chunks = [wrap_cell(compact_city(value,w) if h in ("Город","Лучший регион") else value,w)
                  for (value,_),w,h in zip(values,self.widths,self.headers)]
        for idx in range(max(map(len,chunks))):
            fields = []
            for j,(parts,w,(_,color)) in enumerate(zip(chunks,self.widths,values)):
                value = pad(parts[idx] if idx<len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value,color) if color else value)
            print(paint(self.separator, "90").join(fields), flush=True)

    def finish(self):
        self.rule()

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
               description="Региональный сетевой тест МТС. По умолчанию: только Москва, IPv4/IPv6, TCP в обе стороны.")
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
    p.add_argument("--full", action="store_true", help="TCP 1 и N потоков, TCP-дуплекс, UDP в обе стороны")
    p.add_argument("--udp", action="store_true", help="добавить UDP (один поток; при --bidir отдельно отдача/приём)")
    p.add_argument("--udp-rate", default="100M", metavar="СКОРОСТЬ", help="целевая скорость UDP, по умолчанию 100M")
    p.add_argument("-t", "--time", type=bounded(1, 300), default=10, metavar="СЕК", help="время теста, по умолчанию 10 с")
    p.add_argument("-P", "--parallel", type=bounded(1, 32), default=4, metavar="N", help="TCP-потоки, по умолчанию 4")
    p.add_argument("--port", type=bounded(1, 65535), default=3333, metavar="ПОРТ", help="порт iPerf3, по умолчанию 3333")
    p.add_argument("--retries", type=bounded(0, 20), default=5, metavar="N", help="число повторов при занятости, по умолчанию 5")
    p.add_argument("--retry-delay", type=bounded(1, 300), default=15, metavar="СЕК", help="начальное ожидание BUSY, по умолчанию 15 с")
    p.add_argument("--precheck", action="store_true", help="только DNS, ICMP и TCP-порт, без нагрузки")
    p.add_argument("--no-ping", action="store_true", help="не измерять ICMP RTT")
    p.add_argument("--zero-copy", action="store_true", help="TCP zero-copy (-Z), если поддерживается клиентом")
    p.add_argument("--out", metavar="КАТАЛОГ", help="сохранить CSV, JSON и журналы в отдельный каталог запуска")
    p.add_argument("--no-color", action="store_true", help="без ANSI-цветов")
    a = p.parse_args(argv)
    if a.full and a.mode:
        p.error("--full нельзя сочетать с --upload, --download или --bidir")
    if not re.fullmatch(r"[1-9][0-9]{0,8}[KMG]?", a.udp_rate):
        p.error("--udp-rate: число с необязательным суффиксом K, M или G")
    return a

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

def tasks_for(server, family, addr, a):
    code, city, host, *_ = server
    if a.precheck:
        settings = [("TCP", "check", 0)]
    else:
        modes = [a.mode] if a.mode else ["upload", "download"]
        streams = list(dict.fromkeys([1, a.parallel])) if a.full else [a.parallel]
        settings = [("TCP", mode, n) for n in streams for mode in modes]
        if a.full:
            settings.append(("TCP", "bidir", a.parallel))
        if a.udp or a.full:
            udp_modes = modes if a.mode in ("upload", "download") else ["upload", "download"]
            settings += [("UDP", mode, 1) for mode in udp_modes]
    return [dict(code=code, city=city, hostname=host, ip_family=family, address=addr,
                 protocol=protocol, mode=mode, streams=n) for protocol, mode, n in settings]

def test_task(task, a, attempt, out):
    if task["mode"] == "check":
        status, rtt, error = probe(task["address"], a.port, task["ip_family"])
        return {**task, "status": status, "rtt_ms": rtt, "error": error}
    cmd = ["iperf3", "-c", task["address"], "-p", str(a.port), f"-{task['ip_family']}",
           "-t", str(a.time), "-J", "--connect-timeout", "3000"]
    if task["protocol"] == "TCP":
        cmd += ["-P", str(task["streams"])]
        if a.zero_copy:
            cmd += ["-Z"]
    else:
        cmd += ["-u", "-b", a.udp_rate]
    if task["mode"] == "download":
        cmd.append("-R")
    elif task["mode"] == "bidir":
        cmd.append("--bidir")
    try:
        p = output_of(cmd, a.time + 30)
        stdout, stderr, rc = p.stdout, p.stderr, p.returncode
    except subprocess.TimeoutExpired as e:
        stdout = (e.stdout or b"").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else e.stdout or ""
        stderr = "Истекло время выполнения iPerf3"
        rc = 124
    except OSError as e:
        stdout, stderr, rc = "", str(e), 1
    if out:
        name = f"{task['code']}_ipv{task['ip_family']}_{task['protocol'].lower()}_{task['mode']}_p{task['streams']}_a{attempt}"
        (out / (name+".json")).write_text(stdout, encoding="utf-8")
        (out / (name+".stderr")).write_text(stderr, encoding="utf-8")
    return interpret(stdout, stderr, rc, task)

def print_result(row):
    info = []
    if row["status"] == "OK":
        for key, arrow in [("upload", "↑"), ("download", "↓")]:
            if row.get(key+"_mbps") is not None:
                info.append(f"{arrow} {rate(row[key+'_mbps'])} Мбит/с")
                ret = row.get(key+"_retransmits")
                if ret is not None:
                    info.append(f"повт. {number(ret, 0)}")
        if row.get("udp_lost_percent") is not None:
            info.append(f"потери {number(row['udp_lost_percent'], 2)}%")
        if row.get("udp_jitter_ms") is not None:
            info.append(f"джиттер {number(row['udp_jitter_ms'], 2)} мс")
        if row.get("rtt_ms") is not None:
            info.append(f"RTT {number(row['rtt_ms'], 2)} мс")
    elif row.get("error"):
        info.append(str(row["error"]).replace("\n", " ")[:200])
    short_note(ST.get(row["status"],row["status"]) + ("  ·  " + "  ·  ".join(info) if info else ""), PALETTE.get(row["status"],""))

def run_queue(tasks, a, runner, rows, clock=time.monotonic, sleep=time.sleep, on_result=None):
    ready = defaultdict(float)
    busy_streak = Counter()
    queue = [(t, 1) for t in tasks]
    total = len(tasks)
    done = 0
    while queue:
        now = clock()
        index = next((i for i, (t, _) in enumerate(queue) if ready[t["code"]] <= now), None)
        if index is None:
            wait = max(0.1, min(ready[t["code"]] for t, _ in queue)-now)
            short_note(f"Все оставшиеся узлы на паузе, ожидание {math.ceil(wait)} с…", "33")
            sleep(wait)
            continue
        task, attempt = queue.pop(index)
        p = f" · {task['streams']} пот." if task["streams"] else ""
        short_note(f"[{done+1}/{total}] {task['city']} · IPv{task['ip_family']} · {task['protocol']} · {LABEL[task['mode']]}{p}" + (f" · попытка {attempt}" if attempt > 1 else ""), "1;36")
        row = runner(task, attempt)
        row["attempts"] = attempt
        if row["status"] == "BUSY":
            busy_streak[task["code"]] += 1
            delay = min(300, a.retry_delay * busy_streak[task["code"]])
            ready[task["code"]] = clock()+delay
            if attempt <= a.retries:
                queue.append((task, attempt+1))
                short_note(f"Занят: отложено, повтор не ранее чем через {delay} с.", "33")
                continue
        else:
            busy_streak[task["code"]] = 0
            ready[task["code"]] = 0
        rows.append(row)
        done += 1
        print_result(row)
        if on_result:
            on_result(rows)

def summarize(rows, endpoints, elapsed, a):
    section("ИТОГОВАЯ СВОДКА")
    counts = Counter(r["status"] for r in rows)
    counter = f"Всего: {len(rows)} | Готово: {counts['OK']} | Занят: {counts['BUSY']} | Остальные: {len(rows)-counts['OK']-counts['BUSY']}"
    short_note(counter,"1;36")
    other = [(k,v) for k,v in counts.items() if k not in ("OK","BUSY")]
    if other:
        short_note(" | ".join(f"{ST.get(k,k)}: {v}" for k,v in other),"33")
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
        print()
        t = Table(["Город","IP","Пот.","↑ Мбит/с","↓ Мбит/с","Повт. ↑","Повт. ↓"],
                  [24,4,4,13,13,12,12],[13,4,4,8,8,7,7],right=(2,3,4,5,6))
        groups = defaultdict(dict)
        for r in tcp_rows:
            groups[(r["city"],r["ip_family"],r["streams"])][r["mode"]] = r
        cities = {entry[1]: i for i,entry in enumerate(SERVERS)}
        t.start()
        for (city,ip,n),ds in sorted(groups.items(),key=lambda x:(cities.get(x[0][0],999),x[0][1],x[0][2])):
            up, down = ds.get("upload",{}),ds.get("download",{})
            t.row([city,f"IPv{ip}",n,measurement_cell(up,"upload_mbps"),measurement_cell(down,"download_mbps"),
                metric_cell(up.get("upload_retransmits") if up.get("status")=="OK" else None,0),
                metric_cell(down.get("download_retransmits") if down.get("status")=="OK" else None,0)])
        t.finish()
        aggregate = []
        for ip,n in sorted({(r["ip_family"],r["streams"]) for r in tcp}):
            for mode,arrow in [("upload","↑"),("download","↓")]:
                subset = [r for r in tcp if r["ip_family"]==ip and r["streams"]==n and r["mode"]==mode]
                if len(subset)<2:
                    continue
                values = [r[mode+"_mbps"] for r in subset]
                best = max(subset,key=lambda r:r[mode+"_mbps"])
                aggregate.append([f"IPv{ip}",f"P{n} {arrow}",metric_cell(min(values)),metric_cell(statistics.median(values)),
                                  metric_cell(max(values),1,"32"),best["city"],len(values)])
        if aggregate:
            print()
            short_note("Региональная статистика (Мбит/с; только успешные сопоставимые замеры)", "1;36")
            t = Table(["IP","Режим","Мин.","Медиана","Макс.","Лучший регион","N"],
                      [4,7,11,11,11,24,3],[4,6,6,7,6,12,2],right=(2,3,4,6))
            t.start()
            for row in aggregate:
                t.row(row)
            t.finish()
        if len({r["city"] for r in tcp}) == 1:
            short_note("Сравнение скоростей (масштаб: лучший успешный TCP-замер)", "1;36")
            maximum = max(r[r["mode"]+"_mbps"] for r in tcp) or 1
            bar_size = max(4,min(24,WIDTH-37))
            for r in sorted(tcp,key=lambda x:(x["streams"],x["ip_family"],x["mode"]!="upload")):
                value = r[r["mode"]+"_mbps"]
                count = min(bar_size,round(bar_size*value/maximum))
                direction = "↑" if r["mode"]=="upload" else "↓"
                label = f"IPv{r['ip_family']} P{r['streams']} {direction}"
                if WIDTH<42:
                    short_note(f"{label} {rate(value)} Мбит/с")
                else:
                    bar = paint("█"*count,"32" if r["mode"]=="upload" else "36")+paint("░"*(bar_size-count),"90")
                    print(f"  {label:12} {bar} {rate(value):>10} Мбит/с")
    duplex = [r for r in rows if r["mode"]=="bidir"]
    if duplex:
        section("TCP-ДУПЛЕКС")
        t = Table(["Город","IP","Пот.","↑ Мбит/с","↓ Мбит/с","Повт. ↑","Повт. ↓"],
                  [24,4,4,13,13,12,12],[13,4,4,8,8,7,7],right=(2,3,4,5,6))
        t.start()
        for r in duplex:
            ok = r["status"]=="OK"
            t.row([r["city"],f"IPv{r['ip_family']}",r["streams"],measurement_cell(r,"upload_mbps"),
                   measurement_cell(r,"download_mbps") if ok else ("—","90"),
                   metric_cell(r.get("upload_retransmits") if ok else None,0),
                   metric_cell(r.get("download_retransmits") if ok else None,0)])
        t.finish()
    udp = [r for r in rows if r["protocol"]=="UDP"]
    if udp:
        section("UDP")
        t = Table(["Город","IP","Режим","Мбит/с","Потери","Джиттер, мс"],
                  [24,4,7,12,10,12],[13,4,6,8,7,10],right=(3,4,5))
        t.start()
        for r in udp:
            ok = r["status"]=="OK"
            loss = r.get("udp_lost_percent") if ok else None
            t.row([r["city"],f"IPv{r['ip_family']}",LABEL[r["mode"]],measurement_cell(r,r["mode"]+"_mbps"),
                   (number(loss,2)+"%" if loss is not None else "—","32" if loss==0 else "33" if loss is not None else "90"),
                   metric_cell(r.get("udp_jitter_ms") if ok else None,2)])
        t.finish()
    good = [r for r in rows if r["status"] == "OK"]
    sent_bytes = sum(r.get("upload_bytes") or 0 for r in good)
    read_bytes = sum(r.get("download_bytes") or 0 for r in good)
    ret = [r.get(d+"_retransmits") for r in good for d in ("upload","download") if r.get(d+"_retransmits") is not None]
    section("КАЧЕСТВО И ОБЪЁМ")
    if not a.precheck:
        short_note(f"Полезные данные получателей   ↑ {human_bytes(sent_bytes)}  ↓ {human_bytes(read_bytes)}")
    if ret:
        short_note(f"TCP-повторы                   {number(sum(ret),0)}")
        for direction, arrow in [("upload", "↑"), ("download", "↓")]:
            pairs = [(r[direction+"_retransmits"], r[direction+"_bytes"]) for r in good if r.get(direction+"_retransmits") is not None and r.get(direction+"_bytes")]
            if pairs:
                per_gib = sum(n for n, _ in pairs)/(sum(b for _, b in pairs)/2**30)
                short_note(f"Повторы на ГиБ {arrow}             {number(per_gib,0)}")
    rtt = [r["rtt_ms"] for r in good if r.get("rtt_ms") is not None and r["mode"] != "check"]
    if rtt:
        short_note(f"TCP RTT (медиана тестов)      {number(statistics.median(rtt),2)} мс")
    peaks = [r["local_cpu_percent"] for r in good if r.get("local_cpu_percent") is not None]
    if peaks:
        short_note(f"CPU клиента (макс. по тестам) {number(max(peaks),1)}%")
    short_note(f"Повторных попыток             {sum(max(0, r.get('attempts',0)-1) for r in rows)}")
    short_note(f"Время выполнения              {duration(elapsed)}")
    if ret and sum(ret) > 0:
        short_note("TCP-повторы не равны потерям пакетов; при подозрительно больших значениях сравните -P 1 и --full.", "33")
    if any(r["status"] != "OK" for r in rows):
        short_note("Неполные измерения исключены из статистики скорости; проверьте статусы выше.", "33")
    print()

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
    global COLOR, WIDTH
    started = time.monotonic()
    a = parse_args(argv)
    WIDTH = min(112,max(25,shutil.get_terminal_size((80,24)).columns-1))
    COLOR = sys.stdout.isatty() and not a.no_color and "NO_COLOR" not in os.environ and os.environ.get("TERM") != "dumb"
    if a.list:
        t = Table(["Код","Город","Узел"],[8,24,30],[4,12,15])
        t.start()
        for code, city, host, *_ in SERVERS:
            t.row([code,city,host])
        t.finish()
        return 0
    try:
        servers = select_servers(a)
    except ValueError as e:
        print(f"Ошибка: {e}", file=sys.stderr)
        return 2
    if not a.precheck and not shutil.which("iperf3"):
        print("Ошибка: iPerf3 не установлен. Debian/Ubuntu: apt install -y iperf3", file=sys.stderr)
        return 2
    out = None
    if a.out:
        root = Path(a.out).expanduser()
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        try:
            root.mkdir(parents=True, exist_ok=True)
            out = root/f"mts-{stamp}-{os.getpid()}"
            out.mkdir()
        except OSError as e:
            print(f"Ошибка создания каталога: {e}", file=sys.stderr)
            return 2
    title = f"МТС  /  iPerf3  •  v{VERSION}"
    print(paint("╔"+"═"*(WIDTH-2)+"╗","36"))
    for chunk in wrap_cell(title,WIDTH-4):
        print(paint("║ "+pad(chunk,WIDTH-4)+" ║","1;36"))
    print(paint("╚"+"═"*(WIDTH-2)+"╝","36"))
    short_note(f"Режим      : {'Все регионы' if a.all and not a.server else ', '.join(s[1] for s in servers)}")
    short_note(f"Протоколы  : {'IPv'+str(a.family) if a.family else 'IPv4 + IPv6'} · порт {a.port} · {'проверка доступности' if a.precheck else 'расширенный' if a.full else 'обычный'}")
    if not a.precheck:
        try:
            ver = output_of(["iperf3", "--version"], 3).stdout.splitlines()[0]
        except (OSError, IndexError, subprocess.TimeoutExpired):
            ver = "iPerf3"
        short_note(f"Клиент     : {ver} · {platform.system()} {platform.machine()} · CPU: {os.cpu_count() or '—'}")
        short_note(f"Тесты      : {a.time} с · TCP {a.parallel} пот.{' + UDP '+a.udp_rate if a.udp or a.full else ''} · BUSY: {a.retries} повторов")
    section("СЕТЕВАЯ ДОСТУПНОСТЬ")
    rows, endpoints, tasks, planned = [], [], [], []
    scan = Table(["Город","IP","Адрес / DNS","RTT, мс","Потери"],[24,4,39,9,9],[13,4,13,7,7],right=(3,4))
    scan.start()
    try:
        for server in servers:
            for family in ([a.family] if a.family else [4,6]):
                dns, addresses = resolve(server[2], family)
                addr = addresses[0] if addresses else None
                rtt, loss = ping(addr, family) if addr and not a.no_ping else (None,None)
                endpoint = dict(city=server[1], hostname=server[2], ip_family=family,
                                dns_status=dns, addresses=addresses, icmp_rtt_ms=rtt, icmp_loss_percent=loss)
                endpoints.append(endpoint)
                address_cell = (addr,"32") if addr else status_cell(dns)
                rtt_cell = metric_cell(rtt,2) if rtt is not None else (("Нет отв.","33") if loss==100 else ("—","90"))
                loss_cell = (number(loss,1)+"%","32" if loss==0 else "33") if loss is not None else ("—","90")
                scan.row([server[1],f"IPv{family}",address_cell,rtt_cell,loss_cell])
                batch = tasks_for(server, family, addr, a)
                planned.extend(batch)
                if addr:
                    tasks.extend(batch)
                else:
                    for t in batch:
                        rows.append({**t, "status": dns, "attempts": 0, "error": "Нет доступного DNS-адреса данного семейства"})
        scan.finish()
        short_note("—: ICMP отключён, недоступен либо данных нет. Отсутствие ICMP не означает недоступность iPerf3.", "90")
        section("ИЗМЕРЕНИЯ")
        short_note(f"Заданий: {len(tasks)} · без DNS: {len(rows)} · сеансы по одному.")
        if not a.precheck:
            short_note(f"Расчётное чистое время замеров: {duration(len(tasks)*a.time)}; ожидания и DNS сверху.")
            short_note("Внимание: тесты на полной скорости расходуют сетевой трафик.","33")
            print()
        run_queue(tasks, a, lambda t,n: test_task(t,a,n,out), rows,
                  on_result=lambda rs: save(out,rs,endpoints,time.monotonic()-started,a))
    except KeyboardInterrupt:
        print("\n"+paint("Прервано пользователем. Сохранены завершённые замеры.", "33"))
        completed_keys = {(r["code"],r["ip_family"],r["protocol"],r["mode"],r["streams"]) for r in rows}
        for t in planned:
            if (t["code"],t["ip_family"],t["protocol"],t["mode"],t["streams"]) not in completed_keys:
                rows.append({**t,"status":"CANCELLED","attempts":0,"error":"Прервано"})
        summarize(rows,endpoints,time.monotonic()-started,a)
        save(out,rows,endpoints,time.monotonic()-started,a)
        return 130
    except OSError as e:
        print(f"Ошибка ввода-вывода: {e}", file=sys.stderr)
        return 2
    elapsed = time.monotonic()-started
    summarize(rows,endpoints,elapsed,a)
    save(out,rows,endpoints,elapsed,a)
    if out:
        short_note(f"Отчёт и исходные данные: {out}")
    return 0 if rows and all(r["status"] == "OK" for r in rows) else 1

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
PYTHON
