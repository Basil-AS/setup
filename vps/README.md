# VPS Audit — portable VPS assessment (development preview)

A bounded Linux VPS diagnostic report for comparing hardware, VPN readiness, IP identity and network observations. The script is designed to be **read-only by default**, and is maintained separately from installation scripts.

## Architecture and implementation status

The standalone `vps/vps-audit.sh` entrypoint contains a Bash collector and a Python 3 JSON serializer. It does not import, overwrite or execute any existing system-configuration scripts. Probe concurrency is 1 (sequential) and requests have explicit timeouts. Its sources and limitations are shown in reports; the tool never publishes local reports automatically.

**Implemented (preview):** quick/full, `--json` stdout, `--json=FILE`, IPv4/IPv6 family selection, interface binding, unauthenticated SOCKS5, current hypervisor/CPU/memory and limited kernel/VPN inventory, short crypto/disk benchmarks, DNSBL (unknown states respected), HTTP checks by service and family, per-source IPv6 egress, optional isolated Playwright screenshots. Structured JSON schema v2 has a per-check provenance list.

**Not implemented / not validated:** stable service-country parsers for experimental private endpoints; actual Google/Gemini/OpenAI/Claude model access; key-protected API evaluation; full RDAP/PeeringDB owner/prefix mapping; detailed IP risk factors; TCP/UDP iperf/WG/AWG end-to-end throughput; historical server comparison and defensible quality score. No claim of geo-unlock should be based on HTTP status alone.

## Run the existing preview branch

The actual entrypoint already exists in `feat/vps-audit`. This preview URL works before the PR is merged:

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/feat/vps-audit/vps/vps-audit.sh | bash -s -- --quick
```

This executes remotely fetched code on your server. To review before execution, download it into a temporary file with `curl -fsSL ... -o /tmp/vps-audit.sh` and inspect the contents. Prefer pinning a specific reviewed commit SHA for reproducibility.

## One-command launch

After the pull request is merged into `main`:

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --quick
```

For full benchmarking (CPU, crypto, temporary disk I/O, network bursts, HTTP service checks):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh | bash -s -- --full
```

**Safer:** download and review before execution. Pin the URL to a reviewed commit SHA for reproducibility:

```bash
curl -fL https://raw.githubusercontent.com/Basil-AS/setup/main/vps/vps-audit.sh -o /tmp/vps-audit.sh
less /tmp/vps-audit.sh
bash /tmp/vps-audit.sh --quick
bash /tmp/vps-audit.sh --full --json=./vps-audit.json
bash /tmp/vps-audit.sh --ipv6 --json > vps-ipv6.json
```

The default branch links **will not work until this feature is merged**. During review, substitute `main` with `feat/vps-audit`. Inspect the script before using `curl | bash`; a pipeline may mask download errors without `pipefail`.

## Command-line options

| Option | Meaning |
|---|---|
| `--quick` | Default, no benchmarks or configuration changes |
| `--full` | Bounded local disk and CPU/crypto benchmarks and outbound network probes |
| `--json` | Emit a JSON document only on stdout; diagnostics go to stderr (requires Python 3) |
| `--json=FILE` | Private local JSON file, refuse overwrite |
| `--ipv4`, `--ipv6` | Select one network family |
| `--interface=IFACE_OR_IP` | Bind curl and ping to an interface or source address where supported |
| `--proxy=socks5h://HOST:PORT` | Explicit unauthenticated SOCKS5; the remote proxy may resolve domains and choose the final IP family |
| `--browser` | Optional isolated Playwright Chromium with local screenshots; does not certify source IP family |
| `--browser-dir=PATH` | Local screenshot directory (opt-in) |
| `--no-color` | Terminal output without styling |

Never put API tokens or proxy passwords in command arguments. Browser screenshots are local artifacts, may show challenge/login pages and are never uploaded automatically.

## Compare multiple VPS results

Save local reports on each server with `--full --json=server-a.json` and `--full --json=server-b.json`, then copy them to your workstation securely and run:

```bash
python3 vps/compare.py server-a.json server-b.json
python3 vps/compare.py --json server-a.json server-b.json > comparison.json
```

The comparator produces per-metric rankings only where at least two measurements exist. Missing data stay `n/a`; no composite quality or cleanliness score is invented. Before sharing reports, redact IPs, routes, private infrastructure identifiers and any browser screenshots.

## Report sections

| Block | Scope |
|---|---|
| 01 Hardware/hypervisor | OS, kernel, CPU, vCPU, RAM, guest-visible CPU acceleration |
| 02 Storage | disk metadata, space and optional 4K mixed-I/O test |
| 03 VPN/kernel | WireGuard, AmneziaWG, TUN, UDP tunnel, nftables, conntrack, NAT, BBR, FQ, CAKE, kTLS |
| 04 CPU/crypto | AES-GCM and ChaCha20-Poly1305 (optional), optional sysbench |
| 05 IPv4/IPv6 | outbound IP, GeoIP country, ASN, kernel routing, per-address IPv6 source selection |
| 06 Network | ping loss/RTT and optional short Cloudflare download burst |
| 07 IP/service | diagnostic HTTP status checks (not a geo-unlock verdict) |
| 08 Summary | high-level readiness and reporting caveats |

Run `--quick` for low-overhead information; `--full` performs optional bounded tests. No automatic dependency installation or firewall/routing changes. For full diagnostics on Debian/Ubuntu, optional tools include `curl openssl sysbench fio jq iproute2 iputils-ping kmod`.

`--json=FILE` writes a local JSON report with restrictive permissions (Python 3 required) and refuses overwriting an existing file. `--json` emits schema v2 as stdout JSON, with records under `checks[]` containing ID, source, UTC timestamp, status and available evidence. Basic `results` values remain as a compatibility summary.

## Interpretation and limitations

- CPU model and DDR exposed to a guest **are not proof of actual hypervisor hardware**. Virtual disk rotational flags and QEMU model names do not prove HDD vs SSD/NVMe.
- `loaded`, `available` and `not detected` describe visibility; these do **not** certify VPN connectivity or kernel crypto implementation.
- OpenSSL numbers are one-process, user-space library results; they **do not equal** WireGuard or AmneziaWG throughput.
- DNSBL support is preliminary and does not infer a clean status from an empty or failed DNS lookup. RDAP/PeeringDB and abuse-provider integrations, service-region verdicts, UDP throughput and cross-run comparison remain roadmap work. A generic HTTP 403 does **not** prove geo-blocking.
- An IPv6 address may exist but fail egress. The check tries each global source separately, but cannot distinguish every remote-service failure from a bad route. It does not repair network configuration.
- Short burst tests against anycast endpoints do not establish sustained transit throughput, packet loss under load, or routes to a specific ISP.
- Unsupported or missing data are not interpreted as zero or passed.

## Safety and privacy

No personal data is embedded in examples. The script does not read secrets or upload an audit report. External probes inherently expose the source address to the contacted services; review the requested endpoints before running.

Full profile writes a **temporary 128 MiB scratch file** only if more than 300 MiB space is reported available, runs a short disk test, and removes it. Running benchmarks on a busy server can affect production workloads. Keep results and private infrastructure information out of public commits, issue comments, screenshots and logs. Review all outputs before sharing.

## Planned stages

1. Base inventory, CLI, kernel checks, bounded benchmarking and JSON.
2. Independent, attributed IP/ASN/RDAP/GeoIP and DNSBL adapters (with proper failure semantics).
3. Configurable symmetric `iperf3` TCP/UDP testing, WireGuard/AmneziaWG tunnel benchmarking, latency-under-load.
4. Versioned JSON schema, cross-run comparison, score based only on measured dimensions, clean terminal/HTML view.
5. CI, error/failure fixtures, diverse VPS validation and tagged release.

Third-party projects were studied for architectural concepts, without copying their source code. Review upstream licenses before incorporating any upstream code.
