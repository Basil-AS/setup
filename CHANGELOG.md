# Журнал изменений (CHANGELOG)

Все значимые изменения проекта фиксируются в этом файле в формате [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [1.2.0] — 2026-12-27

### Единый каталог результатов `./bench`, шаринг и сравнение
- **Автосохранение в `./bench` по умолчанию** для обоих скриптов с датой и параметрами в имени:
  - `vps/vps-audit.sh` (`v1.2.0`): сохраняет `bench/vps-audit-YYYYMMDD-HHMMSS-<profile>-<ip>[-masked].json` и компактный `*.md` для копирования/публикации (`--out DIR` / `--bench-dir DIR`, `--no-save`, `--share`).
  - `iperf-mts.sh` (`v2.8.0`): сохраняет `bench/iperf-mts-YYYYMMDD-HHMMSS-<region>-<profile>-<ip>-p<N>-<T>s/` (`summary.json`, `summary.csv`, `share.md` и сырые журналы; `--out DIR` / `--bench-dir DIR`, `--no-save`, `--share`).
- **Обновлённый UX/UI 2026 в обоих мастерах**:
  - В `vps-audit.sh` на шаге `05 / ГОТОВО К ЗАПУСКУ` добавлена строка статуса сохранения и мгновенный переключатель `Сохранять в ./bench`.
  - В `iperf-mts.sh` шаг `05 / ГОТОВО К ЗАПУСКУ` и финальная сводка переведены на единую скруглённую карточку 2026 (`╭─ ◈ ... ─╮`).
  - В конце работы оба скрипта показывают карточку `◈ СОХРАНЕНО В BENCH · ПОДЕЛИТЬСЯ И СРАВНИТЬ` с готовыми командами `cat ...` и `python3 vps/compare.py bench/`.
- **Умное сравнение (`vps/compare.py` `v1.2.0`)**:
  - Поддержка передачи папки (`python3 vps/compare.py bench/`) с автообнаружением отчётов.
  - Поддержка сравнения как отчётов **VPS Audit** (включая счётчик регионов сервисов), так и отчётов **MTS iPerf3** (`--type iperf`: TCP upload/download/bidir, TCP/ICMP RTT, UDP jitter/loss).
  - Флаг `--markdown` / `--md` / `--share` для мгновенного экспорта Markdown-таблицы сравнения.
- **Качество и безопасность**:
  - Устранены все оставшиеся `info`/`style`-замечания `shellcheck` в `vps/vps-audit.sh` (0 замечаний на всех уровнях) и все замечания `ruff` / `ty` в `vps/compare.py`.
  - Усилены все GitHub Actions workflow (`terminal-ui.yml`, `vps-audit.yml`, `release.yml`): все внешние actions привязаны к полным commit SHA, добавлены явные минимальные `permissions:` и `persist-credentials: false` (**0 high/medium/low** в `zizmor --offline` и **0 ошибок** в `actionlint`).

## [1.1.0] — 2026-12-25

### VPS Audit (`vps/vps-audit.sh` v1.1.0)

#### Добавлено
- **Полный аудит всех AI (`--ai` / `--ai-only` и 6-й режим `VI ✦✦✦✦ AI Audit` в мастере)**:
  - **26 AI Web, IDE и Creative платформ** на уровне `popular`: ChatGPT, Claude, Sora, Grok, Copilot, Perplexity, DeepSeek, Le Chat (Mistral), Cursor, Windsurf, Midjourney, ElevenLabs, Suno, Runway, Manus, v0, Lovable, Character.AI, Hugging Face, Poe, Meta AI, Qwen, Kimi, GLM, MiniMax, Doubao.
  - **30 AI API провайдеров** (включая `Gemini API`): OpenAI, Anthropic, Grok, OpenRouter, Groq, Together, Fireworks, Cohere, Cerebras, Replicate, DeepSeek, Mistral, Perplexity, Hugging Face, ElevenLabs, NVIDIA NIM, SambaNova, GitHub Copilot, Cursor, Qwen/CN, Kimi/CN, GLM/CN, MiniMax/CN, Doubao, SiliconFlow.
  - **4 новых нативных маркера страны AI**: Microsoft Copilot (`regionCode` из `/c/api/user`), Cursor (`logoCountry` cookie), ElevenLabs (`geo_country` cookie) и Midjourney (`initialGeo.country`).
- **Минималистичный UI 2026**: раздельные карточки `◈ AI · WEB, IDE И КРЕАТИВ` и `◈ AI · API ПРОВАЙДЕРЫ` со счётчиками `ok/total` в заголовке, лаконичные ячейки (`✓ 401`, `✓ 200`, `○ 🇳🇱 NL`, `⚡ WAF`) без визуального шума и с автоматической двухколоночной сеткой.

#### Исправлено
- Детекция AWS WAF (`x-amzn-waf-action: challenge`/`captcha`) для точного определения `⚡ WAF` вместо ложного `HTTP 202` (DeepSeek Web, ESPN).
- Классификация `HTTP 400` с `missing required Authorization header` на `GitHub Copilot API` как `auth_required` (`✓ 400`).
- Fallback-извлечение страны из ARIN `RDAP` `entities[].vcardArray` при отсутствии корневого поля `country`.
- Исправлена редирект-петля `VK` (`m.vk.com`), удалены мёртвые домены (`crackle`, `hboasia`, `showmax`) и дубль `qwen_web`.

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
