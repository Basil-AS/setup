# Настройка Fedora Linux: DNF5, зеркала, автообновления и NTP

Универсальная инструкция для поддерживаемых выпусков Fedora Linux с DNF5, systemd и обычной RPM-системой (Server, Workstation и другие неатомарные редакции). Для Fedora Atomic Desktops, CoreOS и bootc применяется другая модель обновления.

Все команды выполняются в Bash с правами root. Перед изменениями следует сделать резервную копию конфигурации и обеспечить доступ к консоли. Не отключайте SELinux, проверку TLS или подписи пакетов ради ускорения загрузки.

## Быстрая установка

Для чистой поддерживаемой Fedora с DNF5 предусмотрен [install.sh](install.sh). Скачайте его из этого каталога, изучите содержимое и запустите в Bash:

~~~bash
bash -n install.sh
sudo bash install.sh
~~~

Скрипт запрашивает подтверждение, создаёт резервную копию конфигурации, устанавливает зависимости, тестирует зеркала, проверяет локальные Metalink и настраивает Chrony и ежедневные автообновления. SELinux, прошивки и перезагрузка не изменяются. Если обнаружена ранее установленная автоматизация зеркал, скрипт прекращает работу; используйте разделы ручного обслуживания. При ошибке проверьте вывод и резервную копию: автоматический откат всех выполненных действий не предусмотрен. Если таймер был остановлен, возобновите его только после проверки рабочей конфигурации.

Дальнейшие разделы описывают тот же процесс пошагово. Не запускайте одновременно скрипт установки и ручную настройку.

## 1. Принцип работы

- Официальный Fedora MirrorManager — источник списка зеркал и эталонных контрольных сумм repomd.xml.
- Глобальный поиск и дополнительные запросы для России, ближайших европейских стран и США.
- Постоянное исключение зеркал с зарегистрированной страной UA; дополнительные доменные исключения. Неизвестная страна допускается только для явно перечисленных официальных хостов.
- HTTPS, проверка SHA-256 текущей ревизии метаданных, предварительная загрузка и три последовательных измерения у финалистов.
- Пять быстрых зеркал на репозиторий и дополнительный резерв США, если доступен и не вошёл в пятёрку.
- Генерация локального Metalink без предыдущих ревизий метаданных. GPG-проверка RPM и штатные ключи Fedora сохраняются.
- Ежедневный повторный подбор перед установкой всех обновлений, включая безопасность. При ошибке выбора обновление прерывается.
- Chrony автоматически оценивает источники времени; пять российских NTP-серверов добавляются к штатному пулу без принудительного приоритета.

У Fedora нет отдельного репозитория обновлений безопасности: они входят в updates. Страна расположения зеркала не является гарантией безопасности. CDN может обслуживать запросы из другого региона. Фильтр применяется к зарегистрированным адресам зеркал, а не к физической географии маршрута, CDN или последующим перенаправлениям.

## 2. Предварительная проверка и резервная копия

~~~bash
sudo -i
bash
cat /etc/os-release
dnf5 --version
dnf5 repo info --enabled
timedatectl
systemctl list-timers --all
~~~

Проверьте наличие штатных репозиториев fedora, updates и, если включён, fedora-cisco-openh264. Сторонние репозитории не изменяются этой инструкцией; их нужно проверять отдельно.

~~~bash
dnf5 install -y dnf5-plugins dnf5-plugin-automatic python3 curl chrony
backup=$(mktemp -d /var/backups/fedora-setup.XXXXXXXX)
chmod 700 "$backup"
cp -a /etc/dnf /etc/yum.repos.d /etc/chrony.conf "$backup/"
for path in /etc/chrony.d /etc/systemd/system/dnf5-automatic.service.d /etc/systemd/system/dnf5-automatic.timer.d; do
    if [ -e "$path" ]; then cp -a "$path" "$backup/"; fi
done
printf 'Backup: %s\n' "$backup"
~~~

Сохраните путь к резервной копии локально. Если DNF уже заблокирован, сначала определите процесс (ps, pstree, systemctl status). Закройте интерфейс обновлений Cockpit, если он удерживает блокировку. Не используйте --skip-file-locks и не завершайте активную RPM-транзакцию.

## 3. Ускорение DNF5

~~~bash
dnf5 config-manager setopt \
    max_parallel_downloads=10 \
    max_downloads_per_mirror=5 \
    fastestmirror=False \
    timeout=15 \
    minrate=50k \
    retries=3 \
    updates.metadata_expire=1h
~~~

fastestmirror не измеряет пропускную способность скачивания: он ориентируется на задержку TCP. Поэтому его отключают при использовании собственного рейтинга. Значения параллельности, тайм-аутов и минимальной скорости можно адаптировать к каналу; чрезмерно высокий minrate способен ухудшить доступность.

## 4. Автоматический выбор зеркал

Ниже — самостоятельный пример селектора на Python 3 и curl. Версия Fedora и архитектура определяются через RPM, а не задаются вручную. Источник списка — официальный Metalink; отдельно проверяются публичные адреса зеркала Яндекса. Они принадлежат одному оператору и не считаются независимыми резервами.

Скрипт предназначен для запуска в доверенной административной среде. Не добавляйте произвольные непроверенные URL. Используются только HTTPS-запросы; для тестов зеркал перенаправления отключены. Метаданные, не совпадающие с текущим официальным SHA-256, не участвуют в отборе.

~~~bash
install -d -m 755 /usr/local/sbin /var/lib/fedora-mirrors

cat > /usr/local/sbin/fedora-mirror-select <<'PY'
#!/usr/bin/python3 -u
import fcntl
import hashlib
import os
import re
import statistics
import subprocess
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from urllib.parse import urlencode, urljoin, urlsplit

EXCLUDED_COUNTRIES = {"UA"}
EXCLUDED_DOMAINS = ("ua", "ip-connect.info")
REGIONS = ("global", "RU", "BY", "KZ", "FI", "SE", "NO", "DK",
           "EE", "LV", "LT", "PL", "CZ", "DE", "NL", "GB",
           "FR", "RO", "BG", "AZ", "US", "CA")
OFFICIAL_HOSTS = {"dl.fedoraproject.org", "download.fedoraproject.org",
                  "codecs.fedoraproject.org"}
YANDEX_HOSTS = ("mirror.yandex.ru", "v6.mirror.yandex.ru",
                "www.mirror.yandex.ru")
WORKERS = 4
SAMPLE = 1024 * 1024
FINAL_SAMPLE = 8 * 1024 * 1024
FINALISTS = 10
REPEATS = 3
KEEP = 5
SUFFIX = "repodata/repomd.xml"
CURL = ["/usr/bin/curl", "-q", "-fsS", "--proto", "=https",
        "--connect-timeout", "5"]

def rpm_macro(value):
    return subprocess.check_output(["rpm", "--eval", value], text=True).strip()

release = rpm_macro("%fedora")
arch = rpm_macro("%{_arch}")
if not release.isdigit() or not re.fullmatch(r"[a-zA-Z0-9_]+", arch):
    raise SystemExit("Cannot detect Fedora release or architecture")

state = Path("/var/lib/fedora-mirrors")
output = state / release / arch
output.mkdir(parents=True, exist_ok=True)
lock = open(state / "selector.lock", "a")
fcntl.flock(lock, fcntl.LOCK_EX)

repos = {"fedora": f"fedora-{release}",
         "updates": f"updates-released-f{release}",
         "fedora-cisco-openh264": f"fedora-cisco-openh264-{release}"}

def allowed(url, country):
    p = urlsplit(url)
    host = (p.hostname or "").lower().rstrip(".")
    if p.scheme != "https" or not host or p.username or p.password:
        return False
    if country in EXCLUDED_COUNTRIES:
        return False
    if any(host == d or host.endswith("." + d) for d in EXCLUDED_DOMAINS):
        return False
    return bool(re.fullmatch(r"[A-Z]{2}", country)) or host in OFFICIAL_HOSTS

def fetch(url, official=False):
    redirects = ["-L", "--proto-redir", "=https", "--max-redirs", "3"] if official else []
    return subprocess.check_output(CURL + redirects + [
        "--max-time", "20", "--max-filesize", "4194304", url],
        stderr=subprocess.DEVNULL)

def metalink(repo, country=None):
    query = {"repo": repo, "arch": arch}
    if country:
        query["country"] = country
    return ET.fromstring(fetch("https://mirrors.fedoraproject.org/metalink?"
                               + urlencode(query), official=True))

def digest(data):
    return hashlib.sha256(data).hexdigest()

def speed(url, size, timeout):
    p = subprocess.run(CURL + [
        "--max-time", str(timeout), "--range", f"0-{size-1}",
        "--max-filesize", str(size), "-o", "/dev/null",
        "-w", "%{http_code} %{size_download} %{speed_download}", url],
        capture_output=True, text=True)
    try:
        code, count, rate = p.stdout.split()
        if code in ("200", "206") and p.returncode in (0, 28) and float(count) >= 262144:
            return float(rate) / 1048576
    except ValueError:
        pass
    return 0.0

def test(item, expected, cisco):
    url, country = item
    r = dict(url=url, country=country, host=urlsplit(url).hostname,
             status="ERROR", revision="-", rate=0.0, target="")
    try:
        raw = fetch(url)
        root = ET.fromstring(raw)
        r["revision"] = root.findtext("{*}revision", "-")
        r["status"] = "CURRENT" if digest(raw) == expected else "OTHER"
        if cisco:
            return r
        primary = root.find("{*}data[@type='primary']")
        if primary is None:
            primary = root.find("{*}data[@type='primary_zck']")
        if primary is None:
            return r
        loc = primary.find("{*}location").attrib["href"]
        target = urljoin(url[:-len(SUFFIX)], loc)
        if urlsplit(target).netloc != urlsplit(url).netloc or not allowed(target, country):
            return r
        r["target"] = target
        r["rate"] = speed(target, SAMPLE, 12)
    except (OSError, ValueError, KeyError, AttributeError,
            subprocess.SubprocessError, ET.ParseError):
        pass
    return r

def show(r):
    print(f'{r["status"]:8} {r["country"]:3} {r["revision"]:12} '
          f'{r["rate"]:7.2f} MiB/s {r["host"]}', flush=True)

def operator(r):
    return "yandex" if r["host"] in YANDEX_HOSTS else r["host"]

def select(repo, repo_id):
    print(f"\n========== {repo.upper()} ==========")
    official = metalink(repo_id)
    file = official.find(".//{*}file")
    expected = file.findtext("{*}verification/{*}hash[@type='sha256']")
    if not expected or not re.fullmatch(r"[a-fA-F0-9]{64}", expected):
        raise RuntimeError("Missing official SHA-256")
    expected = expected.lower()
    urls = {}

    def add(tree):
        for node in tree.findall(".//{*}url"):
            url = (node.text or "").strip()
            country = node.get("location", "").upper()
            if url.endswith(SUFFIX) and allowed(url, country):
                urls[url] = country or "--"

    add(official)
    cisco = repo == "fedora-cisco-openh264"
    if not cisco:
        for country in REGIONS:
            try:
                add(metalink(repo_id, country))
            except Exception:
                print("MirrorManager query failed:", country)
        path = (f"releases/{release}/Everything/{arch}/os/" if repo == "fedora"
                else f"updates/{release}/Everything/{arch}/")
        for host in YANDEX_HOSTS:
            url = f"https://{host}/fedora/linux/{path}{SUFFIX}"
            if allowed(url, "RU"):
                urls.setdefault(url, "RU")

    print("HTTPS endpoints:", len(urls))
    results = []
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        jobs = [pool.submit(test, item, expected, cisco) for item in urls.items()]
        for job in as_completed(jobs):
            r = job.result()
            results.append(r)
            show(r)

    print("\n========== RUSSIAN MIRRORS ==========")
    for r in sorted((x for x in results if x["country"] == "RU"),
                    key=lambda x: x["rate"], reverse=True):
        show(r)

    current = sorted((x for x in results if x["status"] == "CURRENT"),
                     key=lambda x: x["rate"], reverse=True)
    print("\n========== CURRENT TOP 20 ==========")
    for r in current[:20]:
        show(r)

    if cisco:
        selected = current[:KEEP]
    else:
        candidates = [r for r in current if r["target"] and r["rate"] > 0]
        finalists = candidates[:FINALISTS]
        extra = ([r for r in candidates if r["country"] == "RU"] +
                 [r for r in candidates if r["country"] == "US"][:3])
        for r in extra:
            if r not in finalists:
                finalists.append(r)
        final = []
        print("\n========== FINAL TEST ==========")
        for r in finalists:
            item = dict(r)
            item["rate"] = statistics.median(
                speed(r["target"], FINAL_SAMPLE, 30) for _ in range(REPEATS))
            show(item)
            if item["rate"] > 0:
                final.append(item)
        final.sort(key=lambda x: x["rate"], reverse=True)
        print("\n========== FINAL RANKING ==========")
        for i, r in enumerate(final, 1):
            print(f"{i:2}. ", end="")
            show(r)
        selected = []
        operators = set()
        for r in final:
            if operator(r) not in operators:
                selected.append(r)
                operators.add(operator(r))
            if len(selected) == KEEP:
                break
        if not any(r["country"] == "US" for r in selected):
            for r in final:
                if r["country"] == "US" and operator(r) not in operators:
                    selected.append(r)
                    break

    # Повторно проверяем хеш перед публикацией.
    verified = []
    for r in selected:
        try:
            if allowed(r["url"], r["country"]) and digest(fetch(r["url"])) == expected:
                verified.append(r)
        except (OSError, subprocess.SubprocessError):
            pass
    if not verified:
        raise RuntimeError(f"{repo}: no verified current HTTPS mirrors")

    # Если за время теста опубликована новая ревизия, не используем старую.
    latest = metalink(repo_id).find(".//{*}file")
    if latest.findtext("{*}verification/{*}hash[@type='sha256']").lower() != expected:
        raise RuntimeError(f"{repo}: official metadata changed; rerun selector")

    for node in list(file):
        if node.tag.rsplit("}", 1)[-1] == "alternates":
            file.remove(node)
    resources = file.find("{*}resources")
    if resources is None:
        raise RuntimeError("Missing Metalink resources")
    for node in list(resources):
        resources.remove(node)
    namespace = resources.tag.split("}")[0] + "}" if "}" in resources.tag else ""
    print("\n========== SELECTED ==========")
    for i, r in enumerate(verified):
        show(r)
        node = ET.SubElement(resources, namespace + "url",
                             {"protocol": "https", "type": "https",
                              "location": r["country"], "preference": str(100-i)})
        node.text = r["url"]
    return ET.tostring(official, encoding="utf-8", xml_declaration=True)

ET.register_namespace("", "http://www.metalinker.org/")
ET.register_namespace("mm0", "http://fedorahosted.org/mirrormanager")
# Сначала подготовить все списки, затем заменить каждый файл атомарно.
generated = {repo: select(repo, repo_id) for repo, repo_id in repos.items()}
for repo, data in generated.items():
    path = output / f"{repo}.xml"
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(data)
    tmp.chmod(0o644)
    os.replace(tmp, path)
print("\n========== SUCCESS ==========")
print("Filtered Metalinks:", output)
PY

chmod 755 /usr/local/sbin/fedora-mirror-select
python3 -m py_compile /usr/local/sbin/fedora-mirror-select
/usr/local/sbin/fedora-mirror-select
~~~

Скрипт рассчитан на три стандартных репозитория. Если OpenH264 отключён или не существует в конкретном выпуске, исключите его из словаря repos и из циклов настройки ниже; не включайте отключённый репозиторий только ради теста.

Результаты:

| Статус | Значение |
|---|---|
| CURRENT | SHA-256 соответствует текущей официальной ревизии |
| OTHER | Контрольная сумма отличается, в том числе из-за задержки синхронизации |
| ERROR | Ошибка доступа или обработки |
| FINAL RANKING | Медиана трёх последовательных загрузок |
| SELECTED | Адреса для нового Metalink |
| SUCCESS | Списки подготовлены |

Предварительные измерения проводятся параллельно, финальные — последовательно. Скорость измеряется на фрагментах метаданных, а не на RPM; серверы без поддержки диапазонов могут быть недооценены. Зеркала с нулевой скоростью не включаются в финальный набор. Для небольшого OpenH264 проверяется только актуальность. Скорость не гарантирует выбор конкретного сервера DNF: Metalink передаёт предпочтения и набор резервов. Полный тест может расходовать сотни мегабайт трафика. Он покрывает адреса, предоставленные MirrorManager, и явно добавленные публичные кандидаты, а не все существующие серверы мира.

## 5. Подключение локального Metalink

Выполняйте только после SUCCESS. Сначала проверяется поддержка локального Metalink в установленном DNF5, затем применяются постоянные переопределения.

~~~bash
(
set -e
release=$(rpm --eval '%fedora')
arch=$(rpm --eval '%{_arch}')
for repo in fedora updates fedora-cisco-openh264; do
    dnf5 --repo="$repo" \
        --setopt="$repo.baseurl=" \
        --setopt="$repo.mirrorlist=" \
        --setopt="$repo.countme=False" \
        --setopt="$repo.metalink=file:///var/lib/fedora-mirrors/$release/$arch/$repo.xml" \
        --setopt="$repo.gpgcheck=True" \
        --setopt="$repo.sslverify=True" \
        makecache --refresh
done
for repo in fedora updates fedora-cisco-openh264; do
    dnf5 config-manager setopt \
        "$repo.baseurl=" \
        "$repo.mirrorlist=" \
        "$repo.metalink=file:///var/lib/fedora-mirrors/\$releasever/\$basearch/$repo.xml" \
        "$repo.gpgcheck=True" \
        "$repo.sslverify=True" \
        "$repo.countme=False" \
        "$repo.fastestmirror=False"
done
dnf5 makecache --refresh
dnf5 repo info --enabled
)
~~~

Если тест не прошёл, не применяйте настройки принудительно. Не отключайте проверку подписи ради устранения ошибки. Verify repodata в DNF относится к отдельной подписи метаданных; Fedora обычно использует проверку хеша через Metalink и подписи RPM. Не включайте repo_gpgcheck вслепую: репозиторий должен предоставлять соответствующую подпись.

## 6. Ежедневные автообновления

Пример расписания — один раз в сутки в 04:00 по местному времени системы. Для фиксированного часового пояса можно указать его явно после времени, например Europe/Moscow. Если уже существуют пользовательские drop-in, проверьте их через systemctl cat, чтобы исключить дублирование.

~~~bash
install -d -m 755 /etc/systemd/system/dnf5-automatic.service.d
install -d -m 755 /etc/systemd/system/dnf5-automatic.timer.d

cat > /etc/systemd/system/dnf5-automatic.service.d/mirrors.conf <<'EOF'
[Service]
ExecStartPre=/usr/local/sbin/fedora-mirror-select
ExecStartPre=/usr/bin/dnf5 --refresh makecache
TimeoutStartSec=2h
EOF

cat > /etc/systemd/system/dnf5-automatic.timer.d/time.conf <<'EOF'
[Timer]
OnCalendar=
OnCalendar=*-*-* 04:00:00
RandomizedDelaySec=0
Persistent=true
EOF

cat > /etc/dnf/automatic.conf <<'EOF'
[commands]
upgrade_type = default
download_updates = yes
apply_updates = yes
reboot = never
EOF

systemctl daemon-reload
systemctl enable --now dnf5-automatic.timer
systemctl restart dnf5-automatic.timer
systemctl list-timers dnf5-automatic.timer
systemctl show dnf5-automatic.service -p ExecStartPre -p DropInPaths
~~~

default устанавливает все доступные обновления. Для режима только безопасности замените на security. Перезагрузка остаётся ручной. Persistent запускает пропущенное событие после включения системы.

Проверка полного цикла (может установить пакеты):

~~~bash
systemctl start dnf5-automatic.service
systemctl status dnf5-automatic.service --no-pager
journalctl -u dnf5-automatic.service -n 100 --no-pager
~~~

Если селектор завершается ошибкой, ExecStartPre блокирует автоматическую транзакцию. Старый список не заменяется при ошибке подготовки, но его метаданные могут устареть. Следует контролировать журнал и повторить запуск после восстановления доступа. Не используйте старый Metalink для ручного обновления без проверки его свежести.

## 7. Синхронизация времени (Chrony)

Добавление независимых публичных источников NTP: MSK-IX, ВНИИФТРИ и Яндекс. Штатный Fedora Pool и существующие NTS-источники сохраняются.

~~~bash
install -d -m 755 /etc/chrony.d
cat > /etc/chrony.d/90-russia.sources <<'EOF'
server ntp.msk-ix.ru iburst
server ntp4.vniiftri.ru iburst
server ntp1.vniiftri.ru iburst
server mskm9-ntp02c.ntppool.yandex.net iburst
server mskmar-ntp01c.ntppool.yandex.net iburst
EOF

grep -qxF 'sourcedir /etc/chrony.d' /etc/chrony.conf || \
    printf '\nsourcedir /etc/chrony.d\n' >> /etc/chrony.conf

chronyd -p >/dev/null
systemctl enable chronyd
systemctl restart chronyd
chronyc waitsync 30
chronyc -N sources -v
chronyc -N sourcestats -v
chronyc tracking
timedatectl
~~~

Если sourcedir уже был активен, для последующих изменений файла достаточно chronyc reload sources. Если добавляется новая директива в основной конфигурационный файл, необходим перезапуск. Не запускайте одновременно другой демон синхронизации времени.

| Состояние | Значение |
|---|---|
| ^* | Выбранный источник |
| ^+ | Источник используется совместно с выбранным |
| ^- | Доступен, но не используется в текущей комбинации |
| ^? | Не хватает данных или источник недоступен |
| ^x | Несогласованные показания |
| ^~ | Избыточная нестабильность |

Reach=377 означает восемь успешных последних опросов. Для оценки используйте root delay, root dispersion, peer delay, offset, Std Dev, доступность и согласованность. Stratum сам по себе не определяет лучший источник. Первые измерения после запуска не являются долгосрочным рейтингом; повторите проверку спустя несколько часов. prefer и trust не задаются: выбор выполняет Chrony.

Обычный NTP не аутентифицирует источник криптографически. Для систем с повышенными требованиями рассмотрите NTS с доверенными публичными провайдерами и соответствующей политикой authselectmode. Не открывайте входящий UDP/123, если система не должна предоставлять время другим клиентам.

## 8. Ручное обслуживание и проверки

~~~bash
# Обновление актуального списка и пакетов
fedora-mirror-select && dnf5 upgrade --refresh

# Текущие зеркала (без повторного теста)
release=$(rpm --eval '%fedora')
arch=$(rpm --eval '%{_arch}')
grep -oE 'https://[^<]+' /var/lib/fedora-mirrors/"$release"/"$arch"/*.xml

# Список репозиториев, рекомендации безопасности и необходимость перезапуска
dnf5 -C repo info --enabled
dnf5 -C advisory list --security --available
dnf5 -C needs-restarting --reboothint
dnf5 history list

# Проверка системы
uname -r
rpm -q kernel-core
systemctl --failed
getenforce
chronyc -N sources -v
chronyc tracking
systemctl list-timers --all
~~~

Ключ -C использует кэш, а не гарантированно последние данные. Для проверки новых обновлений сначала обновите Metalink и метаданные. Код возврата check-upgrade 100 означает наличие обновлений, а не ошибку. Если обновлены ядро или критические службы, планируйте перезагрузку в окно обслуживания.

Для firmware и UEFI на поддерживаемом оборудовании используется fwupd:

~~~bash
fwupdmgr get-remotes
fwupdmgr refresh --force
fwupdmgr get-upgrades
fwupdmgr get-history
~~~

Устанавливайте через fwupdmgr update после изучения рекомендаций, при надёжном питании и наличии доступа к консоли. Обновления db/dbx могут влиять на совместимость загрузчиков. Не используйте принудительное обновление для обхода проверок. Перезагрузку выполняйте по необходимости.

SELinux рекомендуется оставлять Enforcing. Если он отключён, восстановление требует отдельной проверки политик, маркировки файлов и плана перезагрузки; не переключайте режим на действующей системе вслепую.

## 9. Откат и переход на новый выпуск Fedora

Сначала остановите таймер и дождитесь завершения активной транзакции. Удалите только созданные этой инструкцией drop-in и верните прежние настройки из резервной копии либо штатные настройки репозиториев:

~~~bash
systemctl stop dnf5-automatic.timer
systemctl status dnf5-automatic.service --no-pager
# Продолжайте только когда нет активного обновления.
rm -f /etc/systemd/system/dnf5-automatic.service.d/mirrors.conf
rm -f /etc/systemd/system/dnf5-automatic.timer.d/time.conf
for repo in fedora updates fedora-cisco-openh264; do
    dnf5 config-manager unsetopt \
        "$repo.baseurl" "$repo.mirrorlist" "$repo.metalink" \
        "$repo.countme" "$repo.fastestmirror" "$repo.gpgcheck" "$repo.sslverify"
done
dnf5 config-manager unsetopt max_parallel_downloads max_downloads_per_mirror \
    fastestmirror timeout minrate retries updates.metadata_expire
systemctl daemon-reload
dnf5 makecache --refresh
~~~

При наличии прежних переопределений восстановите их из резервной копии вместо сброса. Откат к штатному MirrorManager снимает географический фильтр; не выполняйте сетевое обновление после отката, если это нарушает локальные требования. Для NTP удалите только созданный файл 90-russia.sources и выполните chronyc reload sources; основной конфигурационный файл и расписание восстановите при необходимости из резервной копии. Не возобновляйте таймер до проверки выбранной конфигурации.

При переходе на новый выпуск локальные Metalink для целевой версии ещё не созданы. Перед system-upgrade нужно отдельно подготовить и проверить списки для целевой версии или использовать штатный механизм обновления выпуска с учётом сетевой политики. После перехода снова запустите селектор и проверьте таймер. Не используйте репозитории другого выпуска в обычной транзакции.

## 10. SELinux: полное отключение и восстановление (необязательно)

По умолчанию сохраняйте Enforcing. Отключение убирает принудительный контроль доступа и прекращает штатную SELinux-маркировку; это снижает защиту системы. Для временной диагностики предпочтителен Permissive (политика не блокирует операции, но регистрирует нарушения).

| Режим | Поведение |
|---|---|
| Enforcing | Политика применяется |
| Permissive | Политика загружена, нарушения регистрируются |
| Disabled | SELinux отключён при загрузке, политика не применяется |

### Проверка

~~~bash
getenforce
sestatus
cat /proc/cmdline
grubby --info=ALL
~~~

### Временный переход в Permissive

~~~bash
setenforce 0
~~~

Если SELinux уже Disabled, эта команда не применима. Для возврата из Permissive в Enforcing в текущей сессии используйте setenforce 1.

### Полное отключение на уровне ядра

Для современной Fedora со штатным загрузчиком GRUB/BLS используется параметр ядра selinux=0. Одного изменения SELINUX=disabled в /etc/selinux/config недостаточно для гарантированного полного отключения подсистемы. Перед изменением убедитесь в наличии резервной копии и доступа к консоли.

~~~bash
rpm -q grubby
cp -an /etc/selinux/config /etc/selinux/config.before-disable
grubby --update-kernel=ALL --args="selinux=0"
grubby --info=ALL
~~~

После проверки параметров загрузки перезагрузите систему в окно обслуживания:

~~~bash
systemctl reboot
~~~

После загрузки:

~~~bash
getenforce
sestatus
cat /proc/cmdline
~~~

Ожидается Disabled, SELinux status: disabled и наличие selinux=0 в командной строке ядра. После обновления ядра проверьте, что этот параметр сохранён в новой записи загрузчика. Для других загрузчиков необходимо применять их штатный механизм управления параметрами ядра.

Не удаляйте libselinux, policycoreutils или политики только ради отключения: они могут быть зависимостями системных пакетов и пригодятся для восстановления. Отключение подсистемы при загрузке и физическое удаление её кода из ядра — разные задачи. Массовое удаление SELinux-пакетов не входит в эту инструкцию.

### Восстановление Enforcing

Включение после периода работы без SELinux требует повторной маркировки файловой системы. Сначала загрузитесь в Permissive, а не сразу в Enforcing. Убедитесь, что установлены штатные политики и утилиты SELinux, сохраните доступ к консоли и предусмотрите окно обслуживания.

~~~bash
sed -i 's/^SELINUX=.*/SELINUX=permissive/' /etc/selinux/config
grubby --update-kernel=ALL --remove-args="selinux=0" --args="enforcing=0"
fixfiles -F onboot
systemctl reboot
~~~

Дождитесь окончания маркировки и возможной дополнительной перезагрузки. Проверьте состояние и ошибки, затем переходите в Enforcing, только если службы работают корректно.

~~~bash
getenforce
sestatus
systemctl --failed
ausearch -m AVC,USER_AVC -ts boot
~~~

~~~bash
sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config
grubby --update-kernel=ALL --remove-args="enforcing=0"
setenforce 1
getenforce
~~~

При проблемах вернитесь в Permissive и исправьте контексты или политики. Не удаляйте журналы аудита и не отключайте другие механизмы безопасности.

## 11. Документация

- [Fedora MirrorManager](https://mirrormanager.fedoraproject.org/)
- [Каталог зеркал Fedora](https://mirrormanager.fedoraproject.org/mirrors/Fedora)
- [DNF5 configuration reference](https://dnf5.readthedocs.io/en/stable/dnf5.conf.5.html)
- [DNF5 config-manager](https://dnf5.readthedocs.io/en/stable/dnf5_plugins/config-manager.8.html)
- [DNF5 Automatic](https://dnf5.readthedocs.io/en/stable/dnf5_plugins/automatic.8.html)
- [Chrony: chrony.conf](https://chrony-project.org/doc/latest/chrony.conf.html)
- [Chrony: chronyc](https://chrony-project.org/doc/latest/chronyc.html)
- [Fedora: отключение SELinux на этапе загрузки](https://fedoraproject.org/wiki/Changes/Disable_CONFIG_SECURITY_SELINUX_DISABLE)
- [Red Hat: состояния SELinux и восстановление](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_selinux/changing-selinux-states-and-modes_using-selinux)
- [Fedora: обновление выпуска](https://docs.fedoraproject.org/en-US/quick-docs/upgrading-fedora-offline/)

Приведённый селектор — пример локальной автоматизации, не официальный компонент Fedora. Перед массовым развёртыванием проверьте синтаксис, совместимость Metalink, сетевую доступность и полный автоматический цикл на тестовой системе. Не публикуйте локальные журналы, адреса инфраструктуры или результаты индивидуальных измерений.
