#!/usr/bin/env bash
# Install the Fedora configuration described in README.md.
# Intended for a fresh, supported, non-atomic Fedora RPM installation.
set -Eeuo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run this installer as root." >&2
    exit 1
fi
. /etc/os-release
if [[ $ID != fedora || -e /run/ostree-booted ]]; then
    echo "Only conventional Fedora RPM installations are supported." >&2
    exit 1
fi
command -v dnf5 >/dev/null
if [[ -e /usr/local/sbin/fedora-mirror-select || -e /etc/systemd/system/dnf5-automatic.service.d/mirrors.conf ]]; then
    echo "Existing mirror automation detected. Use the README maintenance instructions instead." >&2
    exit 1
fi
if systemctl is-active --quiet dnf5-automatic.service; then
    echo "An automatic update is active. Finish it before running this installer." >&2
    exit 1
fi
printf '%s\n' \
    "This installer changes DNF mirror settings, automatic updates and Chrony." \
    "It does not disable SELinux, install firmware or reboot." \
    "Review README.md before proceeding."
read -r -p "Continue? [y/N] " answer
[[ $answer == y || $answer == Y ]] || exit 1

backup=$(mktemp -d /var/backups/fedora-setup.XXXXXXXX)
chmod 700 "$backup"
cp -a /etc/dnf /etc/yum.repos.d "$backup/"
if [ -e /etc/chrony.conf ]; then cp -a /etc/chrony.conf "$backup/"; fi
for path in /etc/chrony.d /etc/systemd/system/dnf5-automatic.service.d /etc/systemd/system/dnf5-automatic.timer.d; do
    if [ -e "$path" ]; then cp -a "$path" "$backup/"; fi
done
printf 'Backup: %s\n' "$backup"

trap 'printf "Installation failed (line %s). Review the error and restore configuration from %s if necessary.\n" "$LINENO" "$backup" >&2' ERR
systemctl stop dnf5-automatic.timer 2>/dev/null || true

dnf5 install -y dnf5-plugins dnf5-plugin-automatic python3 curl chrony

dnf5 config-manager setopt \
    max_parallel_downloads=10 \
    max_downloads_per_mirror=5 \
    fastestmirror=False \
    timeout=15 \
    minrate=50k \
    retries=3 \
    updates.metadata_expire=1h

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

printf '\nConfiguration installed. Backup: %s\n' "$backup"
echo "Use systemctl start dnf5-automatic.service to test the full automatic cycle."
echo "Review updates and reboot manually when required."

