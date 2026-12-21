# Обзор референсов и методика проверок

Изучены исходники открытых проектов на зафиксированных ревизиях. Все проверки в `vps/src/service_probes.py` реализованы самостоятельно на нативном Python 3 + системный `libcurl`, без скачивания сторонних бинарников и без смешения типов сигналов.

| Проект | Ревизия | Использованные идеи и ограничения |
|---|---|---|
| [vernette/ipregion](https://github.com/vernette/ipregion) | `2d8f0471525b` | 2026 карточная визуализация, консенсус-вердикт, Disney+ Bamgrid GraphQL, YouTube Premium InnerTube Browse, YouTube No Ads, Spotify Signup, Google Search, Gemini Web/API списки, MaxMind GeoIP2 Demo, Cloudflare/Netflix CDN PoP, RIPEstat RIR, Bilibili глобальный маппинг, разделение `region_rejected` и `ip_blocked`. |
| [Davoyan/ipregion](https://github.com/Davoyan/ipregion) | `e2c6c83bdc90` | Разделение YouTube и Google, Bing, Prime Video, Deezer и дополнительные геобазы. |
| [remnawave/geocheck](https://github.com/remnawave/geocheck) | `581444c009cb` | GeoIP по явному адресу, опрос IPv6 через IPv4 только по явному target-IP, репутация и классификация AI API. |
| [1-stream/RegionRestrictionCheck](https://github.com/1-stream/RegionRestrictionCheck) | `ef841d0a2910` | Gemini RPC, ABEMA/DAZN/TVB/Fubo и региональные стриминговые методы. |
| [xykt/RegionRestrictionCheck](https://github.com/xykt/RegionRestrictionCheck) | `37792f7bf738` | Gemini Alpha-3, iQIYI, Discovery+, SonyLIV и региональные каталоги. |
| [lmc999/RegionRestrictionCheck](https://github.com/lmc999/RegionRestrictionCheck) | `b6d4a6f9a87f` | Rakuten TV, Fubo, SkyShowtime, Hotstar, дополнительные региональные медиа. |
| [Peters-Pans/streamprobe](https://github.com/Peters-Pans/streamprobe) | `ea79a0531ce8` | Охват 9+ регионов, Netflix/Prime/Spotify; дефолт `US` при отсутствии маркера не используется. |
| [xykt/IPQuality](https://github.com/xykt/IPQuality) | `a859d1aceac4` | Раздельные IP-репутация, ASN, DNSBL и причины ошибок без выдуманного интегрального балла. |
| [xykt/NetQuality](https://github.com/xykt/NetQuality) | `1bcf87dbc8ae` | BGP, трассировка и RTT без скачивания исполняемых бенчмарков. |
| [Genuifx/NetPulse](https://github.com/Genuifx/NetPulse) | `da780b9cb17d` | TCP-задержки, скорости и DNS; HTTP 200 не трактуется как разблокировка. |
| [Link2theWorld/ipmint](https://github.com/Link2theWorld/ipmint) | `110898de8f3c` | IP/ASN, RDAP/PeeringDB; Cloudflare trace отделён от страны сервиса. |
| [IP.Check.Place](https://IP.Check.Place) | — | Независимые признаки VPN, прокси, Tor, хостинга и злоупотреблений; отличие ответа DNSBL от ошибки резолвера. |
| [bench.sh](https://bench.sh) | — | Параметры CPU/cache, RAM/swap/диска и сетевых узлов. |

## Контракт проверок (v1.0.0)

1. **Независимость сигналов**: собственный регион сервиса (`service_region`), доступность (`availability`), геолокация на edge (`service_edge_geo`), витринный редирект (`storefront_region`), CDN-узел (`cdn`), базы GeoIP (`geoip`), реестр RIR (`registry`) и репутация IP (`ip_reputation`) никогда не подменяют друг друга.
2. **Консервативная неопределённость**: если сервис не вернул достоверный маркер (или вернул противоречивые коды / `ZZ`), сохраняется `country: null`, а причина фиксируется в поле `error`.
3. **Точное разделение отказов**: явные геоблоки (`unsupported_country_region_territory`, `Request not allowed`, `is_country_launched: false`, `inSupportedLocation: false`) классифицируются как `region_rejected`; антибот-блокировки по IP (например, Reddit `403 Blocked by network security` или Google `/sorry/`) — как `ip_blocked` / `challenge`.
4. **Дедупликация и бережность**: одинаковые HTTP-запросы в рамках одного прогона кэшируются потокобезопасно; не используются пользовательские учётные данные, платные API-ключи и сторонние бинарные загрузчики.
5. **Проверки в CI**: офлайн-фикстуры покрывают парсеры и рендер на Linux/macOS/Windows; живой smoke (`vps/tests/live_smoke.py`) выводит в лог GitHub Actions только агрегированные счётчики без IP-адресов и тел ответов.
