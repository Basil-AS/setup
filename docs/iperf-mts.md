## MTS regional iPerf3 benchmark

A standalone Bash utility for comparing TCP and optional UDP throughput to MTS regional endpoints. No root privileges or persistent system changes required. Requires Bash 4+, Python 3, GNU coreutils (timeout), and iperf3. Install dependencies on Debian/Ubuntu with `sudo apt-get install -y iperf3 python3 coreutils curl`.

Default tests target Moscow only, run TCP upload then download for IPv4 and IPv6 with four streams and 10 seconds per direction.

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash
```

All regional endpoints (15 unique location hostnames, skipping known Moscow aliases):

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash -s -- --all
```

IPv6 only for a selected city:

```bash
curl -fsSL https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh | bash -s -- --server spb -6 -t 15
```

Results saved locally as JSON, stderr and CSV (download the script to a file first if you prefer to inspect it before executing):

```bash
curl -fsSLo iperf-mts.sh https://raw.githubusercontent.com/Basil-AS/setup/main/iperf-mts.sh
bash iperf-mts.sh --all --out ./mts-results
```

Other flags: `--list`, `--precheck`, `--upload`, `--download`, `--bidir`, `--udp --udp-rate 100M`, `-4`, `-6`, `-P 8`, `-t 20`, and `--help`. These test remote public servers: requests can fail because the server is overloaded, unavailable or does not support a requested mode. Local addresses, machine names and actual measurement results should not be committed to public repositories.

