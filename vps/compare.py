#!/usr/bin/env python3
"""Compare local VPS Audit JSON reports without fabricating a global score."""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path


FIELDS = (
    ("CPU single", "sysbench_1", "events/s"),
    ("AES-128-GCM", "aes-128-gcm", "MB/s"),
    ("AES-256-GCM", "aes-256-gcm", "MB/s"),
    ("ChaCha20-Poly1305", "chacha20-poly1305", "MB/s"),
    ("IPv4 download", "download_4", "Mbps"),
    ("IPv6 download", "download_6", "Mbps"),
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


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path, help="Local VPS Audit JSON reports")
    parser.add_argument("--json", action="store_true", help="Machine-readable comparison output")
    parser.add_argument("--lang", choices=("ru", "en"), default="ru", help="Terminal language")
    parser.add_argument("--no-color", action="store_true", help="Disable ANSI styling")
    args = parser.parse_args()
    if len(args.reports) < 2:
        parser.error("at least two reports are required")

    try:
        reports = [(re.sub(r"[\x00-\x1f\x7f]", "", path.stem)[:22], load(path)) for path in args.reports]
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

    ru = args.lang == "ru"
    colors = sys.stdout.isatty() and not args.no_color and "NO_COLOR" not in os.environ
    cyan, green, reset = ("\x1b[1;36m", "\x1b[1;32m", "\x1b[0m") if colors else ("", "", "")
    translated = {
        "CPU single": "CPU, одно ядро",
        "AES-128-GCM": "AES-128-GCM",
        "AES-256-GCM": "AES-256-GCM",
        "ChaCha20-Poly1305": "ChaCha20-Poly1305",
        "IPv4 download": "Загрузка IPv4",
        "IPv6 download": "Загрузка IPv6",
        "Disk 4K read": "Диск 4K, чтение",
        "Disk 4K write": "Диск 4K, запись",
    }
    name_width = 26
    col_width = 24
    print(f"{cyan}━━ VPS AUDIT ━━ " + ("СРАВНЕНИЕ VPS" if ru else "VPS COMPARISON") + f"{reset}")
    print("Сравниваем только измерения · нет данных ≠ ноль · общего балла нет." if ru
          else "Only measured values are ranked. Missing != zero. No global rating.")
    print("".ljust(name_width) + "".join(name[:col_width - 1].ljust(col_width) for name, _ in reports))
    print("─" * (name_width + col_width * len(reports)))
    for row in values:
        parts = []
        for i, value in enumerate(row["values"]):
            if value is None:
                cell = "нет данных" if ru else "n/a"
                parts.append(cell[:col_width - 1].ljust(col_width))
            else:
                cell = f"{value:,.1f} {row['unit']}"
                if i in row["best_indices"]:
                    cell += " ★"
                    cell = green + cell.ljust(col_width) + reset
                else:
                    cell = cell[:col_width - 1].ljust(col_width)
                parts.append(cell)
        label = translated.get(row["metric"], row["metric"]) if ru else row["metric"]
        print(label[:name_width - 1].ljust(name_width) + "".join(parts))
    print("\n★ Лучший измеренный результат в строке, не общая оценка качества." if ru
          else "\n★ Highest measured result in a row, not a quality verdict.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
