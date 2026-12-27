# setup

[![Unified terminal tools](https://github.com/Basil-AS/setup/actions/workflows/terminal-ui.yml/badge.svg)](https://github.com/Basil-AS/setup/actions/workflows/terminal-ui.yml)
[![VPS audit](https://github.com/Basil-AS/setup/actions/workflows/vps-audit.yml/badge.svg)](https://github.com/Basil-AS/setup/actions/workflows/vps-audit.yml)
[![Release](https://img.shields.io/github/v/release/Basil-AS/setup?display_name=tag&sort=semver)](https://github.com/Basil-AS/setup/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platforms-Linux%20%7C%20macOS%20%7C%20Windows%20(Python)-informational)](#быстрая-установка-зависимостей)

Автономные однофайловые инструменты диагностики Linux VPS, всех AI-сервисов, регионов платформ и скорости сети. Не устанавливают пакеты автоматически, не меняют системную конфигурацию и по умолчанию складывают отчёты в единую папку `./bench`.

## Быстрый запуск

### MTS iPerf3 — тест скорости до 15 узлов МТС

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash
```

### VPS Audit — диагностика VPS, IPRegion и всех 55+ AI

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash
```

### Быстрые пресеты без меню

```bash
# Мгновенный аудит всех 55+ AI (Web, IDE, Creative, API) + Gemini и GeoIP (IP скрыт)
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ai --mask-ip --share

# Полный дашборд геолокации платформ, AI, GeoIP и CDN (IP скрыт)
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ipregion --mask-ip

# Быстрый замер MTS iPerf3 до Москвы с готовой Markdown-карточкой
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash -s -- --quick --server msk --share
```

> **Проверка целостности:** для офлайн- или продакшн-запуска скачайте артефакты из [GitHub Releases](https://github.com/Basil-AS/setup/releases) и сверьте `sha256sum -c SHA256SUMS.txt`.

## Результаты (`./bench`), шаринг и сравнение

Оба скрипта по умолчанию сохраняют результаты в одну папку `./bench` с датой и параметрами запуска (отключить сохранение можно флагом `--no-save`, сменить папку — `--out DIR`):

```text
bench/
├── vps-audit-20261227-120000-ai-dual-masked.json          # полный JSON-отчёт VPS Audit
├── vps-audit-20261227-120000-ai-dual-masked.md            # компактный Markdown (поделиться)
└── iperf-mts-20261227-120500-msk-standard-ipv4-p4-10s/    # папка замера MTS iPerf3
    ├── summary.json                                       # структурированный JSON
    ├── summary.csv                                        # таблица CSV
    └── share.md                                           # компактный Markdown (поделиться)
```

Удобные команды после замера:

```bash
# Вывести готовый Markdown-отчёт для копирования в Telegram / GitHub / форум
cat bench/vps-audit-*.md
cat bench/iperf-mts-*/share.md

# Сравнить все VPS Audit отчёты из ./bench (в терминале или как Markdown-таблицу)
python3 vps/compare.py bench/
python3 vps/compare.py bench/ --markdown

# Сравнить замеры MTS iPerf3 из ./bench
python3 vps/compare.py bench/ --type iperf
python3 vps/compare.py bench/ --type iperf --markdown
```

## Возможности

| Инструмент | Версия | Назначение | Ключевые функции |
|---|---|---|---|
| **[VPS Audit](vps/README.md)** (`vps/vps-audit.sh`) | `1.2.0` | Комплексная диагностика VPS, VPN, AI и регионов сервисов | Интерактивный мастер (стрелки, цифры, `b` назад, `q` выход), система/CPU/AES/ChaCha/`fio`/VPN, **быстрые режимы `--ipregion` и `--ai` (55+ AI Web/IDE/API)**, 15 баз GeoIP + MaxMind, CDN PoP, репутация IP, `--flags`, `--mask-ip`, автосохранение JSON + Markdown в `./bench`, `--share` |
| **[MTS iPerf3](docs/iperf-mts.md)** (`iperf-mts.sh`) | `2.8.0` | Тест скорости и качества канала до 15 узлов МТС | Интерактивный мастер в едином стиле 2026, TCP/UDP, дуплекс и раздельные направления, IPv4/IPv6, автовыбор маршрута, повтор при `BUSY`, ICMP RTT/потери, автосохранение JSON/CSV/Markdown в `./bench`, `--share` |
| **[VPS Compare](vps/README.md#сравнение-отчётов)** (`vps/compare.py`) | `1.2.0` | Сравнение отчётов VPS Audit и MTS iPerf3 | Автосканирование папки `bench/`, построчное сравнение CPU/крипто/диска/скорости/регионов или TCP/UDP/RTT из `iperf-mts`, экспорт `--markdown` и `--json` без искусственного общего балла |

## Пример вывода (`--ipregion --mask-ip`)

```text
┃  VPS Audit · IPRegion  v1.2.0
┃
┃  IPv4  203.0.*.*  AS64496 Example Hosting  реестр 🇩🇪 DE
┃    выход: Cloudflare · IPinfo · ifconfig.co · ipify
┃
┃   DE   🇩🇪 Германия · Berlin  консенсус сервисов и GeoIP
┃  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━──────  регионов: 26 · HTTP/API: 28 · GeoIP: 15/15

╭─ ◈ GOOGLE, GEMINI И YOUTUBE ───────────────────────────────────────────────────────╮
│ Сервис                IPv4                 Сервис                IPv4              │
│ Google Accounts       🇩🇪 DE                Gemini API            ✓ ключ 403        │
│ Google Terms          🇩🇪 DE                Google AI Studio      ✓ HTTP 200        │
│ Google Search         🇩🇪 DE · Berlin       NotebookLM            ✓ HTTP 200        │
│ Google Play           🇩🇪 DE                YouTube (JSON)        🇩🇪 DE             │
│ Google Maps           ✓ HTTP 200           YouTube (HTML)        🇩🇪 DE             │
│ Gemini RPC (K4WWud)   🇩🇪 DE · Berlin       YouTube Premium       🇩🇪 DE             │
│ Gemini HTML (Alpha-3) 🇩🇪 DE (DEU)          YouTube No Ads (RU)   ✓                 │
╰────────────────────────────────────────────────────────────────────────────────────╯

╭─ ◈ СОХРАНЕНО В BENCH · ПОДЕЛИТЬСЯ И СРАВНИТЬ ──────────────────────────────────────╮
│ JSON-отчёт           bench/vps-audit-20261227-120000-ipregion-ipv4-masked.json     │
│ Markdown (шаринг)    bench/vps-audit-20261227-120000-ipregion-ipv4-masked.md       │
│ Скопировать          cat bench/vps-audit-20261227-120000-ipregion-ipv4-masked.md   │
│ Сравнить отчёты      python3 vps/compare.py bench/                                 │
╰────────────────────────────────────────────────────────────────────────────────────╯
```

## Быстрая установка зависимостей

Базовый минимум для обоих скриптов — `bash`, `python3` и `curl`. Дополнительные утилиты (`iperf3`, `fio`, `sysbench`, `openssl`, `iputils-ping`, `mmdb-bin`) используются только в соответствующих режимах.

| ОС / Дистрибутив | Команда установки |
|---|---|
| **Debian / Ubuntu** | `sudo apt-get update && sudo apt-get install -y bash python3 curl openssl iproute2 iputils-ping iperf3 fio sysbench` |
| **Alpine Linux** | `apk add --no-cache bash python3 curl openssl iproute2 iputils iperf3 fio` |
| **RHEL / AlmaLinux / Rocky** | `sudo dnf install -y bash python3 curl openssl iproute iputils iperf3 fio` |
| **Arch Linux** | `sudo pacman -S --needed bash python curl openssl iproute2 iputils iperf3 fio sysbench` |
| **macOS (Homebrew)** | `brew install bash python3 curl iperf3 fio` |

## Устранение типовых проблем

| Проблема | Причина и решение |
|---|---|
| `Python 3 is not installed` | Установите `python3` (см. таблицу выше). Внешние pip-пакеты не требуются — используется только стандартная библиотека Python 3. |
| Интерактивное меню не открывается при `curl \| bash` | Запускайте в интерактивном SSH/TTY-сеансе (для `ssh` с командой добавьте `-t`). Для автоматизации без TTY используйте `--quick`, `--ipregion`, `--ai` или `--non-interactive`. |
| Не нужно сохранять файлы в `./bench` | Передайте `--no-save` (или переключите пункт «Сохранять в `./bench`» на финальном экране мастера). |
| Некорректное отображение рамок или флагов | Убедитесь, что локаль терминала использует UTF-8 (`LC_ALL=C.UTF-8`). Для чистого ASCII/ISO-вывода передайте `--no-flags`. |
| В `vps-audit.sh` часть сервисов показывает `?` или `⚡ WAF` | Сервис вернул антибот-страницу, таймаут или не содержит собственного маркера региона; инструмент не подставляет GeoIP вместо ответа сервиса. Подробности доступны в JSON-отчёте и с `--verbose`. |
| В `iperf-mts.sh` узел отвечает `BUSY` | Публичный узел МТС занят другим клиентом; скрипт автоматически переставляет задачу в конец очереди и повторяет попытку (`--retries`, `--retry-delay`). |

## Документация и политика

- [Документация VPS Audit](vps/README.md)
- [Документация MTS iPerf3](docs/iperf-mts.md)
- [Контракт терминального UI](docs/terminal-ui.md)
- [Обзор референсов и методика проверок](docs/reference-review.md)
- [Журнал изменений](CHANGELOG.md)
- [Политика безопасности](SECURITY.md)
- [Лицензия MIT](LICENSE)
