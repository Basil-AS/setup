#!/usr/bin/python3
"""Rank Debian 12 amd64 archive and security mirrors (v2). Dry-run unless --apply."""
import argparse
import datetime as dt
import email.utils
import hashlib
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
from urllib.parse import urlsplit

KEY = '/usr/share/keyrings/debian-archive-keyring.gpg'
DEST = Path('/etc/apt/mirrors')
HOSTS = '''deb.debian.org cdn-fastly.deb.debian.org ftp.ru.debian.org
mirror.mephi.ru mirror.yandex.ru mirror.truenetwork.ru mirrors.powernet.com.ru
mirror.docker.ru mirror.kpfu.ru mirror.neftm.ru ftp.psn.ru repository.su
mirror.sprinthost.ru'''.split()
SEC = 'security.debian.org deb.debian.org cdn-fastly.deb.debian.org'.split()
GROUPS = {
    'main': (HOSTS, 'debian', ('bookworm', 'bookworm-updates'), HOSTS[:2]),
    'security': (SEC, 'debian-security', ('bookworm-security',), SEC),
}


def run(cmd):
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=150)
    if p.returncode:
        raise ValueError(f'{cmd[0]}: {p.stderr.strip()[:250] or p.returncode}')
    return p.stdout


def download(url, out):
    protocols = '=https' if url.startswith('https:') else '=http,https'
    data = run(['curl', '-q', '--fail', '--silent', '--show-error', '--location',
                '--proto', protocols, '--proto-redir', protocols,
                '--connect-timeout', '10', '--max-time', '60', '--retry', '1',
                '--retry-all-errors', '--retry-max-time', '75', '--max-filesize', '67108864',
                '--output', str(out), '--write-out', '%{speed_download} %{time_starttransfer} %{time_total}', url])
    return tuple(map(float, data.split()))


def read_release(base, suite, work):
    src, clear = work/'InRelease', work/'Release'
    clear.unlink(missing_ok=True)
    download(f'{base}/dists/{suite}/InRelease', src)
    run(['gpgv', '--keyring', KEY, '--output', str(clear), str(src)])
    fields = {}
    hashes = {}
    active = False
    for line in clear.read_text(encoding='utf-8').splitlines():
        if line.startswith((' ', '\t')):
            if active:
                digest, size, name = line.split()
                hashes[name] = (digest, int(size))
        elif ':' in line:
            key, value = line.split(':', 1)
            fields[key] = value.strip()
            active = key == 'SHA256'
        else:
            active = False
    if fields.get('Origin') != 'Debian' or fields.get('Codename') != suite:
        raise ValueError('unexpected Origin/Codename')
    expected_label = 'Debian-Security' if suite.endswith('-security') else 'Debian'
    if fields.get('Label') != expected_label:
        raise ValueError('unexpected Label')
    now = dt.datetime.now(dt.timezone.utc)
    date = email.utils.parsedate_to_datetime(fields['Date'])
    if date > now + dt.timedelta(seconds=10):
        raise ValueError('Release Date in future; check clock')
    expiry = fields.get('Valid-Until')
    if expiry and email.utils.parsedate_to_datetime(expiry) <= now:
        raise ValueError('Release expired')
    # Bookworm-updates may legitimately omit Valid-Until after the stable transition.
    if suite.endswith('-security') and not expiry:
        raise ValueError('missing Valid-Until')
    if 'amd64' not in fields.get('Architectures', '').split():
        raise ValueError('amd64 missing')
    # Debian Security uses historical updates/ prefixes in Components.
    components = {c.removeprefix('updates/') for c in fields.get('Components', '').split()}
    if not {'main', 'non-free-firmware'}.issubset(components):
        raise ValueError('required components missing: ' + ', '.join(sorted(components)))
    if not hashes:
        raise ValueError('no SHA256 indexes')
    return date, hashes, expiry


def benchmark(base, suite, metadata, work, repeats, component='main'):
    _, hashes, _ = metadata
    rel = f'{component}/binary-amd64/Packages'
    path = next((rel + e for e in ('.xz', '.gz', '') if rel + e in hashes), None)
    if not path:
        raise ValueError('amd64 index missing')
    expected, size = hashes[path]
    if not 0 < size <= 67108864:
        raise ValueError('index size outside test limit')
    out = work/'Packages'
    samples = []
    for _ in range(repeats):
        speed, ttfb, total = download(f'{base}/dists/{suite}/{path}', out)
        if out.stat().st_size != size or hashlib.sha256(out.read_bytes()).hexdigest() != expected:
            raise ValueError('index SHA256 or size mismatch')
        samples.append((speed, ttfb, total))
    return tuple(statistics.median(col) for col in zip(*samples))


def save(group, results):
    DEST.mkdir(mode=0o755, parents=True, exist_ok=True)
    path = DEST/f'debian-{group}.list'
    fd, temp = tempfile.mkstemp(prefix='.rank-', dir=DEST)
    try:
        with os.fdopen(fd, 'w') as f:
            for i, (_, _, _, url) in enumerate(results, 1):
                f.write(f'{url}/\tpriority:{i}\n')
            f.flush()
            os.fsync(f.fileno())
        os.chmod(temp, 0o644)
        os.replace(temp, path)
    finally:
        Path(temp).unlink(missing_ok=True)
    print(f'APPLIED {path}', flush=True)


def rank(group, work, apply, repeats):
    hosts, archive, suites, reference_hosts = GROUPS[group]
    print(f'\n=== {group.upper()} ===', flush=True)
    reference = {}
    for suite in suites:
        choices = []
        for host in reference_hosts:
            url = f'https://{host}/{archive}'
            try:
                choices.append(read_release(url, suite, work))
            except Exception as e:
                print(f'REFERENCE FAIL {url} {suite}: {e}', flush=True)
        if not choices:
            print('No trusted HTTPS reference; keeping previous list.', flush=True)
            return False
        reference[suite] = max(choices, key=lambda x: x[0])
        print(f'REFERENCE {suite}: {reference[suite][0].isoformat()}', flush=True)

    results = []
    for host in hosts:
        for proto in ('https', 'http'):
            url = f'{proto}://{host}/{archive}'
            try:
                for suite in suites:
                    meta = read_release(url, suite, work)
                    if meta != reference[suite]:
                        raise ValueError(f'{suite}: differs from latest official reference')
                    # Measure the large main archive or security index repeatedly;
                    # also verify the small updates index once.
                    result = benchmark(url, suite, meta, work, repeats if suite == suites[0] else 1)
                    if suite == suites[0]:
                        speed, ttfb, total = result
                    benchmark(url, suite, meta, work, 1, 'non-free-firmware')
                results.append((speed, ttfb, total, url))
                print(f'OK   {url:62} {speed/1e6:7.3f} MB/s  TTFB {ttfb*1000:7.1f} ms  {total:6.2f}s', flush=True)
            except Exception as e:
                print(f'FAIL {url:62} {e}', flush=True)
    results.sort(key=lambda r: (not r[3].startswith('https:'), -r[0], r[1]))
    print('\nRANK (HTTPS first):', flush=True)
    for i, (speed, ttfb, total, url) in enumerate(results, 1):
        print(f'{i:2}  {speed/1e6:7.3f} MB/s {ttfb*1000:7.1f} ms  {url}', flush=True)
    # Keep one protocol per host where possible, to avoid duplicate failovers.
    unique = []
    seen = set()
    for result in results:
        host = urlsplit(result[3]).hostname
        if host not in seen:
            seen.add(host)
            unique.append(result)
    if len(unique) < 2:
        print('Fewer than two validated hosts; keeping previous list.', flush=True)
        return False
    if apply:
        save(group, unique)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('group', choices=('main', 'security', 'all'), default='all', nargs='?')
    parser.add_argument('--apply', action='store_true', help='atomically replace ranked mirror lists')
    parser.add_argument('--repeats', type=int, choices=(1, 2, 3), default=2)
    args = parser.parse_args()
    if args.apply and os.geteuid() != 0:
        parser.error('--apply requires root')
    with tempfile.TemporaryDirectory(prefix='debian-mirror-rank-') as name:
        work = Path(name)
        groups = list(GROUPS) if args.group == 'all' else [args.group]
        ok = [rank(group, work, args.apply, args.repeats) for group in groups]
    return 0 if all(ok) else 1


if __name__ == '__main__':
    raise SystemExit(main())
