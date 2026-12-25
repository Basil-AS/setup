# setup

[![Unified terminal tools](https://github.com/Basil-AS/setup/actions/workflows/terminal-ui.yml/badge.svg)](https://github.com/Basil-AS/setup/actions/workflows/terminal-ui.yml)
[![VPS audit](https://github.com/Basil-AS/setup/actions/workflows/vps-audit.yml/badge.svg)](https://github.com/Basil-AS/setup/actions/workflows/vps-audit.yml)
[![Release](https://img.shields.io/github/v/release/Basil-AS/setup?display_name=tag&sort=semver)](https://github.com/Basil-AS/setup/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platforms-Linux%20%7C%20macOS%20%7C%20Windows%20(Python)-informational)](#быстрая-установка-зависимостей)

Автономные однофайловые инструменты диагностики Linux VPS, качества IP-адресов, регионов сервисов и пропускной способности сети. Не устанавливают пакеты автоматически и не изменяют системную конфигурацию.

## Возможности

| Инструмент | Версия | Назначение | Ключевые функции |
|---|---|---|---|
| **[VPS Audit](vps/README.md)** (`vps/vps-audit.sh`) | `1.1.0` | Комплексная диагностика VPS, VPN, AI и регионов сервисов | Система, CPU/AES/ChaCha, `fio`, ядро VPN, IPv4/IPv6, **быстрые режимы `--ipregion` и `--ai` (55+ AI Web/IDE/API)**, минималистичный карточный UI 2026 (`╭─ ◈ ... ─╮`), 15 баз GeoIP + MaxMind, CDN PoP, репутация IP, `--flags`, `--mask-ip`, JSON-экспорт |
| **[MTS iPerf](docs/iperf-mts.md)** (`iperf-mts.sh`) | `2.7.0` | Тест скорости и качества канала до 15 узлов МТС | TCP/UDP, дуплекс и раздельные направления, IPv4/IPv6, автовыбор маршрута, повтор при `BUSY`, ICMP RTT/потери, JSON/CSV |
| **[VPS Compare](vps/README.md#сравнение-отчётов)** (`vps/compare.py`) | `1.0.0` | Сравнение JSON-отчётов VPS Audit | Построчное сравнение CPU, криптографии, диска 4K и IPv4/IPv6 download/upload без искусственного общего балла |

## Быстрый запуск

### VPS Audit — полный мастер, IPRegion или AI Audit

Интерактивный мастер (читает ответы через `/dev/tty`, работает из `curl | bash`):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash
```

Быстрая проверка всех 55+ AI (Web, IDE, Creative и API) + Gemini и GeoIP (`--ai`), либо полный дашборд регионов (`--ipregion`):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ai --mask-ip
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ipregion --mask-ip
```

### MTS iPerf — тест скорости до узлов МТС

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash
```

Быстрый неинтерактивный тест Москвы:

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash -s -- --quick --server msk
```

> **Рекомендация по безопасности:** вместо `curl | bash` скачайте релизный артефакт из [GitHub Releases](https://github.com/Basil-AS/setup/releases), проверьте контрольную сумму `sha256sum -c SHA256SUMS.txt` и запустите локально.

## Пример вывода (`--ipregion --mask-ip`)

```text
┃  VPS Audit · IPRegion  v1.1.0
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

╭─ ◈ БАЗЫ GEOIP И СЕТЕВЫЕ РЕЕСТРЫ · 🇩🇪 DE 15/15 · Berlin ────────────────────────────╮
│ ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│ ✓ Все базы GeoIP согласны                                                          │
│ Реестры сетей:                                                                     │
│ RIPEstat         🇩🇪 DE                                                             │
│ RDAP             🇩🇪 DE                                                             │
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
| Интерактивное меню не открывается при `curl \| bash` | Запускайте в интерактивном SSH/TTY-сеансе (для `ssh` с командой добавьте `-t`). Для автоматизации без TTY используйте `--quick`, `--ipregion` или `--non-interactive`. |
| Некорректное отображение рамок или флагов (`--emoji`) | Убедитесь, что локаль терминала использует UTF-8 (`LC_ALL=C.UTF-8`), а шрифт терминала поддерживает символы Unicode Box Drawing и emoji. Без `--emoji` используются чистые ASCII/ISO-коды. |
| В `vps-audit.sh` часть сервисов показывает `?` или `защита` | Сервис вернул антибот-страницу, таймаут или не содержит собственного маркера региона; инструмент не подставляет GeoIP вместо ответа сервиса. Подробности доступны с `--verbose` и `--json`. |
| В `iperf-mts.sh` узел отвечает `BUSY` | Публичный узел МТС занят другим клиентом; скрипт автоматически переставляет задачу в конец очереди и повторяет попытку (настраивается `--retries` и `--retry-delay`). |

## Документация и политика

- [Документация VPS Audit](vps/README.md)
- [Документация MTS iPerf](docs/iperf-mts.md)
- [Контракт терминального UI](docs/terminal-ui.md)
- [Обзор референсов и методика проверок](docs/reference-review.md)
- [Журнал изменений](CHANGELOG.md)
- [Политика безопасности](SECURITY.md)
- [Лицензия MIT](LICENSE)
