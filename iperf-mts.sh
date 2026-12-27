#!/usr/bin/env bash
# Самодостаточный клиент тестовых узлов МТС; Bash + Python 3 (stdlib).
set -euo pipefail
if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' 'Ошибка: требуется Python 3. Debian/Ubuntu: apt install -y python3 iperf3' >&2
    exit 2
fi
PYTHONIOENCODING=utf-8 exec python3 - "$@" <<'PYTHON'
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
import select
import signal
import socket
import statistics
import subprocess
import sys
import time
import textwrap
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

VERSION = "2.8.0"
LANGUAGE = "ru"
PROFILES = {"quick":"Быстрый", "standard":"Обычный", "full":"Полный", "max":"Максимальный"}
PROFILE_COLORS = {"quick":"32","standard":"36","full":"35","max":"33"}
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
FIELDS = ["city", "hostname", "ip_family", "address", "source_bind", "protocol", "mode", "streams",
          "status", "attempts", "udp_rate", "upload_mbps", "download_mbps", "upload_retransmits",
          "download_retransmits", "upload_sender_mbps", "download_sender_mbps", "upload_bytes", "download_bytes", "udp_lost_percent",
          "udp_jitter_ms", "rtt_ms", "local_cpu_percent", "remote_cpu_percent",
          "test_seconds", "error", "icmp_rtt_ms", "icmp_loss_percent",
          "geo_country", "geo_city", "geo_asn", "geo_org", "geo_source", "asn_source"]
COLOR = False
WIDTH = 79
LIVE = False

UI_EN={
 "ИТОГОВАЯ СВОДКА":"FINAL SUMMARY",
 "TCP / РАЗДЕЛЬНЫЕ НАПРАВЛЕНИЯ":"TCP / SEPARATE DIRECTIONS",
 "TCP / ДУПЛЕКС":"TCP / BIDIRECTIONAL",
 "TCP / СТАТИСТИКА ПО РЕГИОНАМ":"TCP / REGIONAL STATISTICS",
 "ОШИБКИ И НЕДОСТУПНЫЕ УЗЛЫ":"ERRORS / UNREACHABLE NODES",
 "КАЧЕСТВО И ОБЪЁМ":"QUALITY / DATA VOLUME",
 "СЕТЕВАЯ ДОСТУПНОСТЬ":"NETWORK REACHABILITY",
 "ИЗМЕРЕНИЯ":"MEASUREMENTS",
 "ПРОВЕРКА ПОРТА":"PORT CHECK",
 "ИТОГ":"SUMMARY",
 "ПОДГОТОВКА":"SETUP",
 "Регионы":"Regions","Город":"City","Код":"Code","Узел":"Server",
 "Статус":"Status","Причина":"Reason","Адрес / DNS":"Address / DNS",
 "Всего замеров":"Total tests","Успешно":"Successful",
 "Заняты после повторов":"Busy after retries",
 "↑ Мбит/с":"↑ Mbps","↓ Мбит/с":"↓ Mbps","Мбит/с":"Mbps",
 "Повт. ↑":"Retransmits ↑","Повт. ↓":"Retransmits ↓",
 "Тест":"Test","Пот.":"Streams","Регионы":"Regions",
 "Лучший регион":"Best region","Мин.":"Min.","Макс.":"Max.",
 "Медиана":"Median","Джиттер, мс":"Jitter (ms)","RTT, мс":"RTT (ms)",
 "Полезные данные ↑":"Payload uploaded ↑","Полезные данные ↓":"Payload downloaded ↓",
 "Чистое время":"Test runtime","После измерений":"After tests",
 "Режим":"Profile","Количество замеров":"Measurements",
 "Повторы BUSY":"Busy retries","Попытки":"Attempts","Потери":"Loss",
 "Отдача":"Upload","Приём":"Download","Дуплекс":"Duplex",
 "Доступность":"Connectivity","Быстрый":"Quick","Обычный":"Standard",
 "Полный":"Full","Максимальный":"Maximum",
 "Время":"Duration","Параметр":"Parameter","Значение":"Value",
 "Полезные данные ↑":"Payload uploaded ↑","Полезные данные ↓":"Payload downloaded ↓",
 "Повторные попытки":"Retries","TCP-повторы":"TCP retransmissions",
 "Готово":"OK","Занят":"Busy","Ошибка":"Error","Таймаут":"Timeout",
 "Нет DNS":"No DNS","Нет маршрута":"No route","Отказ":"Refused",
 "Отменён":"Cancelled","Не поддерж.":"Unsupported",
 "01 / ГЕОГРАФИЯ":"01 / GEOGRAPHY",
 "02 / СЕМЕЙСТВО IP":"02 / IP FAMILY",
 "03 / УРОВЕНЬ ТЕСТИРОВАНИЯ":"03 / TEST PROFILE",
 "04 / НАСТРОЙКИ НАГРУЗКИ":"04 / LOAD SETTINGS",
 "05 / ГОТОВО К ЗАПУСКУ":"05 / READY TO START",
 "НАПРАВЛЕНИЯ TCP":"TCP DIRECTIONS",
 "ДИАГНОСТИКА И ОТЧЁТ":"DIAGNOSTICS / REPORT",
 "НАСТРОЙКИ TCP":"TCP SETTINGS",
 "Выбор":"Select","Автоматически":"Automatic",
 "Москва":"Moscow","Москва и Реутов":"Moscow and Reutov",
 "Все регионы":"All regions","Выбрать вручную":"Choose manually",
 "Только отдача":"Upload only","Только приём":"Download only",
 "Только дуплекс":"Duplex only","Доступность без нагрузки":"Connectivity without load",
 "Свои параметры":"Custom settings",
 "Узел / IP":"Node / IP","ICMP, мс / %":"ICMP ms / %",
 "Качество":"Quality","Результат":"Result","↑/↓ Мбит/с":"↑/↓ Mbps",
 "TCP-порт":"TCP port","Проверка":"Check","Замер":"Test",
 "Диагностика IP":"IP diagnostics","Нет отв.":"No reply",
 "DNS таймаут":"DNS timeout","Порт, мс":"Port ms"
}
UI_EN_PARTS=[
 ("Санкт-Петербург","Saint Petersburg"),("Петропавловск-Камчатский","Petropavlovsk-Kamchatsky"),
 ("Южно-Сахалинск","Yuzhno-Sakhalinsk"),("Новосибирск","Novosibirsk"),
 ("Владивосток","Vladivostok"),("Краснодар","Krasnodar"),("Казань","Kazan"),
 ("Тюмень","Tyumen"),("Якутск","Yakutsk"),("Иркутск","Irkutsk"),("Вологда","Vologda"),
 ("Ярославль","Yaroslavl"),("Реутов","Reutov"),("Москва","Moscow"),
 ("Быстрый","Quick"),("Обычный","Standard"),("Полный","Full"),
 ("Максимальный","Maximum"),("Доступность","Connectivity"),
 ("Без нагрузки","No load"),("Сервер","Server"),("Узлы","Nodes"),
 ("Узлов","Nodes"),("Регионы","Regions"),("Занят","Busy"),
 ("Только","Only"),("Проверка","Check"),("Выбор","Select"),
 ("Отмена","Cancel"),("Назад","Back"),("Нагрузка","Load"),
 ("нет данных","no data"),("Нет маршрута","No route"),
 ("Повторы","Retries"),("Потери","Loss"),("Готово","Ready")
]
def tr(value):
    v=str(value)
    if LANGUAGE!="en": return v
    if v in UI_EN: return UI_EN[v]
    for ru,en in UI_EN_PARTS:
        v=v.replace(ru,en)
    return v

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

def status_cell(status):
    return (tr(ST.get(status, status)) if status else "—", PALETTE.get(status, "90"))

def status_text(status):
    return paint(*status_cell(status))

def short_note(text, color=""):
    text=tr(text)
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
    if LANGUAGE=="en":
        return f"{sec//60} min {sec%60:02d} s" if sec >= 60 else f"{sec} s"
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
               description="Тест сети МТС. Без параметров — меню в терминале; без терминала — Москва, доступные IP, TCP.")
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
    family.add_argument("--both", dest="family", action="store_const", const=0, help="принудительно IPv4 и IPv6")
    family.add_argument("--auto", dest="family", action="store_const", const=None, help="автовыбор IP по локальным маршрутам (по умолчанию)")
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
    p.add_argument("--lang", choices=("auto","ru","en"), default="ru", help="interface language: ru (default), en, auto")
    p.add_argument("--ru", dest="lang", action="store_const", const="ru", help=argparse.SUPPRESS)
    p.add_argument("--en", dest="lang", action="store_const", const="en", help=argparse.SUPPRESS)
    p.add_argument("--interactive", action="store_true", help="открыть меню")
    p.add_argument("--non-interactive", action="store_true", help="без меню, даже без других параметров")
    p.add_argument("--udp", action="store_true", help="добавить UDP (один поток; при --bidir отдельно отдача/приём)")
    p.add_argument("--udp-rate", default=None, metavar="СКОРОСТЬ", help="верхняя скорость UDP (100M; максимум 250M по умолчанию)")
    p.add_argument("-t", "--time", type=bounded(1, 300), default=None, metavar="СЕК", help="время теста (5 с быстрый, остальные 10 с)")
    p.add_argument("-P", "--parallel", type=bounded(1, 32), default=None, metavar="N", help="TCP-потоки (4; максимум 8 по умолчанию)")
    p.add_argument("--port", type=bounded(1, 65535), default=3333, metavar="ПОРТ", help="порт iPerf3, по умолчанию 3333")
    p.add_argument("--retries", type=bounded(0, 20), default=5, metavar="N", help="число повторов при занятости, по умолчанию 5")
    p.add_argument("--retry-delay", type=bounded(1, 300), default=15, metavar="СЕК", help="начальное ожидание BUSY, по умолчанию 15 с")
    p.add_argument("--source-ipv4", metavar="IP", help="явный локальный исходный IPv4 для TCP/UDP/ICMP")
    p.add_argument("--source-ipv6", metavar="IP", help="явный локальный исходный IPv6 для TCP/UDP/ICMP")
    p.add_argument("--precheck", action="store_true", help="только DNS, ICMP и TCP-порт, без нагрузки")
    p.add_argument("--no-ping", action="store_true", help="не измерять ICMP RTT")
    zero = p.add_mutually_exclusive_group()
    zero.add_argument("--zero-copy", dest="zero_copy", action="store_true", help="TCP zero-copy (-Z)")
    zero.add_argument("--no-zero-copy", dest="zero_copy", action="store_false", help="не использовать TCP zero-copy")
    p.set_defaults(zero_copy=None)
    p.add_argument("--omit", type=bounded(0, 30), default=0, metavar="СЕК", help="разогрев TCP перед измерением")
    p.add_argument("--verbose", "-v", action="store_true", help="подробные таблицы, статистика и причины ошибок")
    p.add_argument("--geo-online", action="store_true", help="разрешить HTTPS-запросы к ipapi.co для недостающих геоданных IP узлов")
    p.add_argument("--geo-city-db", metavar="MMDB", help="путь к локальной базе GeoIP City")
    p.add_argument("--geo-asn-db", metavar="MMDB", help="путь к локальной базе GeoIP ASN")
    p.add_argument("--no-live", action="store_true", help="без текущей скорости в терминале")
    p.add_argument("--out", "--bench-dir", dest="out", default="./bench", metavar="КАТАЛОГ", help="каталог для JSON, CSV, Markdown и журналов (по умолчанию ./bench)")
    p.add_argument("--no-save", action="store_true", help="не сохранять отчёт в ./bench (только экран)")
    p.add_argument("--share", action="store_true", help="вывести компактный Markdown-отчёт для копирования")
    color_flags=p.add_mutually_exclusive_group()
    color_flags.add_argument("--no-color", action="store_true", help="без ANSI-цветов")
    color_flags.add_argument("--color", choices=("auto","always","never"), default="auto", help="цвета: автоматически / всегда / никогда")
    a = p.parse_args(argv)
    for family in (4,6):
        name=f"source_ipv{family}"
        value=getattr(a,name)
        if value:
            try: addr=ipaddress.ip_address(value)
            except ValueError: p.error(f"--source-ipv{family}: invalid IP")
            if addr.version!=family or addr.is_unspecified or addr.is_multicast:
                p.error(f"--source-ipv{family}: invalid source address")
            setattr(a,name,str(addr))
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

def route_info():
    """Only local kernel information: no DNS, HTTP or bandwidth probe."""
    info = {family: {"state":"unknown","source":None,"dev":None,"addresses":[]} for family in (4,6)}
    ip = shutil.which("ip")
    def ip_json(args):
        if not ip:
            return None
        try:
            proc = output_of([ip,"-j",*args],1.5)
            data = json.loads(proc.stdout)
            return data if proc.returncode==0 and isinstance(data,list) else None
        except (OSError,ValueError,TypeError,subprocess.TimeoutExpired):
            return None
    for interface in ip_json(["address","show","up"]) or []:
        if not isinstance(interface,dict):
            continue
        dev = interface.get("ifname","")
        for entry in interface.get("addr_info",[]) or []:
            if not isinstance(entry,dict) or entry.get("scope")!="global":
                continue
            try:
                addr = ipaddress.ip_address(entry["local"])
            except (KeyError,ValueError,TypeError):
                continue
            if addr.is_loopback or addr.is_link_local or addr.is_unspecified or addr.is_multicast:
                continue
            if entry.get("tentative") or entry.get("dadfailed") or set(entry.get("flags",[]) or []) & {"tentative","dadfailed"}:
                continue
            info[addr.version]["addresses"].append({"dev":dev,"address":str(addr),"prefix":entry.get("prefixlen")})
    # Documentation networks: route lookup only, not a connection to MTS.
    for family,destination in ((4,"192.0.2.1"),(6,"2001:db8::1")):
        current = info[family]
        routes = ip_json([f"-{family}","route","get",destination])
        if routes and isinstance(routes[0],dict):
            route = routes[0]
            source = route.get("prefsrc") or route.get("src")
            try:
                addr=ipaddress.ip_address(source)
                if addr.version==family and not (addr.is_unspecified or addr.is_loopback or addr.is_link_local):
                    current.update(state="ready",source=str(addr),dev=route.get("dev"))
                    continue
            except (ValueError,TypeError):
                pass
        # Portable fallback: UDP connect selects a source/route without sending data.
        try:
            with socket.socket(socket.AF_INET if family==4 else socket.AF_INET6,socket.SOCK_DGRAM) as sock:
                sock.settimeout(1)
                sock.connect((destination,9))
                source = sock.getsockname()[0]
            addr = ipaddress.ip_address(source)
            if not addr.is_unspecified and not addr.is_loopback and not addr.is_link_local:
                dev = next((x["dev"] for x in current["addresses"] if x["address"]==source),None)
                current.update(state="ready",source=source,dev=dev)
        except OSError as exc:
            if exc.errno in (errno.ENETUNREACH,errno.EHOSTUNREACH,errno.EADDRNOTAVAIL,errno.EAFNOSUPPORT,errno.EPROTONOSUPPORT):
                current["state"] = "missing"
        except ValueError:
            pass
    return info

def auto_family(info):
    # Exclude only a known missing family when the other has a usable route.
    for family in (4,6):
        if info[family]["state"]=="ready" and info[10-family]["state"]=="missing":
            return family
    return 0

def family_label(family):
    return f"IPv{family}" if family else "IPv4 + IPv6"

def terminal_text(value):
    return "".join(c if c.isprintable() else " " for c in str(value))

def network_lines(info):
    for family in (4,6):
        data = info[family]
        state = data["state"]
        badge,color = {"ready":("МАРШРУТ ЕСТЬ","1;32"),"missing":("НЕТ МАРШРУТА","1;33"),
                       "unknown":("НЕ ОПРЕДЕЛЁН","1;33")}[state]
        print("  "+paint(f"IPv{family}","1;36")+"  "+paint(badge,color),flush=True)
        if data.get("source"):
            short_note("    Исходный адрес: "+terminal_text(data["source"])+
                       ("  ·  "+terminal_text(data["dev"]) if data.get("dev") else ""),"39")
        # Show additional interface addresses without flooding the menu on hosts with many tunnels.
        entries = data.get("addresses",[])
        other = [x for x in entries if x["address"]!=data.get("source")]
        for entry in other[:4]:
            address = terminal_text(entry["address"])
            if isinstance(entry.get("prefix"),int):
                address += "/"+str(entry["prefix"])
            short_note("    "+terminal_text(entry["dev"])+": "+address,"90")
        if len(other)>4:
            short_note(f"    Ещё адресов: {len(other)-4}","90")
        if not data.get("source") and not entries:
            short_note("    Нет обнаруженных нелокальных адресов","90")
    short_note("Локальная маршрутизация, не проверка доступа в интернет; внешний адрес за NAT может отличаться.","90")

class BackMenu(Exception):
    pass

class Menu:
    """Number/arrow selection on a controlling TTY; plain line mode is the fallback."""
    def __init__(self, terminal, keys=None):
        self.terminal = terminal
        self.keys = keys
        if keys is None:
            try:
                self.keys = os.isatty(terminal.fileno()) and sys.stdout.isatty() and os.environ.get("TERM") not in (None,"dumb")
                if self.keys:
                    import termios
                    termios.tcgetattr(terminal.fileno())
            except (OSError,ValueError,AttributeError,ImportError):
                self.keys = False
    def heading(self,title,detail=""):
        print("\n"+paint(tr(title),"1;36"),flush=True)
        if detail:
            short_note(detail,"90")
    def ask(self,prompt,default,validate=lambda x: True):
        while True:
            print("  "+paint(tr(prompt),"1")+" "+paint(f"[{default}]","36")+": ",end="",flush=True)
            answer=self.terminal.readline()
            if not answer:
                raise KeyboardInterrupt
            answer=answer.strip() or str(default)
            if answer.casefold() in ("q","quit","выход"):
                raise KeyboardInterrupt
            if answer.casefold() in ("b","back","назад"):
                raise BackMenu
            try:
                valid=validate(answer)
            except (ValueError,OverflowError):
                valid=False
            if valid:
                return answer
            short_note("Некорректный выбор. Повторите, b — назад, q — выход.","1;33")
    def integer(self,prompt,default,lo,hi):
        return self.ask(prompt,default,lambda x: x.isascii() and x.isdigit() and len(x)<=10 and lo<=int(x)<=hi)
    def option_lines(self,options,active):
        lines=[]
        width=max(10,min(88,WIDTH-8))
        for i,option in enumerate(options,1):
            label,detail,color=option
            label,detail=tr(label),tr(detail)
            selected=i==active
            marker=paint("›","1;36") if selected else " "
            key=paint(f"{i:>2}.","1;36" if selected else "90")
            chunks=textwrap.wrap(label,width=width) or [""]
            lines.append(f"  {marker} {key} "+paint(chunks[0],("1;"+color if color else "1") if selected else color or "39"))
            lines.extend("       "+paint(c,color or "39") for c in chunks[1:])
            if detail:
                lines.extend("       "+paint(c,"90") for c in textwrap.wrap(detail,width=width))
        return lines
    def choose(self,title,options,default=1,detail=""):
        self.heading(title,detail)
        options=[(x,"","") if isinstance(x,str) else x for x in options]
        # Cursor redraw is used only when the entire menu fits on screen.
        if self.keys and WIDTH>=60 and len(self.option_lines(options,default))+2<shutil.get_terminal_size((80,24)).lines:
            try:
                return self.choose_keys(options,default)
            except OSError:
                self.keys=False
        for line_text in self.option_lines(options,default):
            print(line_text,flush=True)
        return int(self.ask("Выбор",default,lambda x: x.isascii() and x.isdigit() and len(x)<=3 and 1<=int(x)<=len(options)))
    def choose_keys(self,options,default):
        import termios
        import tty
        fd=self.terminal.fileno()
        attrs=termios.tcgetattr(fd)
        # cbreak leaves signal processing enabled; always restore normal echo and line input.
        active=default
        lines=self.option_lines(options,active)
        print("\n".join(lines),flush=True)
        print(paint("  ↑/↓ или цифра · Enter — выбрать · b — назад · q — выход","90"),flush=True)
        previous_term=signal.getsignal(signal.SIGTERM)
        def interrupted(_signum,_frame):
            raise KeyboardInterrupt
        signal.signal(signal.SIGTERM,interrupted)
        try:
            tty.setcbreak(fd,termios.TCSANOW)
            while True:
                key=os.read(fd,1)
                if not key or key in (b"q",b"Q",b"\x04"):
                    raise KeyboardInterrupt
                if key in (b"b",b"B"):
                    raise BackMenu
                if key in (b"\r",b"\n"):
                    print("  "+paint("✓","1;32")+" "+options[active-1][0],flush=True)
                    return active
                old=active
                if key==b"\x1b":
                    extra=b""
                    deadline=time.monotonic()+0.08
                    while len(extra)<8 and time.monotonic()<deadline and select.select([fd],[],[],max(0,deadline-time.monotonic()))[0]:
                        extra+=os.read(fd,1)
                        if extra[-1:] in b"ABCD~HF":
                            break
                    if extra.endswith(b"A"):
                        active=(active-2)%len(options)+1
                    elif extra.endswith(b"B"):
                        active=active%len(options)+1
                    elif not extra:
                        raise BackMenu
                elif key in (b"k",b"K"):
                    active=(active-2)%len(options)+1
                elif key in (b"j",b"J"):
                    active=active%len(options)+1
                elif b"1"<=key<=b"9" and int(key)<=len(options):
                    active=int(key)
                if active!=old:
                    updated=self.option_lines(options,active)
                    # Cursor starts below the help line. Height is independent of selection.
                    sys.stdout.write(f"\033[{len(lines)+1}A\r")
                    for text in updated:
                        sys.stdout.write("\033[2K"+text+"\n")
                    sys.stdout.write("\033[2K"+paint("  ↑/↓ или цифра · Enter — выбрать · b — назад · q — выход","90")+"\n")
                    sys.stdout.flush()
                    lines=updated
        finally:
            try:
                termios.tcsetattr(fd,termios.TCSADRAIN,attrs)
            finally:
                signal.signal(signal.SIGTERM,previous_term)

def city_numbers(raw):
    selected=[]
    try:
        for token in re.split(r"[,\s]+",raw.strip()):
            if not re.fullmatch(r"[0-9]{1,2}(?:-[0-9]{1,2})?",token):
                return []
            first,_,last=token.partition("-")
            lo,hi=int(first),int(last or first)
            if not 1<=lo<=hi<=len(SERVERS):
                return []
            selected.extend(range(lo,hi+1))
    except ValueError:
        return []
    return list(dict.fromkeys(selected))

def profile_options(region_args, family_args):
    variants=[
        ("I   ■□□□  Быстрый", "--quick", "32", "P4 дуплекс, 5 с. Одновременная скорость, без отдельных пиков."),
        ("II  ■■□□  Обычный", "--standard", "36", "P4 дуплекс и отдельные ↑/↓, 10 с. Рекомендуется."),
        ("III ■■■□  Полный", "--full", "35", "P1/P4 TCP, дуплекс, UDP 100M. Потери и джиттер."),
        ("IV  ■■■■  Максимальный", "--max", "33", "P1/P4/P8 все направления, UDP 125/250M, zero-copy."),
        ("Только отдача", "--upload", "39", "TCP P4; отдельная скорость."),
        ("Только приём", "--download", "39", "TCP P4; отдельная скорость."),
        ("Доступность без нагрузки", "--precheck", "32", "DNS, TCP-порт и ICMP; без передачи тестового трафика."),
        ("Свои параметры", "", "39", "Направления, время, потоки, UDP и zero-copy.")
    ]
    options=[]
    for label,flag,color,desc in variants:
        if flag:
            a=parse_args([*region_args,*family_args,flag])
            tasks=plan_tasks(select_servers(a),a)
            seconds=sum(task_seconds(t,a) for t in tasks)
            desc += f"  •  {len(tasks)} зам. / "+(duration(seconds) if not a.precheck else "без нагрузки")
        options.append((label,desc,color))
    return options

def traffic_estimate(tasks,a):
    # Illustrative volume if each TCP direction actually achieves 1 Gbit/s.
    tcp_seconds=sum(task_seconds(t,a)*(2 if t["mode"]=="bidir" else 1)
                    for t in tasks if t["protocol"]=="TCP" and t["mode"]!="check")
    udp_bytes=0
    for task in tasks:
        if task["protocol"]=="UDP":
            target=task.get("udp_rate") or a.udp_rate
            bps=int(target.rstrip("KMG"))*{"K":1000,"M":10**6,"G":10**9}.get(target[-1],1)
            udp_bytes+=bps*a.time/8
    return tcp_seconds*1e9/8+udp_bytes

def interactive_menu(terminal,info=None,client_available=True):
    info=route_info() if info is None else info
    menu=Menu(terminal)
    title_banner()
    short_note("Enter — по умолчанию; b — назад; q — отмена.","90")
    network_lines(info)
    if not client_available:
        short_note("iPerf3 не установлен. Для нагрузочных замеров: apt install -y iperf3. Проверка доступности работает без него.","1;33")
    # Wizard stages are independent, with retained previous selections on Back.
    state={}
    step=0
    while True:
        try:
            if step==0:
                region=menu.choose("01 / ГЕОГРАФИЯ",[
                    ("Москва","1 узел • минимальное время","36"),
                    ("Москва и Реутов","2 узла • сравнение площадок","39"),
                    ("Все регионы","15 узлов • полный географический охват","33"),
                    ("Выбрать вручную","Любое количество узлов и диапазоны","39"),
                    "Европейская часть (7 узлов)","Урал и Сибирь (4 узла)","Дальний Восток (4 узла)"],
                    default=state.get("region",1))
                args=[]
                if region==2:
                    args=["--server","msk","--server","reutov"]
                elif region==3:
                    args=["--all"]
                elif region==4:
                    menu.heading("ВЫБОР УЗЛОВ")
                    for i,(_,city,host,*_) in enumerate(SERVERS,1):
                        short_note(f"{i:>2}. {city}  ·  {host}")
                    raw=menu.ask("Номера через запятую / диапазоны",state.get("cities","1"),lambda x: bool(city_numbers(x)))
                    state["cities"]=raw
                    for i in city_numbers(raw):
                        args+=["--server",SERVERS[i-1][0]]
                elif region in (5,6,7):
                    for server in {5:SERVERS[:7],6:SERVERS[7:11],7:SERVERS[11:]}[region]:
                        args+=["--server",server[0]]
                state.update(region=region,region_args=args)
            elif step==1:
                recommended=auto_family(info)
                def family_option(family):
                    data=info[family]
                    status={"ready":"маршрут обнаружен","missing":"маршрут не найден; тест может завершиться ошибкой","unknown":"состояние неизвестно"}[data["state"]]
                    return f"IPv{family}",status, "32" if data["state"]=="ready" else "33"
                family=menu.choose("02 / СЕМЕЙСТВО IP",[
                    ("Автоматически",family_label(recommended)+" • исключаем только явно отсутствующий маршрут","36"),
                    family_option(4),family_option(6),("IPv4 + IPv6 принудительно","Включая отсутствующие локальные маршруты","39")],
                    default=state.get("family",1),detail="Автовыбор не заменяет фактическую проверку серверов.")
                fam= {1:recommended,2:4,3:6,4:0}[family]
                state.update(family=family,family_args=["-"+str(fam)] if fam else ["--both"])
            elif step==2:
                profile=menu.choose("03 / УРОВЕНЬ ТЕСТИРОВАНИЯ",profile_options(state["region_args"],state["family_args"]),
                    default=state.get("profile",2 if client_available else 7),detail="I–IV — полнота, а не процент скорости. Все TCP-тесты без ограничения. Время — для выбранных узлов/IP.")
                state["profile"]=profile
            elif step==3:
                profile=state["profile"]
                flags={1:"--quick",2:"--standard",3:"--full",4:"--max",5:"--upload",6:"--download",7:"--precheck"}
                args=[*state["region_args"],*state["family_args"]]
                if profile in flags:
                    args.append(flags[profile])
                if profile==8:
                    d=menu.choose("НАПРАВЛЕНИЯ TCP",["Дуплекс и раздельные замеры","Только дуплекс","Только отдача","Только приём"],default=state.get("direction",1))
                    state["direction"]=d
                    args+={1:[],2:["--bidir"],3:["--upload"],4:["--download"]}[d]
                    udp=menu.choose("UDP",["Без UDP","UDP в выбранных направлениях"],default=state.get("udp",1))
                    state["udp"]=udp
                    if udp==2:
                        args.append("--udp")
                a=parse_args(args)
                if profile!=7:
                    customize=profile==8 or menu.choose("04 / НАСТРОЙКИ НАГРУЗКИ",[
                        (f"Рекомендуемые · {a.time} с / P{a.parallel}","Параметры выбранного профиля; ICMP включён, 5 повторов BUSY","36"),
                        ("Расширенная настройка","Время, потоки, UDP, разогрев, zero-copy и ожидание сервера","39")],default=state.get("customize",1))==2
                    state["customize"]=2 if customize else 1
                    if customize:
                        values=state.setdefault("custom_values",{}).setdefault(profile,{})
                        def value(flag,prompt,default,lo,hi):
                            answer=menu.integer(prompt,values.get(flag,default),lo,hi)
                            values[flag]=answer
                            args.extend([flag,answer])
                        menu.heading("ПАРАМЕТРЫ TCP","P1 лучше показывает один поток; P4/P8 могут повысить скорость, но увеличивают нагрузку на CPU и сервер. Длительный тест показывает устойчивость.")
                        value("-t","Секунд на замер (1–300)",a.time,1,300)
                        value("-P","TCP-потоки (1–32)",a.parallel,1,32)
                        if profile in (3,4) or "--udp" in args:
                            udp_rate=menu.ask("Лимит UDP (например 100M)",values.get("--udp-rate",a.udp_rate),lambda x: bool(re.fullmatch(r"[1-9][0-9]{0,8}[KMG]?",x)))
                            values["--udp-rate"]=udp_rate
                            args+=["--udp-rate",udp_rate]
                        z=menu.choose("ZERO-COPY",["Обычный TCP","Zero-copy (-Z)"],default=values.get("zero",2 if a.zero_copy else 1),
                            detail="Снижает копирование данных и может помочь при ограничении CPU. Не меняет лимит канала.")
                        values["zero"]=z
                        args.append("--zero-copy" if z==2 else "--no-zero-copy")
                        value("--omit","Разогрев TCP, секунд (0–30)",a.omit,0,30)
                        value("--retries","Повторов BUSY (0–20)",a.retries,0,20)
                        value("--retry-delay","Начальная пауза BUSY, с (1–300)",a.retry_delay,1,300)
                # ICMP and reporting remain independent of profile.
                report=menu.choose("ДИАГНОСТИКА И ОТЧЁТ",[
                    ("ICMP после тестов · сохранить в ./bench","JSON, CSV, Markdown (поделиться) и журналы","36"),
                    ("ICMP после тестов · только экран","Пинг не задерживает начало измерений","39"),
                    ("Без ICMP · сохранить в ./bench","JSON, CSV, Markdown (поделиться) без пинга","39"),
                    ("Без ICMP · только экран","Только вывод в терминал","39")],default=state.get("report",1))
                state["report"]=report
                if report in (3,4):
                    args.append("--no-ping")
                if report in (2,4):
                    args.append("--no-save")
                state["args"]=args
            elif step==4:
                a=parse_args(state["args"])
                servers=select_servers(a)
                tasks=plan_tasks(servers,a)
                card_lines=[paint(preset_summary(a,servers,tasks),"1;36")]
                if not a.precheck:
                    for label,detail in test_plan_details(a,tasks):
                        card_lines.append(paint(pad(label,12),"90")+detail)
                save_label=localize("только экран","screen only") if a.no_save else f"{a.out} (json · csv · md)"
                card_lines.append(paint(pad("ICMP",12),"90")+localize("выключен","off") if a.no_ping else paint(pad("ICMP",12),"90")+localize("после измерений","after tests"))
                card_lines.append(paint(pad(localize("Сохранение","Save"),12),"90")+paint(save_label,"32" if not a.no_save else "90"))
                if not a.precheck:
                    card_lines.append(paint(f"≈ {human_bytes(traffic_estimate(tasks,a))} @ 1 Гбит/с · TCP без ограничения · ↕ дуплекс","33"))
                print()
                for card_line in render_card("◈ "+tr("ПАРАМЕТРЫ ЗАПУСКА") if LANGUAGE=="en" else "◈ ПАРАМЕТРЫ ЗАПУСКА",card_lines,WIDTH):
                    print(card_line,flush=True)
                confirm=menu.choose("05 / ГОТОВО К ЗАПУСКУ",[
                    ("Начать тестирование","","32"),
                    ("Изменить параметры","","39"),
                    ("Вернуться к географии","","39"),
                    ("Отмена","","39")])
                if confirm==1:
                    return a
                if confirm==2:
                    step=3
                    continue
                if confirm==3:
                    step=0
                    continue
                raise KeyboardInterrupt
            step+=1
        except BackMenu:
            step=max(0,step-1)

def test_plan_details(a,tasks):
    directions={"bidir":"↕","upload":"↑","download":"↓"}
    tcp,udp=defaultdict(set),defaultdict(set)
    for t in tasks:
        if t["protocol"]=="TCP" and t["mode"]!="check":
            tcp[t["streams"]].add(t["mode"])
        elif t["protocol"]=="UDP":
            udp[t["udp_rate"]].add(t["mode"])
    order=("bidir","upload","download")
    arrow=lambda modes: "/".join(directions[m] for m in order if m in modes)
    lines=[]
    if tcp:
        lines.append(("TCP",", ".join(f"P{n} {arrow(modes)}" for n,modes in sorted(tcp.items()))+
                      (" · zero-copy" if a.zero_copy else "")+(f" · разогрев {a.omit} с" if a.omit else "")))
    if udp:
        def target_label(target):
            if target.isdigit():
                return f"{int(target)/1e6:g}M"
            return target
        lines.append(("UDP",", ".join(f"{target_label(target)} {arrow(modes)}" for target,modes in udp.items())+" · лимит отправителя"))
    lines.append(("Очередь",f"до {a.retries} повторов BUSY · пауза от {a.retry_delay} с"))
    return lines

def preset_summary(a,servers,tasks):
    return (f"{len(servers)} узл. · {family_label(a.family)} · "+
            ("Доступность" if a.precheck else PROFILES[a.profile]+(" / "+LABEL[a.mode] if a.mode else ""))+
            f" · {len(tasks)} зам."+
            ("" if a.precheck else f" · {duration(sum(task_seconds(t,a) for t in tasks))} · {a.time} с / P{a.parallel}"))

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

def probe(addr, port, family, source=None):
    try:
        with socket.socket(socket.AF_INET if family == 4 else socket.AF_INET6, socket.SOCK_STREAM) as s:
            s.settimeout(3)
            if source: s.bind((source,0))
            start = time.monotonic()
            s.connect((addr, port))
            return "OK", (time.monotonic()-start)*1000, ""
    except socket.timeout:
        return "TIMEOUT", None, "Истекло время подключения"
    except OSError as e:
        status = "REFUSED" if e.errno == errno.ECONNREFUSED else "NO_ROUTE" if e.errno in (errno.ENETUNREACH, errno.EHOSTUNREACH) else "FAIL"
        return status, None, str(e)

def choose_ipv6_source(addr,port,network):
    """Only try another source on the actual target's kernel-selected interface."""
    if not network or network[6]["state"]!="ready": return None
    local=network[6]["addresses"]
    if len(local)<2 or not shutil.which("ip"): return None
    try:
        proc=output_of(["ip","-j","-6","route","get",addr],2)
        route=json.loads(proc.stdout)[0]
        if proc.returncode or not isinstance(route,dict):return None
        dev=route.get("dev"); default=route.get("prefsrc") or route.get("src")
        if not dev or not default:return None
        alternatives=[entry["address"] for entry in local if entry["dev"]==dev
                      and entry["address"]!=default and ipaddress.ip_address(entry["address"]).is_global]
    except (OSError,ValueError,TypeError,IndexError,KeyError,subprocess.TimeoutExpired):
        return None
    if not alternatives:return None
    # Successful default TCP route stays untouched; only switch on a real
    # target connection failure and an independently successful alternate.
    status,_,_=probe(addr,port,6)
    if status=="OK":return None
    for source in alternatives[:3]:
        status,_,_=probe(addr,port,6,source)
        if status=="OK":return source
    return None


def ping(addr, family, source=None):
    if not shutil.which("ping"):
        return None, None
    cmd = ["ping", f"-{family}", "-n", "-c", "3"]
    if platform.system() == "Linux":
        cmd += ["-W", "1", "-w", "4"]
    if source: cmd.extend(["-I",source])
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
            retrans=metric(s,"retransmits")
            row[direction+"_retransmits"] = retrans if isinstance(retrans,int) and not isinstance(retrans,bool) else None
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
    source=getattr(a,f"source_ipv{task['ip_family']}",None) or task.get('source_bind')
    if source: task["source_bind"]=source
    if task["mode"] == "check":
        status, rtt, error = probe(task["address"], a.port, task["ip_family"], source) if source else probe(task["address"], a.port, task["ip_family"])
        return {**task, "status": status, "rtt_ms": rtt, "error": error}
    cmd = ["iperf3", "-c", task["address"], "-p", str(a.port), f"-{task['ip_family']}",
           "-t", str(a.time), "--connect-timeout", "3000"]
    if source: cmd += ["-B",source]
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
                next_task=min(queue,key=lambda item:ready[item[0]["code"]])[0]
                progress.update(next_task,done+1,localize("Ожидание ","Wait ")+str(math.ceil(wait))+localize(" с"," s"))
                sleep(min(wait,1.0) if progress.live else wait)
                continue
            task, attempt = queue.pop(index)
            progress.update(task,done+1,localize("Тест ","Test ")+str(attempt))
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

def geo_db_path(explicit,kind):
    if explicit:
        return Path(explicit).expanduser() if Path(explicit).expanduser().is_file() else None
    for root in ("/usr/share/GeoIP","/var/lib/GeoIP","/usr/local/share/GeoIP"):
        for stem in ("GeoLite2","GeoIP2","DBIP"):
            path=Path(root)/f"{stem}-{kind}.mmdb"
            if path.is_file():
                return path
    return None

def geo_scalar(tool,path,address,*keys):
    """mmdblookup prints typed scalars, not JSON maps."""
    if not tool or not path:
        return None
    try:
        proc=output_of([tool,"--file",str(path),"--ip",address,*keys],2)
        if proc.returncode:
            return None
        match=re.fullmatch(r'\s*("(?:[^"\\]|\\.)*"|[0-9]+)\s+<(?:utf8_string|uint16|uint32|uint64)>\s*',proc.stdout)
        return json.loads(match[1]) if match else None
    except (OSError,ValueError,TypeError,subprocess.TimeoutExpired):
        return None

def geo_text(value,limit=96):
    if not isinstance(value,str):
        return None
    cleaned=" ".join(terminal_text(value).split())[:limit]
    return cleaned if cleaned and cleaned[0] not in "=+-@" else None

def geo_asn(value):
    match=re.fullmatch(r"(?:AS)?([0-9]{1,10})",str(value or ""),re.I)
    return int(match[1]) if match and 0<int(match[1])<=4294967295 else None

def geo_country(value):
    return value.upper() if isinstance(value,str) and re.fullmatch(r"[A-Za-z]{2}",value) else None

class GeoLookup:
    """Cache per destination; no third-party traffic unless explicitly enabled."""
    def __init__(self,a):
        self.city=geo_db_path(a.geo_city_db,"City")
        self.asn=geo_db_path(a.geo_asn_db,"ASN")
        self.tool=shutil.which("mmdblookup") if self.city or self.asn else None
        self.online=a.geo_online
        self.curl=shutil.which("curl") if self.online else None
        self.cache={}
        self.online_failed=False
    def get(self,address):
        if not address:
            return {}
        try:
            ip=ipaddress.ip_address(address)
            if not ip.is_global or ip.is_multicast:
                return {}
        except ValueError:
            return {}
        address=str(ip)
        if address in self.cache:
            return dict(self.cache[address])
        result={}
        if self.tool and self.city:
            country=geo_country(geo_scalar(self.tool,self.city,address,"country","iso_code"))
            city=geo_text(geo_scalar(self.tool,self.city,address,"city","names","ru" if LANGUAGE=="ru" else "en"))
            if not city and LANGUAGE=="ru":
                city=geo_text(geo_scalar(self.tool,self.city,address,"city","names","en"))
            if country or city:
                result.update(geo_country=country,geo_city=city,geo_source=self.city.name)
        if self.tool and self.asn:
            asn=geo_asn(geo_scalar(self.tool,self.asn,address,"autonomous_system_number"))
            org=geo_text(geo_scalar(self.tool,self.asn,address,"autonomous_system_organization"))
            if asn or org:
                result.update(geo_asn=asn,geo_org=org,asn_source=self.asn.name)
        if self.curl and not self.online_failed and not all(result.get(k) for k in ("geo_country","geo_city","geo_asn")):
            try:
                proc=output_of([self.curl,"--disable","--silent","--fail","--proto","=https",
                    "--connect-timeout","2","--max-time","4","--max-filesize","65536",
                    "https://ipapi.co/"+address+"/json/"],5)
                data=json.loads(proc.stdout) if proc.returncode==0 and len(proc.stdout)<=65536 else {}
                if not isinstance(data,dict) or data.get("error") or ipaddress.ip_address(data.get("ip",""))!=ip:
                    self.online_failed=True
                else:
                    country=geo_country(data.get("country_code"))
                    city=geo_text(data.get("city"))
                    asn=geo_asn(data.get("asn"))
                    org=geo_text(data.get("org"))
                    if not result.get("geo_country") and not result.get("geo_city") and (country or city):
                        result.update(geo_country=country,geo_city=city,geo_source="ipapi.co")
                    if not result.get("geo_asn") and not result.get("geo_org") and (asn or org):
                        result.update(geo_asn=asn,geo_org=org,asn_source="ipapi.co")
            except (OSError,ValueError,TypeError,subprocess.TimeoutExpired):
                self.online_failed=True
        self.cache[address]=result
        return dict(result)

def localize(ru,en):
    return en if LANGUAGE=="en" else ru

def endpoint_key(row):
    return row.get("hostname"),row.get("ip_family")

def endpoint_address(endpoint):
    addresses=endpoint.get("addresses") or []
    return addresses[0] if addresses else endpoint.get("hostname","—")

def geo_label(endpoint):
    location=", ".join(str(endpoint[k]) for k in ("geo_city","geo_country") if endpoint.get(k))
    asn="AS"+str(endpoint["geo_asn"]) if endpoint.get("geo_asn") else ""
    return " · ".join(x for x in (location,asn,endpoint.get("geo_org")) if x)

def retrans_cell(row,direction):
    val=row.get(direction+"_retransmits")
    # iPerf3 reports sender-side counters. Missing or invalid is not zero.
    return str(val) if isinstance(val,int) and not isinstance(val,bool) and val>=0 else "—"

def speed_cell(row,direction):
    if not row:
        return ("—","90")
    if row["status"]!="OK":
        return status_cell(row["status"])
    return metric_cell(row.get(direction+"_mbps"),1,"32" if direction=="upload" else "36")

def ratio_pair(up,down,field,digits=1,suffix=""):
    def value(r):
        if not r or r.get("status")!="OK" or r.get(field) is None:
            return "—"
        return number(r[field],digits)+suffix
    return value(up)+"/"+value(down)

def group_results(rows):
    """A duplex is distinct from simplex; only pair matching separate directions."""
    groups=defaultdict(dict)
    for r in rows:
        mode=r["mode"]
        key=(endpoint_key(r),r["protocol"],r["streams"],r.get("udp_rate"),"bidir" if mode=="bidir" else "check" if mode=="check" else "simplex")
        groups[key][mode]=r
    positions={entry[2]:i for i,entry in enumerate(SERVERS)}
    return sorted(groups.items(),key=lambda item:(positions.get(item[0][0][0],999),item[0][0][1],
                  item[0][1]!="TCP",item[0][2],item[0][3] or "",item[0][4]!="bidir"))

def compact_report(rows,endpoints,a):
    lookup={endpoint_key(e):e for e in endpoints}
    grouped=group_results(rows)
    check=a.precheck
    has_ping=not a.no_ping
    geo_used=any(geo_label(e) for e in endpoints)
    # Endpoint metadata is outside the measurement grid. Preserve full IP/DNS
    # tokens and spend the remaining width on actual performance metrics.
    if check:
        headers=["TCP-порт","Порт, мс"]
        ideal=[20,14]; minimum=[10,8]
        right=(1,)
    else:
        headers=["Тест","↑ Мбит/с","↓ Мбит/с","Качество"]
        ideal=[13,12,12,32]; minimum=[9,8,8,16]
        right=(1,2)
    t=None
    seen=set()
    for (key,proto,n,target,kind),ds in grouped:
        first=key not in seen
        seen.add(key)
        sample=next(iter(ds.values()))
        e=lookup.get(key,{**sample,"addresses":[sample["address"]] if sample.get("address") else []})
        city=tr(sample["city"])
        family=f"IPv{sample['ip_family']}"
        if first:
            if t: t.finish()
            print()
            for chunk in wrap_cell(city+"  ·  "+family,WIDTH):
                print(paint(chunk,"1;36"))
            for line_ in record_field("Адрес / DNS",endpoint_address(e),WIDTH):
                print(line_)
            source=e.get("source_bind") or sample.get("source_bind")
            if source:
                for line_ in record_field(localize("Исходный адрес","Source address"),source,WIDTH):
                    print(line_)
            geo=geo_label(e)
            if geo:
                for line_ in record_field(localize("GeoIP / ASN","GeoIP / ASN"),geo,WIDTH): print(line_)
            if has_ping:
                rtt=e.get("icmp_rtt_ms")
                loss=e.get("icmp_loss_percent")
                icmp=(number(rtt,2) if rtt is not None else "—")+"/"+(number(loss,1)+"%" if loss is not None else "—")
                for line_ in record_field("ICMP",icmp,WIDTH):print(line_)
            t=Table(headers,ideal,minimum,right=right,compact=True)
            t.start()
        if check:
            r=ds["check"]
            t.row([status_cell(r["status"]),metric_cell(r.get("rtt_ms"),2)])
            continue
        up=ds.get("bidir") if kind=="bidir" else ds.get("upload")
        down=ds.get("bidir") if kind=="bidir" else ds.get("download")
        if proto=="TCP":
            arrows="↕" if kind=="bidir" else "↑↓" if up and down else "↑" if up else "↓"
            label=f"TCP P{n} {arrows}"
        else:
            label="UDP "+task_label(sample).split(" ")[1]
        if kind=="bidir" and up["status"]!="OK":
            # One status for a duplex failure, not two identical errors.
            u,d=("—","90"),("—","90")
        else:
            u,d=speed_cell(up,"upload"),speed_cell(down,"download")
        quality=[]
        if kind=="bidir" and up["status"]!="OK":
            quality.append(status_cell(up["status"])[0])
        if proto=="TCP":
            if any(r and r.get("status")=="OK" and r.get(direction+"_retransmits") is not None for r,direction in ((up,"upload"),(down,"download"))):
                quality.append(localize("Повт. ","Retx ")+(retrans_cell(up,"upload") if up and up["status"]=="OK" else "—")+"/"+(retrans_cell(down,"download") if down and down["status"]=="OK" else "—"))
            tcp_rtts=[r["rtt_ms"] for r in ds.values() if r.get("status")=="OK" and r.get("rtt_ms") is not None]
            if tcp_rtts:
                quality.append("TCP RTT "+number(statistics.mean(tcp_rtts),2)+" "+localize("мс","ms"))
        else:
            if any(r.get("udp_lost_percent") is not None for r in ds.values() if r["status"]=="OK"):
                quality.append(localize("Потери ","Loss ")+ratio_pair(up,down,"udp_lost_percent",2,"%"))
            if any(r.get("udp_jitter_ms") is not None for r in ds.values() if r["status"]=="OK"):
                quality.append(localize("Джиттер ","Jitter ")+ratio_pair(up,down,"udp_jitter_ms",2)+" "+localize("мс","ms"))
        detail="\n".join(quality) or "—"
        if kind=="bidir" and up["status"]!="OK":
            detail=(detail,PALETTE.get(up["status"],"90"))
        t.row([label,u,d,detail])
    if t:t.finish()
    if not check:
        short_note(localize("↕ дуплекс · ↑↓ раздельно · — нет данных",
                            "↕ duplex · ↑↓ separate · — no data"),"90")
    if has_ping:
        short_note(localize("ICMP: RTT / потери",
                            "ICMP: RTT / loss"),"90")
    if geo_used:
        sources=sorted({e[k] for e in endpoints for k in ("geo_source","asn_source") if e.get(k)})
        short_note(localize("Город узла — каталог; геолокация IP/ASN — ","Node city = catalog; IP geolocation/ASN = ")+", ".join(sources)+localize(". Не подтверждает физический PoP.", ". Not proof of physical PoP."),"90")

class CompactProgress:
    def __init__(self,total):
        self.total=total
        self.live=LIVE
        self.active=False
        self.started=time.monotonic()
        self.tick=0
    def clear(self):
        if self.active:
            print("\r"+" "*WIDTH+"\r",end="",flush=True)
            self.active=False
    def draw(self,text):
        if not self.live:
            return
        self.clear()
        text=wrap_cell(terminal_text(text),WIDTH)[0]
        print("\r"+paint(text,"1;36"),end="",flush=True)
        self.active=True
    def update(self,task,index,status,data=None):
        if not self.live:
            return
        fraction=(index-1)/max(1,self.total)
        spin="⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"[self.tick%10]
        self.tick+=1
        fill=int(fraction*10)
        bar="━"*fill+"─"*(10-fill)
        prefix=f"{spin} {bar} {index}/{self.total} · {int(fraction*100)}% · "
        text=prefix+tr(status)+" · "+compact_city(tr(task["city"]),14)+f" IPv{task['ip_family']} "+task_label(task)
        if data:
            mode=task["mode"]
            for direction,arrow in (("upload","↑"),("download","↓")):
                if mode in (direction,"bidir"):
                    key="sum_bidir_reverse" if mode=="bidir" and direction=="download" else "sum"
                    measured=speed(data.get(key))
                    if measured is not None:
                        text+=f" {arrow}{number(measured,1)}"
        if index>1:
            eta=(time.monotonic()-self.started)/(index-1)*(self.total-index+1)
            text+=f" · ~{duration(eta)}"
        self.draw(text)
    def done(self,row,index):
        self.clear()
    def finish(self):
        self.clear()

def compact_settings(a,servers,planned):
    region=tr(servers[0][1]) if len(servers)==1 else f"{len(servers)} "+localize("узлов","nodes")
    profile=tr("Доступность" if a.precheck else PROFILES[a.profile])
    text=f"{region} · {family_label(a.family)} · {profile}"
    if a.port!=3333:
        text+=f" · :{a.port}"
    if a.mode and not a.precheck:
        text+=" · "+tr({"upload":"Отдача","download":"Приём","bidir":"Дуплекс"}[a.mode])
    if not a.precheck:
        text+=f" · {a.time} "+localize("с","s")+f"/P{a.parallel} · {len(planned)} "+localize("зам.","tests")+f" · ~{duration(sum(task_seconds(t,a) for t in planned))}"
        if any(t["protocol"]=="UDP" for t in planned):
            text+=" · UDP "+a.udp_rate
        if a.zero_copy:
            text+=" · Z"
        if a.omit:
            text+=f" · omit {a.omit}s"
    short_note(text,"1;36")

def compact_summary(rows,elapsed,a):
    counts=Counter(r["status"] for r in rows)
    good=[r for r in rows if r["status"]=="OK"]
    parts=[("✓" if rows and len(good)==len(rows) else "—" if not rows else "✕")+f" {len(good)}/{len(rows)}",duration(elapsed)]
    if not a.precheck:
        total=sum((r.get("upload_bytes") or 0)+(r.get("download_bytes") or 0) for r in good)
        if total:
            parts.append(human_bytes(total))
    retries=sum(max(0,r.get("attempts",0)-1) for r in rows)
    if retries:
        parts.append(localize("повторы ","retries ")+str(retries))
    parts.extend(status_cell(k)[0]+": "+str(v) for k,v in counts.items() if k!="OK")
    short_note(" · ".join(parts),"1;32" if len(good)==len(rows) else "1;33")
    if any((r.get(d+"_retransmits") or 0)>0 for r in good for d in ("upload","download")):
        short_note(localize("TCP-повторы: счётчик отправителя.",
                            "TCP retransmits are sender counters, not packet-loss %. Compare with P1."),"90")
    if len(good)!=len(rows):
        short_note(localize("Причины и полные метрики: --verbose или --out КАТАЛОГ.","Details and raw metrics: --verbose or --out DIR."),"90")

def summarize(rows, endpoints, elapsed, a):
    section("ИТОГОВАЯ СВОДКА")
    counts = Counter(r["status"] for r in rows)
    key_value_table([("Всего замеров",(str(len(rows)),"1;36")),("Успешно",(str(counts["OK"]),"1;32")),
                     ("Заняты после повторов",(str(counts["BUSY"]),"33" if counts["BUSY"] else "90"))]+
                    [(ST.get(k,k),(str(v),PALETTE.get(k,"33"))) for k,v in counts.items() if k not in ("OK","BUSY")])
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
        short_note("TCP-повторы: счётчик отправителя.","33")
    if any(r["status"]!="OK" for r in rows):
        short_note("Неуспешные замеры исключены из статистики. См. статусы и журналы.","33")
    print()

def key_value_table(items):
    t = Table(["Параметр","Значение"],[27,min(78,max(20,WIDTH-30))],[14,12],compact=True)
    t.start()
    for key,value in items:
        t.row([tr(key),(tr(value[0]),value[1]) if isinstance(value,tuple) else tr(value)])
    t.finish()

def title_banner():
    title = f"┃  MTS iPerf  v{VERSION}" if LANGUAGE=="en" else f"┃  МТС iPerf  v{VERSION}"
    for chunk in wrap_cell(title,WIDTH):
        print(paint(chunk,"1;36"),flush=True)

def settings_table(a,servers,count):
    items = [
        ("Регионы", f"{len(servers)} из {len(SERVERS)}" if len(servers)>3 else ", ".join(s[1] for s in servers)),
        ("IP / порт", ("IPv"+str(a.family) if a.family else "IPv4 + IPv6")+f" / {a.port}"),
        ("Режим",("Доступность" if a.precheck else PROFILES[a.profile] + (" / "+LABEL[a.mode] if a.mode else ""),"1;"+("32" if a.precheck else PROFILE_COLORS[a.profile]))),
        ("Количество замеров",str(count))]
    if not a.precheck:
        items += [("TCP",f"{a.time} с / P{a.parallel}"+(" / zero-copy" if a.zero_copy else "")+(f" / разогрев {a.omit} с" if a.omit else "")),
                  ("UDP",a.udp_rate+" максимум" if a.udp or a.profile in ("full","max") else "Нет"),
                  ("Чистое время",duration(sum(task_seconds(t,a) for t in plan_tasks(servers,a)))),
                  ("Повторы BUSY",str(a.retries))]
    items.append(("ICMP","Нет" if a.no_ping else "После измерений"))
    key_value_table(items)


def enrich_rows(rows,endpoints):
    lookup={endpoint_key(e):e for e in endpoints}
    for r in rows:
        e=lookup.get(endpoint_key(r),{})
        for k in ("icmp_rtt_ms","icmp_loss_percent","geo_country","geo_city","geo_asn","geo_org","geo_source","asn_source"):
            if k in e:
                r[k]=e[k]

def build_share_markdown(rows, endpoints, elapsed, a):
    now_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    profile_label = tr("Доступность" if a.precheck else PROFILES[a.profile])
    lines = [f"### MTS iPerf v{VERSION} — `{profile_label}` ({now_utc})", ""]
    headers = (
        ["Город", "IP", "Тест", "↑ Мбит/с", "↓ Мбит/с", "RTT, мс", "Статус"]
        if LANGUAGE == "ru" else
        ["City", "IP", "Test", "↑ Mbps", "↓ Mbps", "RTT ms", "Status"]
    )
    lines.append("| " + " | ".join(headers) + " |")
    lines.append("| --- | --- | --- | ---: | ---: | ---: | --- |")
    for r in rows:
        ok = r.get("status") == "OK"
        up = number(r.get("upload_mbps"), 1) if ok and r.get("upload_mbps") is not None else "—"
        down = number(r.get("download_mbps"), 1) if ok and r.get("download_mbps") is not None else "—"
        rtt_val = r.get("rtt_ms") if r.get("rtt_ms") is not None else r.get("icmp_rtt_ms")
        rtt = number(rtt_val, 2) if rtt_val is not None else "—"
        st = tr(ST.get(r.get("status"), r.get("status", "—")))
        city = tr(r.get("city", "—")).replace("|", "/")
        lines.append(f"| {city} | IPv{r.get('ip_family', '?')} | {task_label(r)} | {up} | {down} | {rtt} | {st} |")
    good = sum(1 for r in rows if r.get("status") == "OK")
    lines.append("")
    lines.append(f"> {good}/{len(rows)} OK · {duration(elapsed)} · `P{a.parallel}` / `{a.time}s`")
    lines.append("")
    return "\n".join(lines)

def bench_run_name(servers, a):
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S")
    reg = servers[0][0] if len(servers) == 1 else f"{len(servers)}nodes"
    prof = "precheck" if a.precheck else a.profile
    fam = f"ipv{a.family}" if a.family else "dual"
    tail = f"p{a.parallel}-{a.time}s" if not a.precheck else "port"
    return f"iperf-mts-{stamp}-{reg}-{prof}-{fam}-{tail}"

def save(out, rows, endpoints, elapsed, a):
    if not out:
        return
    csv_tmp=out/".summary.csv.tmp"
    json_tmp=out/".summary.json.tmp"
    md_tmp=out/".share.md.tmp"
    try:
        with csv_tmp.open("w",encoding="utf-8",newline="") as f:
            writer=csv.DictWriter(f,fieldnames=FIELDS,extrasaction="ignore")
            writer.writeheader()
            writer.writerows(rows)
        payload={
            "schema_version":2,
            "tool":{"name":"MTS iPerf","version":VERSION},
            "generated_at_utc":datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "version":VERSION,
            "elapsed_seconds":elapsed,
            "parameters":vars(a),
            "endpoints":endpoints,
            "results":rows,
        }
        json_tmp.write_text(json.dumps(payload,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        md_tmp.write_text(build_share_markdown(rows,endpoints,elapsed,a),encoding="utf-8")
        os.replace(csv_tmp,out/"summary.csv")
        os.replace(json_tmp,out/"summary.json")
        os.replace(md_tmp,out/"share.md")
    finally:
        for path in (csv_tmp,json_tmp,md_tmp):
            try:
                path.unlink()
            except FileNotFoundError:
                pass


def main(argv):
    global COLOR, WIDTH, LIVE, LANGUAGE
    started = time.monotonic()
    a = parse_args(argv)
    term_locale = (os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "C").lower()
    LANGUAGE = ("ru" if term_locale.startswith("ru") else "en") if a.lang=="auto" else a.lang
    WIDTH = min(160,max(25,shutil.get_terminal_size((80,24)).columns-1))
    COLOR = not a.no_color and (a.color=="always" or (a.color=="auto" and sys.stdout.isatty() and "NO_COLOR" not in os.environ and os.environ.get("TERM")!="dumb"))
    net=None
    if (not argv or a.interactive) and not a.non_interactive and sys.stdout.isatty():
        try:
            tty = open("/dev/tty","r",encoding="utf-8")
        except OSError:
            tty = None
        if tty:
            try:
                with tty:
                    while True:
                        net=route_info()
                        selected = interactive_menu(tty,net,client_available=bool(shutil.which("iperf3")))
                        if selected:
                            selected.no_color = a.no_color
                            selected.color = a.color
                            selected.no_live = a.no_live
                            selected.share = a.share
                            for name in ("lang","verbose","geo_online","geo_city_db","geo_asn_db","source_ipv4","source_ipv6"):
                                setattr(selected,name,getattr(a,name))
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
    if a.family is None:
        net=net if net is not None else route_info()
        a.family=auto_family(net)
    try:
        servers = select_servers(a)
    except ValueError as e:
        print(f"Ошибка: {e}",file=sys.stderr)
        return 2
    if not a.precheck and not shutil.which("iperf3"):
        print("Ошибка: iPerf3 не установлен. Debian/Ubuntu: apt install -y iperf3",file=sys.stderr)
        return 2
    out = None
    if a.out and not a.no_save:
        root = Path(a.out).expanduser()
        run_slug = bench_run_name(servers, a)
        try:
            root.mkdir(parents=True,exist_ok=True)
            candidate = root / run_slug
            if candidate.exists():
                candidate = root / f"{run_slug}-{os.getpid()}"
            candidate.mkdir(mode=0o700)
            out = candidate
        except OSError as e:
            short_note(localize(f"Не удалось создать {root}: {e} (результаты только на экране).",
                                f"Could not create {root}: {e} (screen output only)."),"33")
            out = None
    if a.family in (0,6) and not a.source_ipv6 and net is None:
        net=route_info()
    planned = plan_tasks(servers,a)
    title_banner()
    if a.verbose:
        settings_table(a,servers,len(planned))
    else:
        compact_settings(a,servers,planned)
    for family in (4,6):
        source=getattr(a,f"source_ipv{family}",None)
        if source: short_note(localize("Исходный адрес","Source address")+f" IPv{family}: "+source,"36")
    if net is not None and a.verbose:
        short_note("Выбранные семейства: "+family_label(a.family)+" · по локальной маршрутизации (или вручную).","36")
    streaming = False
    if not a.precheck:
        if a.verbose:
            try:
                ver = output_of(["iperf3","--version"],3).stdout.splitlines()[0]
            except (OSError,IndexError,subprocess.TimeoutExpired):
                ver = "iPerf3"
        if LIVE:
            try:
                streaming = "--json-stream" in output_of(["iperf3","--help"],3).stdout
            except (OSError,subprocess.TimeoutExpired):
                pass
        if a.verbose:
            short_note(f"{ver} · {platform.system()} {platform.machine()} · CPU: {os.cpu_count() or '—'}")
        short_note(localize("TCP без ограничения · тест расходует трафик.","TCP uncapped · tests use network data."),"33")
    rows, endpoints, cache = [], [], {}
    if a.verbose:
        section("ИЗМЕРЕНИЯ" if not a.precheck else "ПРОВЕРКА ПОРТА")
    if not a.precheck and a.verbose:
        short_note("↕ одновременно · ↑ отдача · ↓ приём · P — число TCP-потоков")
        if streaming:
            short_note("Во время теста — текущая скорость интервала; в итоговой строке — скорость получателя.","90")
    progress = Progress(len(planned)) if a.verbose else CompactProgress(len(planned))
    geo=GeoLookup(a)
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
        if task["ip_family"]==6 and addr and not a.source_ipv6:
            if "source_selected" not in endpoint:
                endpoint["source_selected"]=True
                alternate=choose_ipv6_source(addr,a.port,net)
                if alternate:
                    endpoint["source_bind"]=alternate
                    endpoint["source_selection"]="alternate_target_verified"
            if endpoint.get("source_bind"):
                task["source_bind"]=endpoint["source_bind"]
        if not addr:
            return {**task,"status":endpoint["dns_status"],"attempts":0,"error":"Нет DNS-адреса данного семейства"}
        return test_task(task,a,attempt,out,
            on_interval=(lambda data:progress.update(task,len(rows)+1,"Замер",data)) if streaming and progress.live else None)
    try:
        run_queue(planned,a,runner,rows,on_result=lambda rs:save(out,rs,endpoints,time.monotonic()-started,a),progress=progress)
        if a.verbose:
            section("СЕТЕВАЯ ДОСТУПНОСТЬ")
            scan = Table(["Город","IP","Адрес / DNS","RTT, мс","Потери"],[24,4,39,9,9],[13,4,13,7,7],right=(3,4))
            scan.start()
        for i,endpoint in enumerate(endpoints,1):
            addr = endpoint["addresses"][0] if endpoint["addresses"] else None
            family = endpoint["ip_family"]
            if not a.verbose:
                progress.draw(localize("Диагностика IP","IP diagnostics")+f" {i}/{len(endpoints)} · "+tr(endpoint["city"])+f" IPv{family}")
            source=getattr(a,f"source_ipv{family}",None) or endpoint.get("source_bind")
            if source: endpoint["source_bind"]=source
            rtt,loss = (ping(addr,family,source) if source else ping(addr,family)) if addr and not a.no_ping else (None,None)
            endpoint.update(icmp_rtt_ms=rtt,icmp_loss_percent=loss)
            endpoint.update(geo.get(addr))
            if a.verbose:
                address_cell = ((addr+("\n"+geo_label(endpoint) if geo_label(endpoint) else "")),"32") if addr else (endpoint["hostname"]+"\n"+status_cell(endpoint["dns_status"])[0],"33")
                rtt_cell = metric_cell(rtt,2) if rtt is not None else (("Нет отв.","33") if loss==100 else ("—","90"))
                loss_cell = (number(loss,1)+"%","32" if loss==0 else "33") if loss is not None else ("—","90")
                scan.row([endpoint["city"],f"IPv{family}",address_cell,rtt_cell,loss_cell])
        progress.clear()
        if a.verbose:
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
        enrich_rows(rows,endpoints)
        if a.verbose:
            summarize(rows,endpoints,time.monotonic()-started,a)
        else:
            compact_report(rows,endpoints,a)
            compact_summary(rows,time.monotonic()-started,a)
        save(out,rows,endpoints,time.monotonic()-started,a)
        return 130
    except OSError as e:
        print(f"Ошибка ввода-вывода: {e}",file=sys.stderr)
        return 2
    elapsed = time.monotonic()-started
    enrich_rows(rows,endpoints)
    if a.verbose:
        summarize(rows,endpoints,elapsed,a)
    else:
        compact_report(rows,endpoints,a)
        compact_summary(rows,elapsed,a)
    save(out,rows,endpoints,elapsed,a)
    if a.share:
        print("\n"+build_share_markdown(rows,endpoints,elapsed,a),end="")
    if out:
        share_path = out / "share.md"
        base_dir = str(Path(a.out).expanduser()).rstrip("/") or "."
        card_lines = [
            paint(pad(localize("Каталог","Folder"),12),"90") + paint(str(out),"36"),
            paint(pad("Markdown",12),"90") + paint(str(share_path),"32"),
            paint(pad(localize("Копия","Copy"),12),"90") + f"cat {share_path}",
            paint(pad(localize("Сравнить","Compare"),12),"90") + f"python3 vps/compare.py {base_dir}/ --type iperf",
        ]
        print()
        title = "◈ " + localize("СОХРАНЕНО В BENCH · ПОДЕЛИТЬСЯ И СРАВНИТЬ","SAVED TO BENCH · SHARE & COMPARE")
        for card_line in render_card(title, card_lines, WIDTH):
            print(card_line, flush=True)
    return 0 if rows and all(r["status"]=="OK" for r in rows) else 1

if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        print("\nОтменено.",file=sys.stderr)
        sys.exit(130)
    except BrokenPipeError:
        # Prevent further network activity if the output consumer closes its pipe.
        sys.exit(141)
PYTHON

