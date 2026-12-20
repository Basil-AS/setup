# Terminal UI contract — VPS Audit and MTS iPerf

Both tools must remain **single-file / curl-pipe runnable**. They share these presentation conventions; neither script depends on installing a UI framework or importing a sibling file at runtime. Keep helper names/semantics consistent when editing either tool.

## Defaults and interactivity

- Russian is the default even on C/en hosts. Explicit `--lang=en` selects English; `--lang=auto` uses the caller's original `LC_ALL`, `LC_MESSAGES`, or `LANG` before deterministic parsing overrides.
- When a user runs a tool without arguments and a controlling terminal exists, provide a stepwise interactive wizard. For `curl | bash`, read answers from `/dev/tty`, never from the script's stdin.
- In non-TTY / CI mode use safe defaults with no prompt, and provide `--non-interactive` for explicitly unattended runs.
- Prompt errors should not alter firewall, routes, sysctls, running VPNs or the user's shell settings. Ctrl-C/q must restore the terminal.

## Design tokens

| Meaning | Color / symbol | Rules |
|---|---|---|
| Section title | Bold cyan / `━━` | Stable left margin and number where applicable |
| Confirmed success | Green / `✓` | Only for a positive observation, never from an HTTP status alone |
| Available but inactive | Cyan / `○` | Module/tool discoverability is not a tunnel success |
| Unknown or not supported | Yellow / `—` | Never substitute zero, unavailable route, or a country guessed from GeoIP |
| Confirmed failure | Red / `✕` | Only when an operation was actually attempted and failed |
| Supporting context | Dim gray | Give source or caveat once per table, not after every row |
| Workload tiers | I–IV / four squares | Fullness and impact level, **not** a server quality score |

Colors are enabled only for TTY unless explicitly overridden with `--color=always`. `NO_COLOR` disables automatic colors; `--no-color` disables ANSI styling even with a forced color setting. JSON/CSV never contain terminal escape sequences.

## Layout

- Use borderless compact tables and key/value records by default, with a single cyan section heading. Keep addresses outside the MTS measurement grid; use a full-width record if any token cannot fit its column. Detailed `--verbose` retains framed tables and low-level fields. A fully unresponsive service family is collapsed only in the compact view with an explicit notice.
- Width-aware rows: compute display width based on Unicode characters, not byte counts. Apply ANSI color after padding. Wrap long values without truncating IPv6, URL, names, error messages or units.
- Use 2–3 columns for concise repeated states, and a vertical fallback when the viewport is too narrow. Prefer one table for 20 regional services over 20 verbose status paragraphs.
- Store full diagnostic causes and raw numeric measurements in JSON; terminal view should emphasize the country, state, performance and actionable warnings.
- Include test family (IPv4/IPv6), measurement source, timing and unit. Never fabricate a global VPS grade without a validated model.

## Country signals

A service country must originate from that platform's own response and be parsed by a service-specific adapter, as opposed to GeoIP, an ASN owner country or the location of a Cloudflare/anycast edge.

Service-host edge trace and known storefront redirects are separate, explicitly labeled regional signals. They never substitute for the product country or model access. A parser must record `source URL`, `country/null`, `family`, `reason`, `checked_at_utc` and `parser_version`. Absent country markers, HTTP 403, CAPTCHA and authentication challenges are **not country codes**. Display `—` and place the cause in the JSON record. Do not claim that a country marker proves that an account, AI model or video subscription works.

## Regression requirements

Both scripts must be exercised in GitHub Actions:

- Bash syntax and Python offline unit tests;
- explicit RU/EN and locale-auto behavior;
- terminal width, Unicode alignment, color/no-color;
- quick/standard/full/max profile mapping and noninteractive behavior;
- different IPv4/IPv6 paths, incomplete provider responses and conservative unknown status;
- end-to-end parsing of synthetic service country markers without contacting live providers;
- original Git metadata preserved and no private infrastructure details in fixtures or public logs.

## Maintenance

VPS Audit's Bash primitives are `ui_heading`, `ui_start`, `ui_cells`, `ui_close`, `row`, `ui_progress`, `choose_tty`, `region_probe` and `rec`. MTS iPerf's Python primitives are `paint`, `Table`, `section`, `Menu`, `tr` and `Progress`. Keep their color semantics and report hierarchy aligned. Because both entrypoints must run independently through a single `curl`, reusable design behavior lives in this contract and regression fixtures; avoid a mandatory network-time dependency on a second UI script.

## Service backend

VPS Audit embeds a generated, reviewable native HTTP module from `vps/src/service_probes.py`. It keeps each probe and family independent, including HTTP-only, CDN and explicit-IP database results. The embedded artifact is checked in CI. A 401 or HTTP 200 is a transport observation, not verified account or model availability. Do not copy secret-bearing request templates, forced region parameters or cookies from other tools.


## Shared implementation

`common/terminal_ui.py` is the canonical table renderer for MTS and VPS Audit.
Run `python3 common/embed_terminal_ui.py` after changes; CI uses `--check`
to verify both independent shell entrypoints embed exactly the same implementation.
No sibling file or third-party UI package is needed at runtime. Python 3 is required
for both tools. VPS Audit buffers individual tables and renders each section with
the same geometry, Unicode widths, ANSI handling and vertical fallback as MTS.

## Компактный интерфейс 0.7 / 2.6

Акцентные заголовки без горизонтальных рамок в компактном режиме, приглушённые заголовки столбцов, плотный вывод статусов, группы модулей по состоянию. Подробные таблицы и JSON сохраняют детальные наблюдения.
