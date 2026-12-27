#!/usr/bin/env python3
"""Compare local VPS Audit or MTS iPerf JSON reports without fabricating a global score."""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import statistics
import sys
import unicodedata
from pathlib import Path

VERSION = "1.2.0"

VPS_FIELDS = (
    ("CPU single", "sysbench_1", "events/s", True),
    ("AES-128-GCM", "aes-128-gcm", "MB/s", True),
    ("AES-256-GCM", "aes-256-gcm", "MB/s", True),
    ("ChaCha20-Poly1305", "chacha20-poly1305", "MB/s", True),
    ("IPv4 download", "download_4", "Mbps", True),
    ("IPv4 upload", "upload_4", "Mbps", True),
    ("IPv6 download", "download_6", "Mbps", True),
    ("IPv6 upload", "upload_6", "Mbps", True),
)

IPERF_FIELDS = (
    ("TCP Upload (max)", "tcp_upload_max", "Mbps", True),
    ("TCP Download (max)", "tcp_download_max", "Mbps", True),
    ("TCP Bidir ↑ (max)", "tcp_bidir_up_max", "Mbps", True),
    ("TCP Bidir ↓ (max)", "tcp_bidir_down_max", "Mbps", True),
    ("TCP RTT (median)", "tcp_rtt_median", "ms", False),
    ("ICMP RTT (median)", "icmp_rtt_median", "ms", False),
    ("UDP Jitter (median)", "udp_jitter_median", "ms", False),
    ("UDP Loss (mean)", "udp_loss_mean", "%", False),
    ("Successful tests", "ok_count", "ok", True),
)


def _extract_iperf_metrics(data: dict) -> dict:
    rows = data.get("results")
    if not isinstance(rows, list):
        raise TypeError("iperf summary results must be a list")
    ok_rows = [r for r in rows if isinstance(r, dict) and r.get("status") == "OK"]
    tcp_up = [float(r["upload_mbps"]) for r in ok_rows if r.get("protocol") == "TCP" and r.get("mode") == "upload" and r.get("upload_mbps") is not None]
    tcp_down = [float(r["download_mbps"]) for r in ok_rows if r.get("protocol") == "TCP" and r.get("mode") == "download" and r.get("download_mbps") is not None]
    bidir_up = [float(r["upload_mbps"]) for r in ok_rows if r.get("protocol") == "TCP" and r.get("mode") == "bidir" and r.get("upload_mbps") is not None]
    bidir_down = [float(r["download_mbps"]) for r in ok_rows if r.get("protocol") == "TCP" and r.get("mode") == "bidir" and r.get("download_mbps") is not None]
    tcp_rtts = [float(r["rtt_ms"]) for r in ok_rows if r.get("mode") != "check" and r.get("rtt_ms") is not None]
    icmp_rtts = [float(r["icmp_rtt_ms"]) for r in ok_rows if r.get("icmp_rtt_ms") is not None]
    udp_jitters = [float(r["udp_jitter_ms"]) for r in ok_rows if r.get("protocol") == "UDP" and r.get("udp_jitter_ms") is not None]
    udp_losses = [float(r["udp_lost_percent"]) for r in ok_rows if r.get("protocol") == "UDP" and r.get("udp_lost_percent") is not None]
    return {
        "tcp_upload_max": max(tcp_up) if tcp_up else None,
        "tcp_download_max": max(tcp_down) if tcp_down else None,
        "tcp_bidir_up_max": max(bidir_up) if bidir_up else None,
        "tcp_bidir_down_max": max(bidir_down) if bidir_down else None,
        "tcp_rtt_median": statistics.median(tcp_rtts) if tcp_rtts else None,
        "icmp_rtt_median": statistics.median(icmp_rtts) if icmp_rtts else None,
        "udp_jitter_median": statistics.median(udp_jitters) if udp_jitters else None,
        "udp_loss_mean": statistics.mean(udp_losses) if udp_losses else None,
        "ok_count": float(len(ok_rows)) if rows else None,
    }


def load(path: Path) -> tuple[str, dict]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: unreadable JSON: {exc}") from exc
    if not isinstance(data, dict):
        raise TypeError(f"{path}: top-level JSON must be an object")
    if data.get("schema_version") in (1, 2) and isinstance(data.get("results"), dict):
        results = dict(data["results"])
        summary = data.get("summary")
        if isinstance(summary, dict) and isinstance(summary.get("service_regions_identified"), int):
            results["_service_regions"] = summary["service_regions_identified"]
        return "vps", results
    if isinstance(data.get("results"), list) and ("endpoints" in data or "parameters" in data):
        return "iperf", _extract_iperf_metrics(data)
    if data.get("schema_version") not in (1, 2):
        raise ValueError(f"{path}: unsupported schema_version")
    raise TypeError(f"{path}: results must be an object")


def discover_reports(paths: list[Path], kind_filter: str) -> list[Path]:
    found: list[Path] = []
    for p in paths:
        if p.is_dir():
            candidates = sorted(
                list(p.glob("vps-audit-*.json"))
                + list(p.glob("iperf-mts-*/summary.json"))
                + list(p.glob("mts-*/summary.json"))
                + [x for x in p.glob("*.json") if not x.name.startswith("vps-audit-")],
                key=lambda x: x.stat().st_mtime,
            )
            seen = set()
            for item in candidates:
                resolved = item.resolve()
                if resolved in seen:
                    continue
                seen.add(resolved)
                if kind_filter == "vps" and item.name == "summary.json":
                    continue
                if kind_filter == "iperf" and item.name.startswith("vps-audit-"):
                    continue
                found.append(item)
        else:
            found.append(p)
    return found


def report_label(path: Path) -> str:
    stem = path.parent.name if path.name == "summary.json" and path.parent.name else path.stem
    return re.sub(r"[\x00-\x1f\x7f]", "", stem)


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
    return sum(
        0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ("W", "F") else 1
        for c in value
    )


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
    widths = [28] + [22] * (n - 1)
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

    rule("╭", "┬", "╮")
    render([(h, "1;36") for h in headers])
    rule("├", "┼", "┤")
    for cells in rows:
        render(cells)
    rule("╰", "┴", "╯")


def format_markdown(title: str, headers: list[str], rows: list[list[tuple[str, str]]], note: str) -> str:
    lines = [f"### {title}", ""]
    lines.append("| " + " | ".join(headers) + " |")
    lines.append("| " + " | ".join(["---"] + ["---:"] * (len(headers) - 1)) + " |")
    for cells in rows:
        lines.append("| " + " | ".join(val.replace("|", "\\|") for val, _ in cells) + " |")
    lines.append("")
    lines.append(f"> {note}")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path, help="Local JSON reports or bench/ directory")
    parser.add_argument("--type", choices=("auto", "vps", "iperf"), default="auto", help="Filter report type when scanning a directory")
    parser.add_argument("--json", action="store_true", help="Machine-readable comparison output")
    parser.add_argument("--markdown", "--md", "--share", dest="markdown", action="store_true", help="Print copy-ready Markdown comparison table")
    parser.add_argument("--lang", choices=("ru", "en", "auto"), default="ru", help="Язык / language")
    parser.add_argument("--no-color", action="store_true", help="Disable ANSI styling")
    parser.add_argument("--color", choices=("auto", "always", "never"), default="auto")
    parser.add_argument("--version", action="version", version=VERSION)
    args = parser.parse_args()

    paths = discover_reports(args.reports, args.type)
    if len(paths) < 2:
        parser.error("at least two reports are required (pass 2+ JSON files or a bench/ folder with 2+ reports)")

    loaded: list[tuple[str, str, dict]] = []
    try:
        for path in paths:
            kind, results = load(path)
            loaded.append((kind, report_label(path), results))
    except (ValueError, TypeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    kinds = {k for k, _, _ in loaded}
    if len(kinds) > 1:
        if args.type == "auto":
            # Prefer VPS reports when scanning a mixed bench/ folder unless --type iperf was requested.
            chosen = "vps" if sum(k == "vps" for k, _, _ in loaded) >= 2 else "iperf"
            loaded = [item for item in loaded if item[0] == chosen]
        else:
            loaded = [item for item in loaded if item[0] == args.type]
        if len(loaded) < 2:
            print("ERROR: cannot mix VPS Audit and MTS iPerf reports; pass --type vps or --type iperf", file=sys.stderr)
            return 2

    report_kind = loaded[0][0]
    reports = [(name, res) for _, name, res in loaded]

    if report_kind == "vps":
        field_spec = VPS_FIELDS + (
            ("Disk 4K read", "_disk_read", "IOPS", True),
            ("Disk 4K write", "_disk_write", "IOPS", True),
            ("Service regions", "_service_regions", "ok", True),
        )
    else:
        field_spec = IPERF_FIELDS

    values: list[dict] = []
    for label, key, unit, higher_is_better in field_spec:
        scores = [
            iops(result, key.removeprefix("_disk_")) if key.startswith("_disk_") else metric(result, key)
            for _, result in reports
        ]
        if all(value is None for value in scores):
            continue
        non_null = [x for x in scores if x is not None]
        target = max(non_null) if higher_is_better else min(non_null)
        winners = [
            i for i, value in enumerate(scores)
            if value is not None and len(non_null) > 1 and value == target
        ]
        values.append({"metric": label, "unit": unit, "values": scores, "best_indices": winners})

    if args.json:
        print(json.dumps({
            "schema_version": 1,
            "tool_type": report_kind,
            "description": "Metric-by-metric comparison; no overall score",
            "servers": [name for name, _ in reports],
            "metrics": values,
        }, indent=2, ensure_ascii=False))
        return 0

    locale = (os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "C").lower()
    ru = args.lang == "ru" or (args.lang == "auto" and locale.startswith("ru"))
    colors = not args.no_color and (
        args.color == "always"
        or (args.color == "auto" and sys.stdout.isatty() and "NO_COLOR" not in os.environ and os.environ.get("TERM") != "dumb")
    )
    width = min(116, max(25, shutil.get_terminal_size((80, 24)).columns - 1))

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
        "Service regions": "Регионы сервисов",
        "TCP Upload (max)": "TCP Отдача (макс.)",
        "TCP Download (max)": "TCP Приём (макс.)",
        "TCP Bidir ↑ (max)": "TCP Дуплекс ↑",
        "TCP Bidir ↓ (max)": "TCP Дуплекс ↓",
        "TCP RTT (median)": "TCP RTT (медиана)",
        "ICMP RTT (median)": "ICMP RTT (медиана)",
        "UDP Jitter (median)": "UDP Джиттер",
        "UDP Loss (mean)": "UDP Потери",
        "Successful tests": "Успешных замеров",
    }
    units = {"events/s": "событ./с", "MB/s": "МБ/с", "Mbps": "Мбит/с", "ms": "мс", "ok": "шт."} if ru else {}
    rows = []
    for row in values:
        label = translated.get(row["metric"], row["metric"]) if ru else row["metric"]
        cells = [(label, "")]
        for i, value in enumerate(row["values"]):
            if value is None:
                cells.append(("—", "33"))
            else:
                unit_str = units.get(row["unit"], row["unit"])
                digits = 0 if row["unit"] in ("IOPS", "ok") else 1
                value_text = f"{value:,.{digits}f}" + (f" {unit_str}" if unit_str else "")
                if i in row["best_indices"]:
                    cells.append(("✓ " + value_text, "32"))
                else:
                    cells.append((value_text, ""))
        rows.append(cells)

    tool_title = ("VPS Audit" if report_kind == "vps" else "MTS iPerf") + " · " + ("Сравнение" if ru else "Compare")
    headers = ["Параметр" if ru else "Parameter"] + [name for name, _ in reports]
    note = (
        "✓ Лучшее измеренное значение в строке. — Нет данных. Общего балла нет."
        if ru else
        "✓ Best measured value in the row. — Missing data. No overall score."
    )

    if args.markdown:
        print(format_markdown(tool_title, headers, rows, note))
        return 0

    for part in wrap("┃  " + tool_title, width):
        print(paint(part, "1;36"))
    print()
    print(paint("◈ " + ("СРАВНЕНИЕ ЗАМЕРОВ" if ru else "MEASUREMENTS COMPARISON"), "1;36"))
    print_table(headers, rows, width, paint)
    for part in wrap(note, width - 2):
        print("  " + paint(part, "90"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
