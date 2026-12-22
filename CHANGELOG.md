# Журнал изменений (CHANGELOG)

Все значимые изменения проекта фиксируются в этом файле в формате [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [1.0.1] — 2026-12-22

### VPS Audit (`vps/vps-audit.sh` v1.0.1)

#### Исправлено
- **Запуск после интерактивного мастера (`/dev/tty`)**: устранён `FileNotFoundError` при старте диагностики после шага `05 / ГОТОВО К ЗАПУСКУ` (сброс состояния буфера таблицы в родительском шелле после рендера карточки параметров и защитная проверка существования временного файла в `ui_close`).
- **Динамическая ширина колонок без слипания**: все табличные карточки (`Google/Gemini/YouTube`, `AI`, `Стриминг`, `Региональные сервисы`, `GeoIP`, `CDN`, `Расхождения и замечания`) переведены на динамический расчёт ширины колонок с гарантированным межколоночным интервалом и безопасной обрезкой ANSI/флагов; колонки `IPv4` и `IPv6` больше не склеиваются при длинных значениях (город, `[edge] · ✓ ключ 401`, `✕ регион`).
- **Единое карточное оформление секций `01–09`**: добавлен единый маркер `◈` во все карточки, секции `02` (включая `fio`), `03` (`VPN, ядро и криптография`), `06` (`DNS`, скорость, контрольные точки) и `09` (`Сводка и рекомендации`) полностью оформлены в скруглённые карточки; устранён дублирующий текстовый заголовок перед блоком `┃` секции `07`.
- **Выравнивание подписей и русская грамматика**: сокращены длинные русские подписи (`<= 24` симв.) для ровной двухколоночной сетки, исправлено согласование рода/числа статусов (`Маршрутизация IPv4: ✓ включена`, `Пространства имён: ○ доступны`, `Право NET_ADMIN: ✓ включено`) и склонение счётчиков (`1 сервис` / `2–4 сервиса` / `5+ сервисов`).

#### Улучшено
- **Google Search и Google Maps без API-ключа**: обновлена проверка `Google Search` (`homepage_footer` с десктопным User-Agent, `SOCS=CAI`, парсингом `role="contentinfo"`, классов `O3yKUb`/`uU7dJb` и `utm_source=google-XX`/`ZZ`) и добавлено определение страны `Google Maps` из встроенного `window.APP_OPTIONS` (с дедупликацией HTTP-запроса и детекцией `Global` / `ZZ`).

## [1.0.0] — 2026-12-21

### VPS Audit (`vps/vps-audit.sh` v1.0.0)

#### Добавлено
- **Собственный терминальный интерфейс VPS Audit 2026**: скруглённые карточки с геометрическими маркерами (`╭─ ◈ Заголовок ─╮` / `╰───╯`), левые акцентные полосы (`┃`), индикатор консенсуса и прогресс-бары (`━━━───`), Braille-спиннер, флаги стран (`🇩🇪 DE`) **включены по умолчанию** (`--no-flags` для отключения), 100% динамическое отображение всех сервисов каталога без потерь.
- **Исправление интерактивного мастера `/dev/tty`**: устранено дублирование строк при переключении стрелками (`\r` вместо `\n` после подъёма курсора) и реализована чистая перерисовка шага `05 / ГОТОВО К ЗАПУСКУ` на месте.
- **Быстрый режим IPRegion (`--ipregion` / `--regions-only`)**: моментальная диагностика всех 7 методов Google/Gemini/YouTube, AI Web/API, платформ, GeoIP, сетевых реестров, репутации и CDN; добавлен как 5-й режим (`V ◈◈◈◈ IPRegion`) в мастер.
- **Новые опции CLI**: `--flags` / `--no-flags`, `--mask-ip`, `--google-maps-key` (и `GOOGLE_MAPS_API_KEY`), `--group`/`-g`, `--service`/`-s`, `--list-services`, `--geoip-breakdown`, `--no-attention`, `--youtube-lang`, `--timeout`/`-t`.
- **Расширенные и исправленные проверки локаций (HTTP, HTML, JSON, заголовки)**:
  - **Все 7 независимых методов Google**: Google Accounts (`accounts_region`), Google Gemini RPC (`K4WWud` — страна + город), Google Gemini HTML (ISO Alpha-3 с сохранением `raw_marker`), YouTube JSON (`sw.js_data`) + YouTube HTML (`INNERTUBE_CONTEXT_GL`), Google Search (`From your internet address` + DOM-проверка в `--browser`), Google Terms (`Country version:`), Google Maps (HTTP/HTML + опциональный официальный Geolocation API с обратным геокодированием и редактированием ключа).
  - **Disney+** (`physical-location` header + Bamgrid GraphQL `countryCode` и `inSupportedLocation`), **ChatGPT** (`html_ssr_country` + bootstrap), **Instagram** (`PolarisSiteData`), **Apple TV** (`geo` cookie), **Grok** (`x-country-code`), **Discovery+** (`X-Disco-*`), **Catchplay+** (`400` location), **Facebook** (`Sec-Fetch-Mode: navigate`), **Google News** (`gl=` redirect).
  - **YouTube Premium** — InnerTube Browse (`premiumPurchaseButtonRenderer`) и **YouTube No Ads** (`SLOT_TYPE_PLAYER_BYTES` с cookie jar).
  - **Spotify Signup** — проверка `is_country_launched` и статуса `320`/`120`.
  - **Google** — cookie `SOCS=CAI`, детекция `ZZ` (`Unknown Region`), проверка капчи Google Search (`/sorry/`, `enablejs`).
  - **Gemini Web & API** — сверка определённого региона Google с официальными списками доступности.
  - **AI API и Reddit** — точное разделение `region_rejected` (например, Anthropic `Request not allowed`) и `ip_blocked` (например, Reddit `Blocked by network security`); исправлена проверка Perplexity API (`POST /chat/completions`).
  - **Bilibili** — глобальный маппинг китайских названий стран и телефонных кодов ITU.
  - **CDN** — Cloudflare Speed Meta (`edge_country` + `iata`), YouTube CDN и Netflix Fast (`edge_country`, `iata`, `node`) без смешения с регионом пользователя.
  - **GeoIP и Реестры** — 15 баз + живой MaxMind GeoIP2 Demo (`geoip.maxmind.com`), RIPEstat RIR (`stat.ripe.net`), исправления заголовков `ipapi.co`, `ip-api.com`, `ipregistry.co` и парсинга `ipapi.is` (`The Netherlands -> NL`).
  - **Репутация IP** — поддержка `trust_score` (snake_case) и `trustScore` (camelCase) в Net.Coffee.
  - **Дедупликация HTTP-запросов** — потокобезопасное кэширование идентичных запросов в рамках одного прогона.

#### Изменено
- `vps/compare.py`: добавлено сравнение скорости отдачи (`IPv4 upload`, `IPv6 upload`) и обновлён заголовок в стиле 2026 года.
- Устранены все предупреждения `shellcheck` (`--severity=warning`).

### MTS iPerf (`iperf-mts.sh` v2.7.0)

#### Изменено
- Обновлён единый рендерер `common/terminal_ui.py` (поддержка ANSI/флагов/эмодзи, карточки, прогресс-бары).
- Обновлены баннер (`┃ МТС iPerf v2.7.0`) и индикатор живого прогресса (Braille-спиннер + полоса `━━━───`).

### Инфраструктура и CI/CD
- Добавлены `LICENSE` (MIT), `SECURITY.md`, шаблоны Issues и Pull Requests на русском языке.
- В GitHub Actions добавлен линтинг `shellcheck` и кроссплатформенная матрица тестов (`ubuntu-latest`, `macos-latest`, `windows-latest`).
- Добавлен автоматический релизный workflow `.github/workflows/release.yml` с генерацией `SHA256SUMS.txt` и SBOM (SPDX 2.3).
