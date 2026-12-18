# VPS Audit — portable VPS assessment (preview)

A bounded Linux VPS diagnostic report for comparing hardware, VPN readiness, IP identity and network observations. The script is designed to be **read-only by default**, and is maintained separately from installation scripts.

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
```

The default branch links **will not work until this feature is merged**. During review, substitute `main` with `feat/vps-audit`.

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

`--json=FILE` writes a local JSON report with restrictive permissions (Python 3 required) and refuses overwriting an existing file.

## Interpretation and limitations

- CPU model and DDR exposed to a guest **are not proof of actual hypervisor hardware**. Virtual disk rotational flags and QEMU model names do not prove HDD vs SSD/NVMe.
- `loaded`, `available` and `not detected` describe visibility; these do **not** certify VPN connectivity or kernel crypto implementation.
- OpenSSL numbers are one-process, user-space library results; they **do not equal** WireGuard or AmneziaWG throughput.
- DNSBL coverage, RDAP/PeeringDB and abuse-provider integrations, service-region verdicts, UDP throughput and cross-run comparison remain roadmap work. A generic HTTP 403 does **not** prove geo-blocking.
- An IPv6 address may exist but fail egress. The check tries each global source separately. It does not repair network configuration.
- Short burst tests against anycast endpoints do not establish sustained transit throughput, packet loss under load, or routes to a specific ISP.
- Unsupported or missing data are not interpreted as zero or passed.

## Safety and privacy

No personal data is embedded in examples. The script does not read secrets or upload an audit report. External probes inherently expose the source address to the contacted services; review the requested endpoints before running.

Full profile writes a **temporary 128 MiB scratch file**, runs a short disk test, and removes it. Running benchmarks on a busy server can affect production workloads. Keep results and private infrastructure information out of public commits, issue comments, screenshots and logs. Review all outputs before sharing.

## Planned stages

1. Base inventory, CLI, kernel checks, bounded benchmarking and JSON.
2. Independent, attributed IP/ASN/RDAP/GeoIP and DNSBL adapters (with proper failure semantics).
3. Configurable symmetric `iperf3` TCP/UDP testing, WireGuard/AmneziaWG tunnel benchmarking, latency-under-load.
4. Versioned JSON schema, cross-run comparison, score based only on measured dimensions, clean terminal/HTML view.
5. CI, error/failure fixtures, diverse VPS validation and tagged release.

Third-party projects were studied for architectural concepts, without copying their source code. Review upstream licenses before incorporating any upstream code.
