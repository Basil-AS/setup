#!/usr/bin/env python3
"""Compare local VPS Audit JSON reports without fabricating a global score."""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import shutil
import unicodedata
from pathlib import Path


FIELDS = (
    ("CPU single", "sysbench_1", "events/s"),
    ("AES-128-GCM", "aes-128-gcm", "MB/s"),
    ("AES-256-GCM", "aes-256-gcm", "MB/s"),
    ("ChaCha20-Poly1305", "chacha20-poly1305", "MB/s"),
    ("IPv4 download", "download_4", "Mbps"),
    ("IPv4 upload", "upload_4", "Mbps"),
    ("IPv6 download", "download_6", "Mbps"),
    ("IPv6 upload", "upload_6", "Mbps"),
)


def load(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: unreadable JSON: {exc}") from exc
    if data.get("schema_version") not in (1, 2):
        raise ValueError(f"{path}: unsupported schema_version")
    results = data.get("results")
    if not isinstance(results, dict):
        raise ValueError(f"{path}: results must be an object")
    return results


def number(value: object) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, (int, float)):
        return float(value)
    if not isinstance(value, str):
        return None
    if not re.fullmatch(r"\d+(?:\.\d+)?", value.strip()):
        return None
    return float(value)


def metric(results: dict, key: str) -> float | None:
    value = results.get(key)
    if isinstance(value, list):
        return None
    return number(value)


def iops(results: dict, mode: str) -> float | None:
    value = results.get("disk")
    if not isinstance(value, str):
        return None
    match = re.search(r"\b" + mode + r"\s+([0-9]+)\b", value)
    return float(match.group(1)) if match else None


def display_width(value: str) -> int:
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in value)


def wrap(value: str, width: int) -> list[str]:
    parts = [""]
    for c in value:
        if display_width(parts[-1] + c) > width and parts[-1]:
            parts.append(c)
        else:
            parts[-1] += c
    return parts


def print_table(headers, rows, width, paint):
    """Same frame, palette and narrow-terminal fallback as MTS iPerf."""
    n = len(headers)
    minimum = [14] + [10] * (n - 1)
    widths = [30] + [22] * (n - 1)
    separators = 3 * (n - 1) + 4
    if sum(minimum) + separators > width:
        for cells in rows:
            for header, (value, color) in zip(headers, cells):
                for part in wrap(header + ": " + value, width):
                    print(paint(part, color))
            print(paint("─" * width, "90"))
        return
    while sum(widths) + separators > width:
        i = max(range(n), key=lambda j: widths[j] - minimum[j])
        widths[i] -= 1
    widths[0] += width - sum(widths) - separators

    def rule(left, center, right):
        print(paint(left + center.join("─" * (w + 2) for w in widths) + right, "90"))

    def render(cells):
        chunks = [wrap(v, w) for (v, _), w in zip(cells, widths)]
        for idx in range(max(map(len, chunks))):
            fields = []
            for i, (parts, (_, color), w) in enumerate(zip(chunks, cells, widths)):
                value = parts[idx] if idx < len(parts) else ""
                padding = " " * max(0, w - display_width(value))
                fields.append(paint(padding + value if i else value + padding, color))
            print(paint("│ ", "90") + paint(" │ ", "90").join(fields) + paint(" │", "90"))

    rule("┌", "┬", "┐")
    render([(h, "1;36") for h in headers])
    rule("├", "┼", "┤")
    for cells in rows:
        render(cells)
    rule("└", "┴", "┘")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path, help="Local VPS Audit JSON reports")
    parser.add_argument("--json", action="store_true", help="Machine-readable comparison output")
    parser.add_argument("--lang", choices=("ru", "en", "auto"), default="ru", help="Язык / language")
    parser.add_argument("--no-color", action="store_true", help="Disable ANSI styling")
    parser.add_argument("--color", choices=("auto", "always", "never"), default="auto")
    args = parser.parse_args()
    if len(args.reports) < 2:
        parser.error("at least two reports are required")

    try:
        reports = [(re.sub(r"[\x00-\x1f\x7f]", "", path.stem), load(path)) for path in args.reports]
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    values: list[dict] = []
    for label, key, unit in FIELDS + (
        ("Disk 4K read", "_disk_read", "IOPS"),
        ("Disk 4K write", "_disk_write", "IOPS"),
    ):
        scores = [
            iops(result, key.removeprefix("_disk_")) if key.startswith("_disk_") else metric(result, key)
            for _, result in reports
        ]
        if all(value is None for value in scores):
            continue
        winners = [
            i for i, value in enumerate(scores)
            if value is not None and sum(x is not None for x in scores) > 1
            and value == max(x for x in scores if x is not None)
        ]
        values.append({"metric": label, "unit": unit, "values": scores, "best_indices": winners})

    if args.json:
        print(json.dumps({
            "schema_version": 1,
            "description": "Metric-by-metric comparison; no overall score",
            "servers": [name for name, _ in reports],
            "metrics": values,
        }, indent=2))
        return 0

    locale = (os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "C").lower()
    ru = args.lang == "ru" or (args.lang == "auto" and locale.startswith("ru"))
    colors = not args.no_color and (args.color == "always" or (args.color == "auto" and sys.stdout.isatty() and "NO_COLOR" not in os.environ and os.environ.get("TERM") != "dumb"))
    width = min(112, max(25, shutil.get_terminal_size((80, 24)).columns - 1))

    def paint(value, color):
        return f"\x1b[{color}m{value}\x1b[0m" if colors and color else value

    translated = {
        "CPU single": "CPU, одно ядро",
        "AES-128-GCM": "AES-128-GCM",
        "AES-256-GCM": "AES-256-GCM",
        "ChaCha20-Poly1305": "ChaCha20-Poly1305",
        "IPv4 download": "Загрузка IPv4",
        "IPv4 upload": "Отдача IPv4",
        "IPv6 download": "Загрузка IPv6",
        "IPv6 upload": "Отдача IPv6",
        "Disk 4K read": "Диск 4K, чтение",
        "Disk 4K write": "Диск 4K, запись",
    }
    for part in wrap("┃  VPS Audit · " + ("Сравнение" if ru else "Compare"), width):
        print(paint(part, "1;36"))
    print()
    print(paint("▌ " + ("ИЗМЕРЕНИЯ" if ru else "MEASUREMENTS"), "1;36"))
    print(paint("─" * width, "90"))
    rows = []
    units = {"events/s": "событ./с", "MB/s": "МБ/с", "Mbps": "Мбит/с"} if ru else {}
    for row in values:
        label = translated.get(row["metric"], row["metric"]) if ru else row["metric"]
        cells = [(label, "")]
        for i, value in enumerate(row["values"]):
            if value is None:
                cells.append(("—", "33"))
            else:
                value_text = f"{value:,.1f} {units.get(row['unit'], row['unit'])}"
                if i in row["best_indices"]:
                    cells.append(("✓ " + value_text, "32"))
                else:
                    cells.append((value_text, ""))
        rows.append(cells)
    print_table(["Параметр" if ru else "Parameter"] + [name for name, _ in reports], rows, width, paint)
    note = ("✓ Лучшее измеренное значение в строке. — Нет данных. Общего балла нет." if ru
            else "✓ Best measured value in the row. — Missing data. No overall score.")
    for part in wrap(note, width - 2):
        print("  " + paint(part, "90"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
