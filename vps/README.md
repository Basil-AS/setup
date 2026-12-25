# VPS Audit — диагностика VPS, VPN и регионов сервисов

**Версия 1.1.0.** Однофайловый инструмент диагностики Linux VPS: система, виртуализация, возможности ядра для VPN, CPU/шифрование, диск 4K, IPv4/IPv6, **быстрые режимы IPRegion (`--ipregion`) и AI Audit (`--ai` — 55+ AI Web/IDE/API)**, 15 баз GeoIP + MaxMind, репутация IP, CDN PoP и регионы сервисов.

Интерфейс на русском языке по умолчанию (`--lang=en` / `--lang=auto`), с современным минималистичным карточным оформлением 2026 года (`╭─ ◈ Заголовок ─╮`, парные колонки на широких экранах, левая акцентная полоса `┃`, индикаторы прогресса `━━━───`, флаги стран по умолчанию, `--no-flags` и `--mask-ip`).

## Быстрый запуск

Интерактивный мастер (работает через `/dev/tty` даже при `curl | bash`):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash
```

Мгновенный аудит всех 55+ AI (Web, IDE, Creative и API) + Gemini и GeoIP (`--ai`) или полный дашборд **IPRegion** (`--ipregion`):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ai --mask-ip
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --ipregion --mask-ip
```

Полная диагностика сервера с экспортом JSON:

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --full --json=./vps-report.json
```

> **Безопаснее — скачать, проверить и запустить локально:**
> ```bash
> curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh -o /path/to/vps-audit.sh
> bash /path/to/vps-audit.sh --ipregion --mask-ip
> ```

## Режимы работы

| Уровень | Флаг | Нагрузка | Состав проверок |
|---|---|---|---|
| `I ■□□□` | `--quick` | Минимальная | Система, ядро VPN, IPv4/IPv6, базовый каталог сервисов |
| `II ■■□□` | `--standard` | Низкая | Система, ядро VPN, расширенный каталог платформ, AI API, GeoIP, CDN |
| `III ■■■□` | `--full` | Средняя | CPU (`sysbench`), AES/ChaCha (`openssl`), `fio` 128 MiB / 6 с, HTTP download 25 MB / upload 10 MiB, репутация |
| `IV ■■■■` | `--max` | Повышенная | Длительный CPU/крипто, `fio` 256 MiB / 10 с, download 100 MB / upload 20 MiB, полный каталог (`all`) |
| `V ◈◈◈◈` | `--ipregion` / `--regions-only` | Сетевая (быстрая) | Только регионы Google/Gemini/YouTube, AI-сервисы, платформы, 15 баз GeoIP + MaxMind, реестры, репутация и CDN |

## Параметры командной строки

| Параметр | Назначение |
|---|---|
| `--quick`, `--standard`, `--full`, `--max` | Выбор уровня полноты и нагрузки |
| `--ipregion`, `--regions-only` | Быстрый режим проверки регионов и сервисов без системных тестов |
| `--services=basic\|popular\|all\|none` | Охват каталога сервисов независимо от профиля нагрузки |
| `-g`, `--group=LIST` | Фильтр групп: `platforms,ai,availability,media,geoip,cdn,reputation` |
| `-s`, `--service=LIST` | Фильтр конкретных сервисов (например, `google,youtube,netflix,disney`) |
| `--list-services` | Вывести список доступных групп и сервисов |
| `--flags` / `--no-flags` (`--emoji` / `--no-emoji`) | Флаги стран (`🇩🇪 DE`) включены по умолчанию; `--no-flags` отключает их |
| `--mask-ip` | Маскировать IP-адреса в терминальном выводе (`203.0.*.*`, `2001:db8:1::*`) |
| `--geoip-breakdown` | Показать полную разбивку по всем 15 базам GeoIP и городам |
| `--no-attention` | Скрыть карточку «Расхождения и замечания» |
| `--youtube-lang=CODE` | Язык для проверки YouTube No Ads (`ru`, `en`, ...) |
| `--google-maps-key=KEY` (или `GOOGLE_MAPS_API_KEY`) | Опциональный ключ для Google Maps Geolocation API + обратного геокодирования (ключ не сохраняется в вывод/JSON) |
| `-t`, `--timeout=SEC` | Индивидуальный HTTP-таймаут на запрос (по умолчанию 8 с) |
| `--ipv4`, `--ipv6` | Ограничить проверки одним семейством IP |
| `--interface=IFACE_OR_IP` | Явный исходящий интерфейс или локальный IP |
| `--proxy=socks5h://HOST:PORT` | Неавторизованный SOCKS5-прокси (семейство выхода помечается как неподтверждённое `*`) |
| `--iperf=HOST:PORT` | В режиме `--full`/`--max`: тест TCP/UDP до указанного сервера `iperf3` |
| `--speedtest[=ru\|int]` | Явный тест через установленный Ookla Speedtest CLI |
| `--browser`, `--browser-dir=PATH` | Проверка в изолированном Chromium (Playwright) со скриншотами |
| `--json[=FILE]` | Строгий JSON v2 в stdout (`--json`) или в файл с правами `0600` без перезаписи |
| `--verbose` | Подробная диагностика, квадратные таблицы с HTTP-кодами, задержками и причинами |
| `--lang=ru\|en\|auto` | Язык интерфейса (по умолчанию `ru`) |
| `--color=auto\|always\|never`, `--no-color` | Управление ANSI-цветами |
| `--interactive`, `--non-interactive`, `--no-live`, `--version` | Управление мастером, живым прогрессом и версией |

## Методика определения локаций и сигналов

VPS Audit использует встроенный нативный HTTP-бэкенд на Python 3 + системный `libcurl` с потокобезопасной дедупликацией запросов. Внешние исполняемые скрипты не скачиваются.

- **Строгое разделение типов сигналов**: собственный регион сервиса (`service_region`), доступность (`availability`), геолокация на edge (`service_edge_geo`), витринный редирект (`storefront_region`), CDN PoP (`cdn`), базы GeoIP (`geoip`), реестр RIR (`registry`) и репутация IP (`ip_reputation`) хранятся независимо и никогда не подменяют друг друга.
- **Платформы и доступность**: Google (Accounts, Terms, Play, Search с `SOCS=CAI` и детекцией `ZZ`), YouTube (`sw_data`, HTML, YouTube Premium InnerTube Browse, YouTube No Ads), Disney+ (Bamgrid GraphQL `countryCode` и `inSupportedLocation`), Spotify (страна + Signup API), Netflix, Twitch, Reddit (`ip_blocked` на 403), TikTok, Apple, Steam, Microsoft, Bing, Ookla, JetBrains, PlayStation, Prime Video, Deezer, HBO Max, Bilibili (глобальный маппинг).
- **AI-сервисы**: Gemini Web/API (сверка с официальными списками доступности), ChatGPT, Claude, OpenAI API, Anthropic API (`Request not allowed` -> `region_rejected`), Grok, DeepSeek, Mistral, Perplexity API, Qwen, Kimi, GLM, MiniMax, Doubao, SiliconFlow.
- **GeoIP и Реестры**: 15 баз (`ipinfo.io`, Cloudflare, `ipregistry.co`, `ipapi.co`, `ifconfig.co`, `ip2location.io`, `country.is`, `geoapify.com`, `geojs.io`, `ipbase.com`, `ipquery.io`, `ipwho.is`, `ip-api.com`, `ipapi.is`, живой MaxMind GeoIP2 Demo) и RIR RIPEstat / RDAP.
- **CDN**: Cloudflare Speed Meta (`edge_country` + `iata`), YouTube CDN (`report_mapping`), Netflix Fast (`targets`) — без подстановки узла CDN в качестве страны пользователя.
- **Репутация IP**: Net.Coffee (`trust_score`), ipnet.coffee, IPQuery и независимые флаги (`hosting`, `vpn`, `proxy`, `tor`, `abuser`, `mobile`).

### Обозначения в отчёте

- `✓` — подтверждённый собственный маркер региона или доступность функции
- `✕` — явное региональное ограничение (`region_rejected`)
- `⊘` — блокировка по IP или антибот-защита (`ip_blocked`)
- `○` — наблюдение edge-узла (`[edge]`), витринного редиректа (`[shop]`) или доступного модуля
- `?` / `—` — достоверный результат отсутствует (подробная причина доступна в `--verbose` и `--json`)

## Сравнение отчётов

Скрипт `vps/compare.py` сравнивает два или более JSON-отчётов VPS Audit построчно без искусственного общего рейтинга (CPU, AES-128/256-GCM, ChaCha20-Poly1305, диск 4K read/write, IPv4/IPv6 download и upload):

```bash
python3 vps/compare.py ./server-a.json ./server-b.json
python3 vps/compare.py --json ./server-a.json ./server-b.json
```

## Разработка и тестирование

```bash
python3 common/embed_terminal_ui.py --check
python3 vps/src/embed_probes.py --check
shellcheck --severity=warning vps/vps-audit.sh vps/tests/test-vps-audit.sh
python3 -m unittest discover -s vps/tests -p 'test_*.py' -v
bash vps/tests/test-vps-audit.sh
python3 vps/tests/test-tty.py
```

Подробности методики — в [docs/reference-review.md](../docs/reference-review.md) и [docs/terminal-ui.md](../docs/terminal-ui.md).
