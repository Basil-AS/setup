"""2026 IPRegion & Service Diagnostics Card Dashboard for VPS Audit."""
import ipaddress
import json
import os
import sys
from collections import Counter, defaultdict

if "render_card" not in globals():
    import importlib.util
    from pathlib import Path
    _ui_path = Path(__file__).resolve().parents[2] / "common/terminal_ui.py"
    _spec = importlib.util.spec_from_file_location("_terminal_ui", _ui_path)
    _ui = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(_ui)
    _ui.COLOR = False
    _ui.WIDTH = 80
    _ui.tr = str
    globals().update({k: getattr(_ui, k) for k in (
        "paint", "strip_ansi", "visible_width", "pad", "ansi_pad", "format_flag",
        "progress_bar", "wrap_cell", "ansi_fit_lines", "bar_block", "render_card",
        "render_card_pair", "Table",
    )})

_NAMES_RU = {
    "DE": "Германия", "NL": "Нидерланды", "US": "США", "GB": "Великобритания", "FR": "Франция",
    "RU": "Россия", "FI": "Финляндия", "SE": "Швеция", "NO": "Норвегия", "DK": "Дания",
    "PL": "Польша", "CZ": "Чехия", "AT": "Австрия", "CH": "Швейцария", "IT": "Италия",
    "ES": "Испания", "PT": "Португалия", "BE": "Бельгия", "IE": "Ирландия", "LU": "Люксембург",
    "EE": "Эстония", "LV": "Латвия", "LT": "Литва", "RO": "Румыния", "BG": "Болгария",
    "HU": "Венгрия", "GR": "Греция", "TR": "Турция", "UA": "Украина", "BY": "Беларусь",
    "KZ": "Казахстан", "GE": "Грузия", "AM": "Армения", "AZ": "Азербайджан", "UZ": "Узбекистан",
    "MD": "Молдова", "RS": "Сербия", "HR": "Хорватия", "SI": "Словения", "SK": "Словакия",
    "IS": "Исландия", "CY": "Кипр", "MT": "Мальта", "IL": "Израиль", "AE": "ОАЭ",
    "IN": "Индия", "SG": "Сингапур", "HK": "Гонконг", "TW": "Тайвань", "CN": "Китай",
    "JP": "Япония", "KR": "Южная Корея", "VN": "Вьетнам", "TH": "Таиланд", "MY": "Малайзия",
    "ID": "Индонезия", "PH": "Филиппины", "AU": "Австралия", "NZ": "Новая Зеландия",
    "CA": "Канада", "MX": "Мексика", "BR": "Бразилия", "AR": "Аргентина", "CL": "Чили",
    "ZA": "ЮАР", "EG": "Египет",
}
_NAMES_EN = {
    "DE": "Germany", "NL": "Netherlands", "US": "United States", "GB": "United Kingdom", "FR": "France",
    "RU": "Russia", "FI": "Finland", "SE": "Sweden", "NO": "Norway", "DK": "Denmark",
    "PL": "Poland", "CZ": "Czechia", "AT": "Austria", "CH": "Switzerland", "IT": "Italy",
    "ES": "Spain", "PT": "Portugal", "BE": "Belgium", "IE": "Ireland", "LU": "Luxembourg",
    "EE": "Estonia", "LV": "Latvia", "LT": "Lithuania", "RO": "Romania", "BG": "Bulgaria",
    "HU": "Hungary", "GR": "Greece", "TR": "Turkey", "UA": "Ukraine", "BY": "Belarus",
    "KZ": "Kazakhstan", "GE": "Georgia", "AM": "Armenia", "AZ": "Azerbaijan", "UZ": "Uzbekistan",
    "MD": "Moldova", "RS": "Serbia", "HR": "Croatia", "SI": "Slovenia", "SK": "Slovakia",
    "IS": "Iceland", "CY": "Cyprus", "MT": "Malta", "IL": "Israel", "AE": "UAE",
    "IN": "India", "SG": "Singapore", "HK": "Hong Kong", "TW": "Taiwan", "CN": "China",
    "JP": "Japan", "KR": "South Korea", "VN": "Vietnam", "TH": "Thailand", "MY": "Malaysia",
    "ID": "Indonesia", "PH": "Philippines", "AU": "Australia", "NZ": "New Zealand",
    "CA": "Canada", "MX": "Mexico", "BR": "Brazil", "AR": "Argentina", "CL": "Chile",
    "ZA": "South Africa", "EG": "Egypt",
}

PLATFORM_ORDER = [
    ("google", "Google"), ("youtube", "YouTube"), ("twitch", "Twitch"),
    ("chatgpt", "ChatGPT"), ("claude", "Claude"), ("gemini", "Gemini"),
    ("netflix", "Netflix"), ("spotify", "Spotify"), ("reddit", "Reddit"),
    ("disney", "Disney+"), ("tiktok", "TikTok"), ("apple", "Apple"),
    ("steam", "Steam"), ("microsoft", "Microsoft"), ("bing", "Bing"),
    ("ookla", "Ookla"), ("jetbrains", "JetBrains"), ("playstation", "PlayStation"),
    ("primevideo", "Prime Video"), ("deezer", "Deezer"), ("max", "HBO Max"),
]
AI_ORDER = [
    ("gemini_web_support", "Gemini Web"), ("gemini_api_support", "Gemini API"),
    ("openai_api", "OpenAI API"), ("anthropic_api", "Anthropic API"),
    ("grok_api", "Grok API"), ("deepseek_api", "DeepSeek API"),
    ("mistral_api", "Mistral API"), ("perplexity_api", "Perplexity API"),
    ("qwen_api", "Qwen API"), ("qwen_cn", "Qwen CN API"),
    ("kimi_api", "Kimi API"), ("kimi_cn", "Kimi CN API"),
    ("glm_api", "GLM API"), ("glm_cn", "GLM CN API"),
    ("minimax_api", "MiniMax API"), ("minimax_cn", "MiniMax CN API"),
    ("doubao_api", "Doubao API"), ("siliconflow_api", "SiliconFlow API"),
]
AVAILABILITY_ORDER = [
    ("youtube_premium", "YouTube Premium"),
    ("youtube_noads", "YouTube No Ads"),
    ("google_search", "Google Search"),
    ("spotify_signup", "Spotify Signup"),
    ("disney", "Disney+"),
    ("reddit_guest", "Reddit Guest"),
    ("aistudio", "Google AI Studio"),
    ("notebooklm", "NotebookLM"),
]
MEDIA_EXT_ORDER = [
    ("bilibili", "Bilibili"), ("iqiyi", "iQIYI"), ("sling", "Sling TV"),
    ("francetv", "France TV"), ("tvb", "TVBAnywhere"), ("sbs", "SBS on Demand"),
    ("nhk", "NHK+"), ("fubo", "Fubo"), ("hotstar", "JioHotstar"),
    ("zee5", "ZEE5"), ("eurosport", "Eurosport"), ("youtube_music", "YouTube Music"),
    ("dazn", "DAZN"), ("abema", "ABEMA"), ("paramount", "Paramount+"),
    ("discovery", "Discovery+"), ("sonyliv", "SonyLIV"), ("rakuten", "Rakuten TV"),
    ("skyshowtime", "SkyShowtime"), ("catchplay", "Catchplay+"), ("mytv", "myTV SUPER"),
]
GEOIP_ORDER = [
    ("maxmind", "MaxMind"), ("ipinfo", "ipinfo.io"), ("cloudflare_geo", "Cloudflare"),
    ("ipregistry", "ipregistry.co"), ("ipapi_co", "ipapi.co"), ("ifconfig_geo", "ifconfig.co"),
    ("ip2location", "ip2location.io"), ("country_is", "country.is"), ("geoapify", "geoapify.com"),
    ("geojs", "geojs.io"), ("ipbase", "ipbase.com"), ("ipquery", "ipquery.io"),
    ("ipwho", "ipwho.is"), ("ipapi_demo", "ip-api.com"), ("ipapi_is", "ipapi.is"),
]
CDN_ORDER = [
    ("cloudflare_cdn", "Cloudflare"),
    ("youtube_cdn", "YouTube"),
    ("netflix_cdn", "Netflix"),
]

def mask_ip_addr(addr):
    if not addr:
        return ""
    try:
        ip = ipaddress.ip_address(addr)
    except ValueError:
        return addr
    if ip.version == 4:
        parts = str(ip).split(".")
        return f"{parts[0]}.{parts[1]}.*.*"
    parts = ip.exploded.split(":")
    short = [p.lstrip("0") or "0" for p in parts[:3]]
    return ":".join(short) + "::"

def _cname(code, lang):
    if not code:
        return ""
    return _NAMES_RU.get(code, _NAMES_EN.get(code, code)) if lang == "ru" else _NAMES_EN.get(code, code)

def _cc_label(code, emoji):
    if not code:
        return "?"
    if emoji:
        fl = format_flag(code)
        if fl:
            return fl + " " + code
    return code

def _group_icon(key, emoji):
    if not emoji:
        return ""
    return {
        "attention": "🚨 ", "platforms": "📱 ", "ai": "🤖 ",
        "availability": "🔓 ", "geoip": "🌍 ", "cdn": "📡 ",
        "media": "🎬 ", "reputation": "🛡️ ",
    }.get(key, "")

def _platform_cell(rows, verdict_set, emoji):
    if not rows:
        return paint("?", "90"), None, "missing"
    own = sorted({r["country"] for r in rows if r["kind"] == "service_region" and r.get("country")})
    market = sorted({r["country"] for r in rows if r["kind"] == "storefront_region" and r.get("country")})
    edge = sorted({r["country"] for r in rows if r["kind"] == "service_edge_geo" and r.get("country")})
    if own:
        if len(own) == 1:
            cc = own[0]
            col = "1" if (not verdict_set or cc in verdict_set) else "1;33"
            return paint(_cc_label(cc, emoji), col), cc, ("ok" if not verdict_set or cc in verdict_set else "diff")
        return paint("/".join(own), "1;33"), "/".join(own), "conflict"
    if market:
        cc = market[0]
        return paint("○ " + cc, "36"), cc, "storefront"
    if edge:
        cc = edge[0]
        return paint("○ " + cc, "36"), cc, "edge"
    if any(r.get("unrecognized_region") == "ZZ" for r in rows):
        return paint("ZZ", "1;33"), "ZZ", "google_zz"
    if any(r.get("error") == "ip_blocked" or r.get("status") == "ip_blocked" for r in rows):
        return paint("⊘", "1;31"), None, "ip_blocked"
    if all(r.get("no_ipv6") for r in rows if r["kind"] == "service_region"):
        return paint("-", "90"), None, "no_ipv6"
    if any(r.get("error") == "challenge" for r in rows):
        return paint("?", "33"), None, "challenge"
    return paint("?", "90"), None, "unknown"

def _ai_cell(rows):
    if not rows:
        return paint("?", "90"), "unknown"
    avail = [r for r in rows if r["kind"] == "availability"]
    if not avail:
        return paint("?", "90"), "unknown"
    statuses = {r.get("status") for r in avail}
    if any(r.get("feature_verified") for r in avail) or "auth_required" in statuses or "http_reachable" in statuses:
        return paint("✓", "1;32"), "ok"
    if "region_rejected" in statuses:
        return paint("✕", "1;31"), "region_blocked"
    if "ip_blocked" in statuses:
        return paint("⊘", "1;31"), "ip_blocked"
    if all(r.get("no_ipv6") for r in avail):
        return paint("-", "90"), "no_ipv6"
    return paint("?", "90"), "unknown"

def _avail_cell(service, rows):
    if not rows:
        return paint("?", "90"), "unknown"
    avail = [r for r in rows if r["kind"] == "availability"]
    if not avail:
        return paint("?", "90"), "unknown"
    # Prefer dedicated functional parsers over generic landing pages
    dedicated = [r for r in avail if r.get("method") in ("innertube_browse", "watch_ads", "signup_access", "bamgrid_access", "search_http", "official_regions")]
    target = dedicated or avail
    statuses = {r.get("status") for r in target}
    if any(r.get("feature_verified") for r in target):
        return paint("✓", "1;32"), "ok"
    if "region_rejected" in statuses:
        reason = "video_ads" if any(r.get("error") == "video_ads" for r in target) else "region_blocked"
        return paint("✕", "1;31"), reason
    if "ip_blocked" in statuses:
        return paint("⊘", "1;31"), "ip_blocked"
    if "auth_required" in statuses:
        return paint("○", "36"), "auth_required"
    if "http_reachable" in statuses:
        return paint("✓", "1;32"), "ok"
    if all(r.get("no_ipv6") for r in target):
        return paint("-", "90"), "no_ipv6"
    return paint("?", "90"), "unknown"

def _split_two_columns(items, inner_width, col_header, gap=2):
    """Render a list of pre-formatted lines into 2 side-by-side halves if wide enough."""
    if not items:
        return []
    if inner_width < 66 or len(items) < 3:
        return ([col_header] if col_header else []) + items
    half = (len(items) + 1) // 2
    left = items[:half]
    right = items[half:]
    col_w = (inner_width - gap) // 2
    out = []
    if col_header:
        out.append(ansi_pad(col_header, col_w) + (" " * gap) + col_header)
    for i in range(half):
        l_row = ansi_pad(left[i], col_w)
        r_row = right[i] if i < len(right) else ""
        out.append(l_row + (" " * gap) + r_row if r_row else l_row.rstrip())
    return out

def render_dashboard(records, width=80, color=False, lang="ru", verbose=False, emoji=False,
                     mask_ip=False, geoip_breakdown=False, show_attention=True,
                     requested_families=(4, 6), host_meta=None, yt_lang="ru", ipregion_mode=False):
    globals()["COLOR"] = bool(color)
    globals()["WIDTH"] = int(width)
    globals()["tr"] = str
    if "_ui" in globals():
        _ui.COLOR = bool(color)
        _ui.WIDTH = int(width)
        _ui.tr = str

    def t(ru, en):
        return ru if lang == "ru" else en

    host_meta = host_meta or {}
    view_fams = list(requested_families)
    notes_top = []
    if not verbose and len(view_fams) == 2:
        seen_fams = {r["ip_version"] for r in records if r.get("http_status") and r.get("transport_family") == r.get("ip_version")}
        if 4 in seen_fams and 6 not in seen_fams:
            view_fams = [4]
            notes_top.append(paint(t("IPv6: нет HTTP-ответов.", "IPv6: no HTTP responses."), "33"))
        elif 6 in seen_fams and 4 not in seen_fams:
            view_fams = [6]
            notes_top.append(paint(t("IPv4: нет HTTP-ответов.", "IPv4: no HTTP responses."), "33"))

    by_svc_fam = defaultdict(lambda: defaultdict(list))
    exits_by_fam = defaultdict(set)
    reg_country = {}
    geo_rows = defaultdict(lambda: defaultdict(list))
    cdn_rows = defaultdict(lambda: defaultdict(list))
    rep_rows = defaultdict(list)
    traits_by_fam = defaultdict(lambda: defaultdict(set))

    for r in records:
        fam = r.get("ip_version")
        svc = r.get("service")
        kind = r.get("kind")
        by_svc_fam[svc][fam].append(r)
        if kind == "egress" and r.get("status") == "ip_observed" and r.get("observed_ip"):
            exits_by_fam[fam].add(r["observed_ip"])
        elif kind == "registry" and r.get("country") and fam not in reg_country:
            reg_country[fam] = r["country"]
        elif kind == "geoip":
            geo_rows[svc][fam].append(r)
        elif kind == "cdn":
            cdn_rows[svc][fam].append(r)
        elif kind == "ip_reputation":
            rep_rows[(fam, r.get("queried_ip"))].append(r)
        for k, v in (r.get("ip_traits") or {}).items():
            traits_by_fam[fam][k].add(v)

    # 1. Weighted Consensus Verdict (Platforms + GeoIP equal group weight)
    plat_votes = Counter()
    geo_votes = Counter()
    plat_ids = {s for s, _ in PLATFORM_ORDER}
    geo_ids = {s for s, _ in GEOIP_ORDER}
    for svc in plat_ids:
        for fam in view_fams:
            countries = {r["country"] for r in by_svc_fam[svc].get(fam, []) if r["kind"] == "service_region" and r.get("country")}
            if len(countries) == 1:
                plat_votes[next(iter(countries))] += 1
    for svc in geo_ids:
        for fam in view_fams:
            countries = {r["country"] for r in geo_rows[svc].get(fam, []) if r.get("country")}
            if len(countries) == 1:
                geo_votes[next(iter(countries))] += 1

    weights = Counter()
    p_tot = sum(plat_votes.values())
    g_tot = sum(geo_votes.values())
    if p_tot and g_tot:
        for cc, cnt in plat_votes.items():
            weights[cc] += cnt * g_tot
        for cc, cnt in geo_votes.items():
            weights[cc] += cnt * p_tot
    elif p_tot:
        weights.update(plat_votes)
    elif g_tot:
        weights.update(geo_votes)

    verdict = ""
    tied = []
    if weights:
        top_w = max(weights.values())
        leaders = sorted(cc for cc, w in weights.items() if w == top_w)
        if len(leaders) == 1:
            verdict = leaders[0]
        else:
            tied = leaders
    verdict_set = {verdict} if verdict else set(tied)

    # 2. Build Platforms, AI, Availability, GeoIP, Attention & Health metrics
    cell_w = 8 if emoji else 6
    name_w = 17 if width >= 76 else max(12, min(20, width - 8 - cell_w * len(view_fams)))
    if len(view_fams) == 1:
        name_w = max(name_w, 19 if width >= 76 else 14)

    def _hdr_line(nw, cw):
        line = ansi_pad(paint(t("Сервис", "Service"), "90"), nw)
        for fam in view_fams:
            line += ansi_pad(paint(f"IPv{fam}", "90"), cw)
        return line.rstrip()

    attention_items = []  # (service_label, fam, cell_text, reason_text, severity)
    checks_total = 0
    checks_normal = 0

    # Platforms lines
    plat_lines = []
    for svc, label in PLATFORM_ORDER:
        if svc not in by_svc_fam:
            continue
        row_str = ansi_pad(label, name_w)
        any_bad = False
        svc_counted = False
        for fam in view_fams:
            cell_txt, val, state = _platform_cell(by_svc_fam[svc].get(fam, []), verdict_set, emoji)
            row_str += ansi_pad(cell_txt, cell_w)
            if state != "no_ipv6":
                svc_counted = True
            if state in ("diff", "conflict"):
                any_bad = True
                attention_items.append((label, fam, cell_txt, t("другая страна", "different country"), 0))
            elif state == "google_zz":
                any_bad = True
                attention_items.append((label, fam, cell_txt, t("регион не определён (ZZ)", "unrecognized region (ZZ)"), 0))
            elif state in ("unknown", "challenge", "missing"):
                any_bad = True
                why = t("капча / защита", "challenge") if state == "challenge" else t("нет маркера региона", "no region marker")
                attention_items.append((label, fam, cell_txt, why, 1))
        plat_lines.append(row_str.rstrip())
        if svc_counted:
            checks_total += 1
            if not any_bad:
                checks_normal += 1

    # AI lines
    ai_lines = []
    for svc, label in AI_ORDER:
        rows_for_svc = by_svc_fam.get(svc)
        # Fallback: if gemini_web_support wasn't emitted (e.g. offline fixture), use gemini/web
        if not rows_for_svc and svc == "gemini_web_support" and "gemini" in by_svc_fam:
            rows_for_svc = {f: [r for r in rs if r["kind"] == "availability"] for f, rs in by_svc_fam["gemini"].items()}
        if not rows_for_svc and svc == "gemini_api_support" and "gemini_api" in by_svc_fam:
            rows_for_svc = by_svc_fam["gemini_api"]
        if not rows_for_svc or not any(rows_for_svc.values()):
            continue
        row_str = ansi_pad(label, name_w)
        any_bad = False
        svc_counted = False
        for fam in view_fams:
            cell_txt, state = _ai_cell(rows_for_svc.get(fam, []))
            row_str += ansi_pad(cell_txt, cell_w)
            if state != "no_ipv6":
                svc_counted = True
            if state in ("region_blocked", "ip_blocked", "unknown"):
                any_bad = True
                if state == "unknown":
                    attention_items.append((label, fam, cell_txt, t("нет ответа API", "no API response"), 1))
        ai_lines.append(row_str.rstrip())
        if svc_counted:
            checks_total += 1
            if not any_bad:
                checks_normal += 1

    # Availability lines
    avail_lines = []
    avail_nw = 19 if width >= 76 else max(14, width - 8 - cell_w * len(view_fams))
    for svc, label in AVAILABILITY_ORDER:
        if svc not in by_svc_fam:
            continue
        disp_label = f"{label} {yt_lang.upper()}" if svc == "youtube_noads" else label
        row_str = ansi_pad(disp_label, avail_nw)
        any_bad = False
        svc_counted = False
        for fam in view_fams:
            cell_txt, state = _avail_cell(svc, by_svc_fam[svc].get(fam, []))
            row_str += ansi_pad(cell_txt, cell_w)
            if state not in ("no_ipv6", "video_ads"):
                svc_counted = True
            if state in ("region_blocked", "ip_blocked", "unknown"):
                any_bad = True
        avail_lines.append(row_str.rstrip())
        if svc_counted:
            checks_total += 1
            if not any_bad:
                checks_normal += 1

    # GeoIP consensus & deviations
    geo_ref = verdict or (geo_votes.most_common(1)[0][0] if geo_votes else "")
    geo_agree = 0
    geo_total = 0
    geo_limited = False
    geo_devs = defaultdict(list)  # (cc, fam) -> [labels]
    geo_all_lines = []
    geo_nw = 17 if width >= 76 else 14
    for svc, label in GEOIP_ORDER:
        if svc not in geo_rows:
            continue
        svc_fams = geo_rows[svc]
        all_lim = all(all(r.get("error") == "daily_limit" for r in svc_fams.get(f, [])) for f in view_fams if svc_fams.get(f))
        if all_lim and any(svc_fams.get(f) for f in view_fams):
            geo_limited = True
            geo_all_lines.append(ansi_pad(label, geo_nw) + "".join(ansi_pad(paint("limit", "90"), cell_w) for _ in view_fams))
            continue
        geo_total += 1
        found_ccs = []
        row_str = ansi_pad(label, geo_nw)
        for fam in view_fams:
            ccs = sorted({r["country"] for r in svc_fams.get(fam, []) if r.get("country")})
            if ccs:
                cc = ccs[0]
                found_ccs.append(cc)
                col = "1" if (not geo_ref or cc == geo_ref) else "1;33"
                row_str += ansi_pad(paint(_cc_label(cc, emoji), col), cell_w)
                if geo_ref and cc != geo_ref:
                    geo_devs[(cc, fam)].append(label)
            else:
                lim = any(r.get("error") == "daily_limit" for r in svc_fams.get(fam, []))
                row_str += ansi_pad(paint("limit" if lim else "?", "90"), cell_w)
        geo_all_lines.append(row_str.rstrip())
        if found_ccs and geo_ref and all(c == geo_ref for c in found_ccs):
            geo_agree += 1
        checks_total += 1
        if found_ccs and (not geo_ref or all(c == geo_ref for c in found_ccs)):
            checks_normal += 1

    # Health colors
    pct = (checks_normal * 100 // checks_total) if checks_total else 100
    if pct >= 85:
        badge_col, bar_col = "1;30;46", "36"
    elif pct >= 65:
        badge_col, bar_col = "1;30;43", "33"
    else:
        badge_col, bar_col = "1;30;41", "31"

    output = []
    if notes_top:
        output.extend(notes_top)

    # 3. Header & Verdict Accent Bar Block (┃)
    hdr_lines = []
    if ipregion_mode:
        hdr_lines.append(paint("VPS Audit · IPRegion", "1;36") + paint("  v1.0.0", "90"))
        hdr_lines.append("")
    for fam in view_fams:
        ips = sorted(exits_by_fam.get(fam, set()))
        if not ips and host_meta.get(f"ipv{fam}"):
            ips = [host_meta[f"ipv{fam}"]]
        if not ips:
            continue
        disp_ip = ", ".join(mask_ip_addr(x) if mask_ip else x for x in ips)
        asn = host_meta.get(f"asn_{fam}") or ""
        org = host_meta.get(f"org_{fam}") or ""
        net_str = (f"AS{asn}" if asn and str(asn).isdigit() else "") + (f" {org}" if org else "")
        reg = reg_country.get(fam) or host_meta.get(f"rdap_country_{fam}") or ""
        reg_part = (paint(t("реестр ", "registered in "), "90") + paint(_cc_label(reg, emoji), "1")) if reg and reg != "unknown" else ""
        parts = [paint(f"IPv{fam}", "90"), paint(disp_ip, "1")]
        if net_str.strip():
            parts.append(net_str.strip())
        if reg_part:
            parts.append(reg_part)
        hdr_lines.append("  ".join(parts))

    if verdict or tied:
        if hdr_lines:
            hdr_lines.append("")
        leaders = [verdict] if verdict else tied
        note = t("большинство сервисов", "seen by most services") if verdict else t("мнения разделились", "services split evenly")
        for idx, cc in enumerate(leaders):
            badge = paint(f" {cc} ", badge_col)
            cname = paint(_cname(cc, lang), "1")
            tail = ("  " + paint(note, "90")) if idx == 0 else ""
            hdr_lines.append(f"{badge}  {cname}{tail}")
    if checks_total:
        bar_w = max(10, min(46, width - 28))
        bar = progress_bar(checks_normal, checks_total, bar_w, color=bar_col)
        passed_txt = t("проверок в норме", "checks passed")
        hdr_lines.append(f"{bar}  {paint(f'{checks_normal}/{checks_total} {passed_txt}', '90')}")

    if hdr_lines:
        output.extend(bar_block(hdr_lines, width=width, color=bar_col))
        output.append("")

    # 4. Attention Card
    if show_attention and attention_items:
        # Group by (service, reason) across IPv4/IPv6
        merged = defaultdict(list)
        for svc_lbl, fam, cell_txt, reason, sev in attention_items:
            merged[(svc_lbl, reason, sev)].append((fam, cell_txt))
        # Collapse 3+ services with identical (reason, fams)
        by_reason = defaultdict(list)
        for (svc_lbl, reason, sev), fam_cells in merged.items():
            fams_key = tuple(sorted(f for f, _ in fam_cells))
            by_reason[(reason, fams_key, sev)].append((svc_lbl, fam_cells[0][1]))

        att_lines = [_hdr_line(19, cell_w) + "  " + paint(t("Причина", "Issue"), "90")]
        for (reason, fams_key, _sev), entries in sorted(by_reason.items(), key=lambda x: (len(x[1]) >= 3, x[0][2])):
            if len(entries) >= 3:
                lbl = paint(f"{len(entries)} " + t("сервисов", "services"), "1")
                cell = entries[0][1]
                row = ansi_pad(lbl, 19)
                for fam in view_fams:
                    row += ansi_pad(cell if fam in fams_key else paint("·", "90"), cell_w)
                att_lines.append(f"{row}  {reason}:")
                svc_list = ", ".join(s for s, _ in entries)
                for chunk in wrap_cell(svc_list, max(12, width - 8))[:2]:
                    att_lines.append("  " + paint(chunk, "90"))
            else:
                for svc_lbl, cell in entries:
                    row = ansi_pad(paint(svc_lbl, "1"), 19)
                    for fam in view_fams:
                        row += ansi_pad(cell if fam in fams_key else paint("·", "90"), cell_w)
                    att_lines.append(f"{row}  {reason}")
        output.extend(render_card(_group_icon("attention", emoji) + t("Внимание", "Attention"), att_lines, width=width, title_color="1;33"))
        output.append("")

    # 5. Paired Platforms + AI Cards
    p_hdr = _hdr_line(name_w, cell_w)
    if plat_lines and ai_lines:
        output.extend(render_card_pair(
            (_group_icon("platforms", emoji) + t("Платформы", "Platforms"), [p_hdr] + plat_lines, "1;36", ""),
            (_group_icon("ai", emoji) + t("AI сервисы", "AI"), [p_hdr] + ai_lines, "1;36", ""),
            width=width,
        ))
        output.append("")
    elif plat_lines:
        inner = max(20, width - 4)
        output.extend(render_card(_group_icon("platforms", emoji) + t("Платформы", "Platforms"), _split_two_columns(plat_lines, inner, p_hdr), width=width))
        output.append("")
    elif ai_lines:
        inner = max(20, width - 4)
        output.extend(render_card(_group_icon("ai", emoji) + t("AI сервисы", "AI"), _split_two_columns(ai_lines, inner, p_hdr), width=width))
        output.append("")

    # 6. Availability Card (2-column split)
    if avail_lines:
        inner = max(20, width - 4)
        a_hdr = _hdr_line(avail_nw, cell_w)
        output.extend(render_card(_group_icon("availability", emoji) + t("Доступность", "Availability"), _split_two_columns(avail_lines, inner, a_hdr), width=width))
        output.append("")

    # 7. Extended Regional Media Card (when --services=all)
    media_lines = []
    media_nw = 16 if width >= 76 else 14
    for svc, label in MEDIA_EXT_ORDER:
        if svc not in by_svc_fam:
            continue
        has_signal = any(
            (r["kind"] in ("service_region", "storefront_region", "service_edge_geo") and r.get("country"))
            for fam in view_fams for r in by_svc_fam[svc].get(fam, [])
        )
        if not has_signal and not verbose:
            continue
        row_str = ansi_pad(label, media_nw)
        for fam in view_fams:
            cell_txt, _, _ = _platform_cell(by_svc_fam[svc].get(fam, []), verdict_set, emoji)
            row_str += ansi_pad(cell_txt, cell_w)
        media_lines.append(row_str.rstrip())
    if media_lines:
        inner = max(20, width - 4)
        m_hdr = _hdr_line(media_nw, cell_w)
        output.extend(render_card(_group_icon("media", emoji) + t("Региональные медиа", "Regional Media"), _split_two_columns(media_lines, inner, m_hdr), width=width))
        output.append("")

    # 8. GeoIP Consensus Card
    if geo_total or geo_limited:
        inner = max(20, width - 4)
        summary = paint(_cc_label(geo_ref, emoji), "1") + " " + paint(f"{geo_agree}/{geo_total}", "90")
        g_lines = [progress_bar(geo_agree, max(geo_total, 1), max(10, inner), color="36")]
        if geoip_breakdown or verbose:
            g_lines.extend(_split_two_columns(geo_all_lines, inner, _hdr_line(geo_nw, cell_w)))
        else:
            if geo_devs:
                for (cc, fam), names in sorted(geo_devs.items()):
                    fam_tag = paint(f"v{fam}", "90") if len(view_fams) > 1 else ""
                    left_part = ansi_pad(paint(_cc_label(cc, emoji), "1;33"), cell_w + 1) + ", ".join(names)
                    g_lines.append(f"{left_part}  {fam_tag}".rstrip())
            elif geo_agree == geo_total and geo_total > 0:
                ok_prefix = "✅ " if emoji else "✓ "
                g_lines.append(paint(ok_prefix + t("Все базы GeoIP согласны", "Every GeoIP database agrees"), "1;32"))
            if geo_limited:
                g_lines.append(paint(t("MaxMind: дневной лимит исчерпан", "MaxMind daily limit used up"), "90"))
        output.extend(render_card(_group_icon("geoip", emoji) + "GeoIP", g_lines, width=width, summary=summary))
        output.append("")

    # 9. IP Reputation & Traits Card
    rep_lines = []
    for (fam, addr), rlist in sorted(rep_rows.items()):
        if fam not in view_fams or not addr:
            continue
        best = next((r for r in rlist if r.get("status") == "reputation_observed"), None)
        disp_addr = mask_ip_addr(addr) if mask_ip else addr
        if best:
            pname = {"netcoffee": "Net.Coffee", "ipnet": "ipnet.coffee", "ipquery": "IPQuery"}.get(best["service"], best["service"])
            sc = best.get("trust_score")
            sc_col = "1;32" if sc >= 75 else "1;33" if sc >= 45 else "1;31"
            detail = paint(f"{sc:g}/100", sc_col) + f" · {pname}"
            if best.get("reputation_type"):
                detail += f" · {best['reputation_type']}"
            if best.get("ai_services"):
                detail += paint(f" · AI ({len(best['ai_services'])})", "90")
            rep_lines.append(f"{paint(f'IPv{fam}', '90')}  {detail}  {paint(disp_addr, '90')}")
        else:
            rep_lines.append(f"{paint(f'IPv{fam}', '90')}  {paint(t('— нет оценки', '— no score'), '33')}  {paint(disp_addr, '90')}")
    for fam in view_fams:
        if traits_by_fam.get(fam):
            t_parts = []
            for k, vals in sorted(traits_by_fam[fam].items()):
                if vals == {True}:
                    t_parts.append(paint(k + " +", "33" if k in ("vpn", "proxy", "tor", "abuser") else "36"))
                elif vals == {False}:
                    t_parts.append(paint(k + " −", "90"))
                else:
                    t_parts.append(paint(k + " ?", "33"))
            rep_lines.append(f"{paint(f'IPv{fam}', '90')}  " + " · ".join(t_parts))
    if rep_lines:
        output.extend(render_card(_group_icon("reputation", emoji) + t("Репутация IP", "IP Reputation"), rep_lines, width=width))
        output.append("")

    # 10. CDN Edge Block (┃)
    cdn_block = []
    for svc, label in CDN_ORDER:
        if svc not in cdn_rows:
            continue
        row = ansi_pad(label, 14)
        nodes = []
        for fam in view_fams:
            rs = cdn_rows[svc].get(fam, [])
            ec = next((r.get("edge_country") for r in rs if r.get("edge_country")), None)
            nd = next((r.get("node") or r.get("iata") for r in rs if r.get("node") or r.get("iata")), None)
            row += ansi_pad(paint(_cc_label(ec, emoji), "1") if ec else paint("?", "90"), cell_w)
            nodes.append(paint(nd, "1") if nd else paint("?", "90"))
        cdn_block.append(row + "  " + paint(" · ", "90").join(nodes))
    if cdn_block:
        cdn_hdr = ansi_pad(paint(t("Сервис", "Service"), "90"), 14) + "".join(ansi_pad(paint(f"IPv{f}", "90"), cell_w) for f in view_fams) + "  " + paint(t("Узел", "Node"), "90")
        output.extend(bar_block([paint(_group_icon("cdn", emoji) + "CDN", "1;36"), cdn_hdr] + cdn_block, width=width, color="36"))
        output.append("")

    # 11. Legend
    sep = paint(" · ", "90")
    legend = sep.join([
        paint("✓", "1;32") + " " + paint(t("доступно", "available"), "90"),
        paint("✕", "1;31") + " " + paint(t("блок региона", "region blocked"), "90"),
        paint("⊘", "1;31") + " " + paint(t("блок IP", "IP blocked"), "90"),
        paint("○", "36") + " " + paint(t("edge/витрина", "edge/storefront"), "90"),
        paint("?", "90") + " " + paint(t("неизвестно", "unknown"), "90"),
    ])
    output.extend(ansi_fit_lines([legend], width))
    return output

def main():
    probe_path, width_s, color_s, lang, verbose_s, emoji_s, mask_s, geo_bd_s, att_s, fams_s, meta_json, yt_lang, ipreg_s = sys.argv[1:14]
    records = []
    with open(probe_path, encoding="utf-8") as fp:
        for line in fp:
            line = line.strip()
            if line:
                records.append(json.loads(line))
    fams = [int(x) for x in fams_s.split() if x.isdigit()] or [4]
    meta = json.loads(meta_json) if meta_json else {}
    lines = render_dashboard(
        records, width=int(width_s), color=(color_s == "1"), lang=lang,
        verbose=(verbose_s == "1"), emoji=(emoji_s == "1"), mask_ip=(mask_s == "1"),
        geoip_breakdown=(geo_bd_s == "1"), show_attention=(att_s == "1"),
        requested_families=fams, host_meta=meta, yt_lang=yt_lang, ipregion_mode=(ipreg_s == "1"),
    )
    for ln in lines:
        print(ln, flush=True)
    if verbose_s == "1" and records:
        print()
        headers = ["Сервис · метод" if lang == "ru" else "Service · method"] + [f"IPv{f}" for f in fams]
        ideal = [28] + [24] * len(fams)
        minimum = [14] + [12] * len(fams)
        tbl = Table(headers, ideal, minimum, width=int(width_s), compact=False)
        tbl.start()
        grouped = defaultdict(dict)
        for r in records:
            if r["kind"] == "service_edge_geo" and r.get("error") in ("own_region_observed", "service_no_http_response"):
                continue
            key = f"{r['label']} · {r['method']}"
            grouped[key][r["ip_version"]] = r
        for key, fmap in grouped.items():
            cells = [key]
            for f in fams:
                r = fmap.get(f)
                if not r:
                    cells.append(("—", "90"))
                    continue
                val = r.get("country") or r.get("edge_country") or r.get("node") or r.get("observed_ip") or r.get("status")
                if mask_s == "1" and r.get("observed_ip") and val == r.get("observed_ip"):
                    val = mask_ip_addr(val)
                parts = [str(val or "—")]
                if r.get("http_status"):
                    parts.append(str(r["http_status"]))
                if r.get("latency_ms") is not None:
                    parts.append(f"{r['latency_ms']} ms")
                if r.get("error"):
                    parts.append(str(r["error"]))
                col = "32" if r.get("country") or r.get("feature_verified") else ("31" if r.get("status") in ("region_rejected", "ip_blocked") else "33")
                cells.append((" · ".join(parts), col))
            tbl.row(cells)
        tbl.finish()

if __name__ == "__main__":
    main()
