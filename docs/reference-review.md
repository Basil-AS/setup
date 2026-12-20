# Обзор референсов

Изучены исходники публичных проектов на зафиксированных ревизиях. Реализация написана самостоятельно; не переносит исходный код, ключи приложений, cookies, учётные данные или внешние исполняемые файлы.

| Проект | Ревизия | Использованные идеи и ограничения |
|---|---|---|
| [vernette/ipregion](https://github.com/vernette/ipregion) | `2d8f0471525b` | Наблюдения платформ/GeoIP/CDN, независимые группы. |
| [Davoyan/ipregion](https://github.com/Davoyan/ipregion) | `e2c6c83bdc90` | YouTube отдельно от Google, Bing, Prime Video, Deezer и дополнительные геобазы. |
| [remnawave/geocheck](https://github.com/remnawave/geocheck) | `581444c009cb` | Провайдеры по явному адресу, IPv6 через IPv4 только для явного target, репутация/DNS и классификация API. |
| [1-stream/RegionRestrictionCheck](https://github.com/1-stream/RegionRestrictionCheck) | `ef841d0a2910` | Gemini RPC, ABEMA/DAZN/TVB/Fubo и другие региональные методы; география стриминга. |
| [xykt/RegionRestrictionCheck](https://github.com/xykt/RegionRestrictionCheck) | `37792f7bf738` | Gemini Alpha-3, iQIYI, Discovery+, SonyLIV и региональные каталоги. |
| [lmc999/RegionRestrictionCheck](https://github.com/lmc999/RegionRestrictionCheck) | `b6d4a6f9a87f` | Rakuten TV, Fubo, SkyShowtime, Hotstar, HBO GO Asia, дополнительные страны. |
| [Peters-Pans/streamprobe](https://github.com/Peters-Pans/streamprobe) | `ea79a0531ce8` | Охват 9+ регионов, Netflix/Prime/Spotify; не переносить дефолт US при отсутствии маркера. |
| [xykt/IPQuality](https://github.com/xykt/IPQuality) | `a859d1aceac4` | Раздельные IP-репутация, ASN и регион, DNSBL и причины ошибок; не переносить агрегированные оценки без методики. |
| [xykt/NetQuality](https://github.com/xykt/NetQuality) | `1bcf87dbc8ae` | BGP, трассировка и RTT; не скачивать исполняемые бенчмарки и не принимать условия автоматически. |
| [Genuifx/NetPulse](https://github.com/Genuifx/NetPulse) | `da780b9cb17d` | TCP-задержки, скорости и DNS; HTTP 200 не трактовать как разблокировку. |
| [Link2theWorld/ipmint](https://github.com/Link2theWorld/ipmint) | `110898de8f3c` | IP/ASN, RDAP/PeeringDB и сервисные эвристики; Cloudflare trace отделён от страны сервиса. |

## Контракт проверок

Каждый сервис из каталога имеет отдельную попытку определения региона по его собственному ответу. Для специализированных эндпоинтов используется свой JSON/HTML/header-парсер; для остальных — строгие поля client/request/visitor/session и явные IP-заголовки, без догадки по языку, спискам стран, домену или доступности. Из одного HTTP-ответа формируются независимые наблюдения региона и достижимости. Если регион не сообщён, сохраняется null. При нескольких противоречивых маркерах не выбирается победитель.

Cloudflare trace на домене сервиса — геолокация клиента, наблюдаемая edge-провайдером; она отображается отдельно. Не следует путать её с расположением CDN-узла, регионом аккаунта, каталогом фильмов или доступом к модели. GeoIP по явно заданному IP также не подменяет регион сервиса.

Методы, требующие авторизованного аккаунта, сторонних ключей, повторного использования токенов, эмуляции регистрации устройства, создания профиля, лицензионных согласий, загрузки чужого контента или подложного IP, осознанно не включены. В частности, отсутствие такого метода для Disney+ или другого сервиса не свидетельствует о блокировке. Сервисы могут менять или удалять внутренние endpoints.

## Проверки

Офлайн-фикстуры проверяют синтетические маркеры и конфликты; локальный TLS-тест проверяет настоящий IPv4/IPv6 HTTP-транспорт. GitHub Actions выполняет живой smoke всех публичных методов и публикует только агрегированные счётчики — без IP, сырых тел или приватных сведений. Результат runner не характеризует пользовательское подключение.

## Дополнительные референсы (0.8)

| Источник | Использовано |
|---|---|
| [IP.Check.Place](https://IP.Check.Place) | Независимые признаки VPN, прокси, Tor, хостинга и злоупотреблений; явное различие DNSBL-ответа и ошибки резолвера. Реализация самостоятельная, без переноса чужого кода и прокси-эндпоинтов. |
| [bench.sh](https://bench.sh) | Параметры CPU/cache, использование RAM/swap/диска, международные узлы. |
| [speedtest.artydev.ru](https://speedtest.artydev.ru) | Идея отдельного теста российских провайдеров, без автоматического скачивания клиента и согласия с условиями. |
| [jomertix/server-scripts](https://github.com/jomertix/server-scripts/blob/master/speedtest/countries/speedtest_ru.sh) | Дополнительные публичные идентификаторы российских узлов; действительность проверяется фактическим результатом CLI. |
| [checker_inst.sh](https://bench.openode.xyz/checker_inst.sh) | Исходник не удалось получить. Доступность Instagram не считается проверкой воспроизведения музыки. |
| Google Accounts, Gemini RPC/HTML, YouTube JSON/HTML, Search, Terms | Существующие независимые методы сохранены. Google Maps API требует ключ и потенциально платный запрос, поэтому автоматически не вызывается. |

Speedtest добавлен как явный режим, а не замена MTS iPerf или штатного ограниченного Cloudflare-теста.
