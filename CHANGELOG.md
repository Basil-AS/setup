# Журнал изменений (CHANGELOG)

Все значимые изменения проекта фиксируются в этом файле в формате [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [1.0.0] — 2026-12-21

### VPS Audit (`vps/vps-audit.sh` v1.0.0)

#### Добавлено
- **Терминальный интерфейс 2026 года**: скруглённые карточки (`╭─ Заголовок ─╮` / `╰───╯`), парные колонки (`Платформы` + `AI сервисы`) на терминалах от 76 столбцов, левые акцентные полосы (`┃`), индикатор консенсуса и прогресс-бары (`━━━───`), Braille-спиннер при выполнении проверок.
- **Быстрый режим IPRegion (`--ipregion` / `--regions-only`)**: моментальная диагностика регионов платформ, AI-сервисов, доступности, GeoIP, репутации и CDN без системных бенчмарков; добавлен как 5-й режим (`V ◈◈◈◈ IPRegion`) в интерактивный мастер `/dev/tty`.
- **Новые опции CLI**: `--emoji` (флаги стран и иконки секций), `--mask-ip` (маскировка IP в отчёте), `--group`/`-g`, `--service`/`-s`, `--list-services`, `--geoip-breakdown`, `--no-attention`, `--youtube-lang`, `--timeout`/`-t`.
- **Расширенные и исправленные проверки локаций**:
  - **Disney+** — GraphQL Bamgrid (`countryCode` и `inSupportedLocation`).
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
