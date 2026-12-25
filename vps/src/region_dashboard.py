"""VPS Audit 2026 — Own-Style Full-Catalog Diagnostics & Region Dashboard."""
import ipaddress
import json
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

GOOGLE_SERVICES = {
    "google", "google_terms", "google_search", "google_play", "google_maps",
    "gemini", "gemini_web_support", "gemini_api_support", "gemini_api",
    "aistudio", "notebooklm",
    "youtube", "youtube_premium", "youtube_noads", "youtube_music",
    "gmail", "google_drive", "google_news", "google_shopping", "google_translate",
}

AI_WEB_ORDER = [
    ("chatgpt", "ChatGPT"), ("claude", "Claude"), ("sora", "Sora"),
    ("grok", "Grok"), ("copilot", "Copilot"), ("perplexity", "Perplexity"),
    ("deepseek", "DeepSeek"), ("mistral", "Le Chat"), ("cursor", "Cursor"),
    ("windsurf", "Windsurf"), ("midjourney", "Midjourney"), ("elevenlabs", "ElevenLabs"),
    ("suno", "Suno"), ("runway", "Runway"), ("manus", "Manus"),
    ("v0", "v0"), ("lovable", "Lovable"), ("character_ai", "Character.AI"),
    ("huggingface", "Hugging Face"), ("poe", "Poe"), ("meta_ai", "Meta AI"),
    ("qwen", "Qwen"), ("kimi", "Kimi"), ("glm", "GLM"),
    ("minimax", "MiniMax"), ("doubao", "Doubao"),
]
AI_API_ORDER = [
    ("openai_api", "OpenAI"), ("anthropic_api", "Anthropic"), ("grok_api", "Grok"),
    ("openrouter_api", "OpenRouter"), ("groq_api", "Groq"), ("together_api", "Together"),
    ("fireworks_api", "Fireworks"), ("cohere_api", "Cohere"), ("cerebras_api", "Cerebras"),
    ("replicate_api", "Replicate"), ("deepseek_api", "DeepSeek"), ("mistral_api", "Mistral"),
    ("perplexity_api", "Perplexity"), ("hf_api", "Hugging Face"), ("elevenlabs_api", "ElevenLabs"),
    ("nvidia_api", "NVIDIA NIM"), ("sambanova_api", "SambaNova"), ("github_copilot_api", "GitHub Copilot"),
    ("cursor_api", "Cursor"), ("qwen_api", "Qwen"), ("qwen_cn", "Qwen CN"),
    ("kimi_api", "Kimi"), ("kimi_cn", "Kimi CN"), ("glm_api", "GLM"),
    ("glm_cn", "GLM CN"), ("minimax_api", "MiniMax"), ("minimax_cn", "MiniMax CN"),
    ("doubao_api", "Doubao"), ("siliconflow_api", "SiliconFlow"),
]
AI_ALL_SET = {s for s, _ in AI_WEB_ORDER + AI_API_ORDER}

CORE_PLATFORM_ORDER = [
    ("netflix", "Netflix"), ("spotify", "Spotify"), ("spotify_signup", "Spotify Signup"),
    ("disney", "Disney+"), ("twitch", "Twitch"), ("primevideo", "Prime Video"),
    ("max", "HBO Max"), ("apple", "Apple"), ("apple_tv", "Apple TV"),
    ("paramount", "Paramount+"), ("deezer", "Deezer"), ("discovery", "Discovery+"),
    ("bilibili", "Bilibili"), ("tiktok", "TikTok"), ("instagram", "Instagram"),
    ("facebook", "Facebook"), ("x", "X"), ("telegram", "Telegram Web"),
    ("discord", "Discord"), ("reddit", "Reddit"), ("reddit_guest", "Reddit Guest"),
    ("steam", "Steam"), ("playstation", "PlayStation"), ("microsoft", "Microsoft"),
    ("bing", "Bing"), ("github", "GitHub"), ("jetbrains", "JetBrains"),
    ("ookla", "Ookla"), ("amazon", "Amazon"),
]
CORE_PLATFORM_SET = {s for s, _ in CORE_PLATFORM_ORDER}

GEOIP_ORDER = [
    ("maxmind", "MaxMind"), ("ipinfo", "ipinfo.io"), ("cloudflare_geo", "Cloudflare"),
    ("ipregistry", "ipregistry.co"), ("ipapi_co", "ipapi.co"), ("ifconfig_geo", "ifconfig.co"),
    ("ip2location", "ip2location.io"), ("country_is", "country.is"), ("geoapify", "geoapify.com"),
    ("geojs", "geojs.io"), ("ipbase", "ipbase.com"), ("ipquery", "ipquery.io"),
    ("ipwho", "ipwho.is"), ("ipapi_demo", "ip-api.com"), ("ipapi_is", "ipapi.is"),
]
REGISTRY_ORDER = [
    ("ripe", "RIPEstat"), ("rdap", "RDAP"),
]
CDN_ORDER = [
    ("cloudflare_cdn", "Cloudflare CDN"),
    ("youtube_cdn", "YouTube CDN"),
    ("netflix_cdn", "Netflix CDN"),
]
EGRESS_LABELS = {
    "ipify": "ipify", "cloudflare_exit": "Cloudflare",
    "ifconfig": "ifconfig.co", "ipinfo_exit": "IPinfo",
}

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
    return ":".join(short) + "::*"

def _cname(code, lang):
    if not code:
        return ""
    return _NAMES_RU.get(code, _NAMES_EN.get(code, code)) if lang == "ru" else _NAMES_EN.get(code, code)

def _cc_label(code, flags):
    if not code:
        return "?"
    if flags:
        fl = format_flag(code)
        if fl:
            return f"{fl} {code}"
    return code

def _split_two_columns(rows, inner_width, header_line=None, gap=3):
    if not rows:
        return []
    max_w = max(visible_width(r) for r in rows)
    if header_line:
        max_w = max(max_w, visible_width(header_line))
    if inner_width < max_w * 2 + gap or len(rows) < 2:
        return ([header_line] + rows) if header_line else list(rows)
    col_w = (inner_width - gap) // 2
    mid = (len(rows) + 1) // 2
    left = rows[:mid]
    right = rows[mid:]
    out = []
    if header_line:
        out.append(ansi_pad(header_line, col_w) + (" " * gap) + header_line)
    for i in range(mid):
        l_row = ansi_pad(left[i], col_w)
        r_row = right[i] if i < len(right) else ""
        out.append(l_row + (" " * gap) + r_row if r_row else l_row.rstrip())
    return out

def _ansi_clip(text, max_w):
    text = str(text)
    if max_w < 1:
        return ""
    if visible_width(text) <= max_w:
        return text
    if max_w == 1:
        return "…"
    budget = max_w - 1
    out = []
    used = 0
    has_ansi = False
    i = 0
    n = len(text)
    while i < n:
        if text[i] == "\x1b":
            m = ANSI_RE.match(text, i)
            if m:
                out.append(m.group(0))
                has_ansi = True
                i = m.end()
                continue
        cp = ord(text[i])
        step = 2 if (0x1F1E6 <= cp <= 0x1F1FF and i + 1 < n and 0x1F1E6 <= ord(text[i + 1]) <= 0x1F1FF) else 1
        piece = text[i:i + step]
        pw = visible_width(piece)
        if used + pw > budget:
            break
        out.append(piece)
        used += pw
        i += step
    return "".join(out).rstrip() + "…" + ("\033[0m" if has_ansi else "")

def _format_table(headers, rows, inner_width, allow_two_col=False, sep="  "):
    if not rows:
        return []
    ncols = len(headers)
    sep_w = visible_width(sep) * max(0, ncols - 1)
    col_w = [
        max([visible_width(headers[j])] + [visible_width(r[j]) for r in rows])
        for j in range(ncols)
    ]
    while sum(col_w) + sep_w > inner_width:
        candidates = [j for j in range(ncols) if col_w[j] > 6]
        if not candidates:
            candidates = [j for j in range(ncols) if col_w[j] > 3]
        if not candidates:
            break
        widest = max(candidates, key=lambda j: col_w[j])
        col_w[widest] -= 1
    has_hdr = any(str(h).strip() for h in headers)
    hdr_str = None
    if has_hdr:
        hdr_parts = []
        for j, h in enumerate(headers):
            clipped = paint(_ansi_clip(h, col_w[j]), "90")
            hdr_parts.append(ansi_pad(clipped, col_w[j]) if j < ncols - 1 else clipped)
        hdr_str = sep.join(hdr_parts).rstrip()
    formatted = []
    for r in rows:
        parts = []
        for j in range(ncols):
            clipped = _ansi_clip(r[j], col_w[j])
            parts.append(ansi_pad(clipped, col_w[j]) if j < ncols - 1 else clipped)
        formatted.append(sep.join(parts).rstrip())
    if allow_two_col and len(formatted) >= 4:
        return _split_two_columns(formatted, inner_width, hdr_str)
    return ([hdr_str] + formatted) if hdr_str else formatted

def _count_services_label(n, lang):
    if lang != "ru":
        return f"{n} " + ("service" if n == 1 else "services")
    rem100 = n % 100
    rem10 = n % 10
    if 11 <= rem100 <= 14:
        word = "сервисов"
    elif rem10 == 1:
        word = "сервис"
    elif 2 <= rem10 <= 4:
        word = "сервиса"
    else:
        word = "сервисов"
    return f"{n} {word}"

def _avail_tag(avail_rows, lang):
    if not avail_rows:
        return "", None, ""
    states = {r.get("status") for r in avail_rows}
    errs = {r.get("error") for r in avail_rows if r.get("error")}
    codes = sorted({r.get("http_status") for r in avail_rows if r.get("http_status")})
    t = (lambda ru, en: ru if lang == "ru" else en)
    if "region_rejected" in states:
        if "video_ads" in errs:
            return paint("✕ " + t("реклама", "ads"), "1;31"), "region_rejected", t("есть реклама", "video ads shown")
        return paint("✕ " + t("регион", "region"), "1;31"), "region_rejected", t("ограничено по региону", "region restricted")
    if "ip_blocked" in states:
        return paint("⊘ " + t("блок IP", "IP block"), "1;31"), "ip_blocked", t("заблокировано по IP", "blocked by IP")
    if any(r.get("feature_verified") for r in avail_rows):
        return paint("✓", "1;32"), "ok", ""
    if "auth_required" in states:
        c_str = f" {codes[0]}" if codes else ""
        return paint("✓" + c_str, "1;32"), "ok", ""
    if "http_reachable" in states:
        c_str = str(codes[0]) if codes else "200"
        return paint(f"✓ {c_str}", "32"), "ok", ""
    if "challenge" in errs:
        return paint("⚡ WAF", "1;33"), "challenge", t("антибот / капча", "challenge / captcha")
    if any(r.get("no_ipv6") for r in avail_rows):
        return paint("— no v6", "90"), "no_ipv6", t("нет IPv6", "no IPv6")
    if codes:
        return paint(f"— {codes[0]}", "33"), "http_err", f"HTTP {codes[0]}"
    return paint("—", "90"), "unknown", ""

def _service_cell(rows, verdict_set, flags, lang, show_city=False):
    """Render minimalist combined region + HTTP/API availability cell."""
    if not rows:
        return paint("—", "90"), "unknown", ""
    t = (lambda ru, en: ru if lang == "ru" else en)
    own = sorted({r["country"] for r in rows if r["kind"] == "service_region" and r.get("country")})
    cities = sorted({r["city"] for r in rows if r["kind"] == "service_region" and r.get("city")})
    raw_markers = sorted({r["raw_marker"] for r in rows if r.get("raw_marker")})
    shop = sorted({r["country"] for r in rows if r["kind"] == "storefront_region" and r.get("country")})
    edge = sorted({r["country"] for r in rows if r["kind"] == "service_edge_geo" and r.get("country")})
    avail = [r for r in rows if r["kind"] == "availability"]
    errs = {r.get("error") for r in rows if r.get("error")}
    zz = any(r.get("unrecognized_region") == "ZZ" for r in rows)
    suffix = "*" if any(not r.get("family_verified", True) for r in rows) else ""

    avail_txt, avail_kind, avail_reason = _avail_tag(avail, lang)

    if own:
        cc = own[0] if len(own) == 1 else "/".join(own[:2])
        col = "1;32" if (not verdict_set or (len(own) == 1 and own[0] in verdict_set)) else "1;33"
        base = paint(_cc_label(own[0], flags) if len(own) == 1 else cc, col) + suffix
        if show_city and cities:
            base += paint(f" · {cities[0]}", "90")
        elif raw_markers:
            base += paint(f" ({raw_markers[0]})", "90")
        if "region_rejected_location" in errs or avail_kind == "region_rejected":
            return f"{base} · " + paint("✕ " + t("регион", "region"), "1;31"), "region_rejected", t("ограничено по региону", "region restricted")
        if avail_kind == "ip_blocked":
            return f"{base} · " + paint("⊘ " + t("блок IP", "IP block"), "1;31"), "ip_blocked", t("заблокировано по IP", "blocked by IP")
        if len(own) > 1:
            return base, "diff", t("противоречивые маркеры", "conflicting markers")
        if verdict_set and own[0] not in verdict_set:
            return base, "diff", t("другая страна", "different country")
        return base, "ok", ""

    if zz:
        zz_txt = paint("ZZ", "1;33") + suffix
        if avail_txt and avail_kind in ("ok", "region_rejected", "ip_blocked"):
            return f"{zz_txt} · {avail_txt}", "zz", t("регион не определён (ZZ)", "unrecognized region (ZZ)")
        return zz_txt, "zz", t("регион не определён (ZZ)", "unrecognized region (ZZ)")

    if shop:
        cc = shop[0]
        base = paint("○ " + _cc_label(cc, flags), "36") + suffix
        if avail_kind in ("region_rejected", "ip_blocked"):
            return f"{base} · {avail_txt}", avail_kind, avail_reason
        return base, "ok" if (not verdict_set or cc in verdict_set) else "diff", "" if (not verdict_set or cc in verdict_set) else t("другая страна (витрина)", "different storefront")

    if edge:
        cc = edge[0]
        base = paint("○ " + _cc_label(cc, flags), "36") + suffix
        if avail_txt and avail_kind in ("region_rejected", "ip_blocked", "ok", "challenge"):
            return f"{base} · {avail_txt}", avail_kind, avail_reason
        return base, "ok" if (not verdict_set or cc in verdict_set) else "diff", "" if (not verdict_set or cc in verdict_set) else t("другая страна (edge)", "different edge country")

    if "ip_blocked" in errs:
        return paint("⊘ " + t("блок IP", "IP block"), "1;31") + suffix, "ip_blocked", t("заблокировано по IP", "blocked by IP")

    if avail_txt:
        return avail_txt + suffix, avail_kind, avail_reason

    if "google_empty_location" in errs:
        return paint("— " + t("пусто", "empty"), "90"), "unknown", ""
    if "js_required" in errs:
        return paint("— JS", "90"), "unknown", ""
    if "challenge" in errs:
        return paint("⚡ WAF", "1;33"), "challenge", t("антибот / капча", "challenge / captcha")
    if any(r.get("no_ipv6") for r in rows):
        return paint("— no v6", "90"), "no_ipv6", t("нет IPv6", "no IPv6")
    codes = sorted({r.get("http_status") for r in rows if r.get("http_status")})
    if codes:
        return paint(f"— {codes[0]}", "33"), "http_err", f"HTTP {codes[0]}"
    return paint("?", "90"), "unknown", ""

def _method_cell(rows, verdict_set, flags, lang, show_city=False):
    """Render a single specific method (e.g., Gemini RPC vs Gemini HTML Alpha-3)."""
    if not rows:
        return paint("—", "90"), "unknown", ""
    return _service_cell(rows, verdict_set, flags, lang, show_city=show_city)

def render_dashboard(records, width=80, color=False, lang="ru", verbose=False, emoji=True,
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

    flags = bool(emoji)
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
    by_svc_meth_fam = defaultdict(lambda: defaultdict(list))
    svc_labels = {}
    exits_by_fam = defaultdict(lambda: defaultdict(list))
    reg_rows = defaultdict(lambda: defaultdict(list))
    geo_rows = defaultdict(lambda: defaultdict(list))
    cdn_rows = defaultdict(lambda: defaultdict(list))
    rep_rows = defaultdict(list)
    traits_by_fam = defaultdict(lambda: defaultdict(set))

    for r in records:
        fam = r.get("ip_version")
        svc = r.get("service")
        meth = r.get("method")
        kind = r.get("kind")
        if svc and r.get("label"):
            svc_labels.setdefault(svc, r["label"])
        by_svc_fam[svc][fam].append(r)
        by_svc_meth_fam[(svc, meth)][fam].append(r)
        if kind == "egress" and r.get("status") == "ip_observed" and r.get("observed_ip"):
            exits_by_fam[fam][r["observed_ip"]].append(EGRESS_LABELS.get(svc, r.get("label") or svc))
        elif kind == "registry":
            reg_rows[svc][fam].append(r)
        elif kind == "geoip":
            geo_rows[svc][fam].append(r)
        elif kind == "cdn":
            cdn_rows[svc][fam].append(r)
        elif kind == "ip_reputation":
            rep_rows[(fam, r.get("queried_ip"))].append(r)
        for k, v in (r.get("ip_traits") or {}).items():
            traits_by_fam[fam][k].add(v)

    # 1. Weighted Consensus Verdict (Own service markers + GeoIP equal group weight)
    plat_votes = Counter()
    geo_votes = Counter()
    for svc, fams in by_svc_fam.items():
        if svc in geo_rows or svc in reg_rows or svc in cdn_rows:
            continue
        for fam in view_fams:
            ccs = sorted({r["country"] for r in fams.get(fam, []) if r["kind"] == "service_region" and r.get("country")})
            if len(ccs) == 1:
                plat_votes[ccs[0]] += 1
    for svc, fams in geo_rows.items():
        for fam in view_fams:
            ccs = sorted({r["country"] for r in fams.get(fam, []) if r.get("country")})
            if len(ccs) == 1:
                geo_votes[ccs[0]] += 1

    scores = defaultdict(float)
    ptot = sum(plat_votes.values()) or 1
    gtot = sum(geo_votes.values()) or 1
    for cc, cnt in plat_votes.items():
        scores[cc] += cnt / ptot
    for cc, cnt in geo_votes.items():
        scores[cc] += cnt / gtot

    verdict = ""
    tied = []
    if scores:
        top_score = max(scores.values())
        leaders = sorted([cc for cc, sc in scores.items() if abs(sc - top_score) < 1e-6])
        if len(leaders) == 1:
            verdict = leaders[0]
        else:
            tied = leaders
    verdict_set = {verdict} if verdict else set(tied)

    inner = max(20, width - 4)
    svc_headers = [t("Сервис", "Service")] + [f"IPv{f}" for f in view_fams]

    attention_items = []
    regions_ok = 0
    http_ok = 0
    total_tracked = 0

    def _track(lbl, fam, cell_txt, kind, reason):
        nonlocal regions_ok, http_ok, total_tracked
        if kind == "unknown":
            return
        total_tracked += 1
        if kind == "ok":
            plain = strip_ansi(cell_txt).strip()
            if plain.startswith("✓"):
                http_ok += 1
            else:
                regions_ok += 1
        elif kind in ("zz", "region_rejected", "ip_blocked", "diff", "no_ipv6") and reason:
            sev = {"region_rejected": 0, "ip_blocked": 1, "zz": 2, "diff": 3, "no_ipv6": 4}.get(kind, 5)
            attention_items.append((lbl, fam, cell_txt, reason, sev))

    # 2. Build Google / Gemini / YouTube detailed card
    google_rows = []

    def _add_google_row(label, fam_getter, show_city=False):
        any_present = any(fam_getter(f) for f in view_fams)
        if not any_present:
            return
        cells = [label]
        for fam in view_fams:
            rs = fam_getter(fam)
            cell_txt, kind, reason = _method_cell(rs, verdict_set, flags, lang, show_city=show_city)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        google_rows.append(cells)

    _add_google_row("Google Accounts", lambda f: by_svc_meth_fam[("google", "accounts_region")].get(f, []))
    _add_google_row("Google Terms", lambda f: by_svc_meth_fam[("google_terms", "country_version")].get(f, []))
    _add_google_row("Google Search", lambda f: by_svc_fam["google_search"].get(f, []), show_city=True)
    _add_google_row("Google Play", lambda f: by_svc_meth_fam[("google_play", "footer")].get(f, []))
    _add_google_row("Google Maps", lambda f: by_svc_fam["google_maps"].get(f, []), show_city=True)
    _add_google_row("Gemini RPC (K4WWud)", lambda f: by_svc_meth_fam[("gemini", "rpc_location")].get(f, []), show_city=True)
    _add_google_row("Gemini HTML (Alpha-3)", lambda f: by_svc_meth_fam[("gemini", "html_alpha3")].get(f, []) + by_svc_meth_fam[("gemini", "web")].get(f, []))
    if "gemini_web_support" in by_svc_fam or "gemini_api_support" in by_svc_fam:
        cells = [t("Gemini списки", "Gemini Lists")]
        for fam in view_fams:
            w_rs = by_svc_fam["gemini_web_support"].get(fam, [])
            a_rs = by_svc_fam["gemini_api_support"].get(fam, [])
            parts = []
            if w_rs:
                ok_w = any(r.get("feature_verified") for r in w_rs)
                parts.append(paint("Web ✓" if ok_w else "Web ✕", "1;32" if ok_w else "1;31"))
            if a_rs:
                ok_a = any(r.get("feature_verified") for r in a_rs)
                parts.append(paint("API ✓" if ok_a else "API ✕", "1;32" if ok_a else "1;31"))
            cells.append(" · ".join(parts) if parts else paint("—", "90"))
        google_rows.append(cells)
    _add_google_row("Gemini API", lambda f: by_svc_fam["gemini_api"].get(f, []))
    _add_google_row("Google AI Studio", lambda f: by_svc_fam["aistudio"].get(f, []))
    _add_google_row("NotebookLM", lambda f: by_svc_fam["notebooklm"].get(f, []))
    _add_google_row("YouTube (JSON)", lambda f: by_svc_meth_fam[("youtube", "sw_data")].get(f, []))
    _add_google_row("YouTube (HTML)", lambda f: by_svc_meth_fam[("youtube", "html_region")].get(f, []))
    _add_google_row("YouTube Premium", lambda f: by_svc_fam["youtube_premium"].get(f, []))
    _add_google_row(f"YouTube No Ads ({yt_lang.upper()})", lambda f: by_svc_fam["youtube_noads"].get(f, []))
    _add_google_row("YouTube Music", lambda f: by_svc_fam["youtube_music"].get(f, []))
    for extra_g, extra_lbl in (
        ("gmail", "Gmail"), ("google_drive", "Google Drive"), ("google_news", "Google News"),
        ("google_shopping", "Google Shopping"), ("google_translate", "Google Translate"),
    ):
        _add_google_row(extra_lbl, lambda f, s=extra_g: by_svc_fam[s].get(f, []))

    # 3. Build AI Web/IDE/Creative and AI API cards separately
    ai_web_rows = []
    ai_web_ok = 0
    for svc, label in AI_WEB_ORDER:
        if svc not in by_svc_fam:
            continue
        cells = [label]
        row_ok = False
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
            if kind in ("ok", "diff"):
                row_ok = True
        if row_ok:
            ai_web_ok += 1
        ai_web_rows.append(cells)

    ai_api_rows = []
    ai_api_ok = 0
    for svc, label in AI_API_ORDER:
        if svc not in by_svc_fam:
            continue
        cells = [label]
        row_ok = False
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(f"{label} API", fam, cell_txt, kind, reason)
            if kind in ("ok", "diff"):
                row_ok = True
        if row_ok:
            ai_api_ok += 1
        ai_api_rows.append(cells)

    # 4. Build Core Platforms + ALL remaining services dynamically (zero lost services!)
    core_rows = []
    seen_rendered = set(GOOGLE_SERVICES) | AI_ALL_SET | set(geo_rows) | set(reg_rows) | set(cdn_rows) | set(EGRESS_LABELS) | {"netcoffee", "ipnet", "ipquery"}
    for svc, label in CORE_PLATFORM_ORDER:
        if svc not in by_svc_fam:
            continue
        seen_rendered.add(svc)
        cells = [label]
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        core_rows.append(cells)

    # Remaining services from CATALOG (every single regional media / extra service!)
    extra_svcs = sorted(
        (svc for svc in by_svc_fam if svc and svc not in seen_rendered),
        key=lambda s: (svc_labels.get(s, s).casefold(), s),
    )
    regional_rows = []
    for svc in extra_svcs:
        label = svc_labels.get(svc, svc)
        cells = [label]
        for fam in view_fams:
            cell_txt, kind, reason = _service_cell(by_svc_fam[svc].get(fam, []), verdict_set, flags, lang)
            cells.append(cell_txt)
            _track(label, fam, cell_txt, kind, reason)
        regional_rows.append(cells)

    # 5. GeoIP Consensus, Cities & Network Registries (RDAP / RIPEstat)
    geo_ref = verdict or (geo_votes.most_common(1)[0][0] if geo_votes else "")
    geo_agree = 0
    geo_total = 0
    geo_limited = False
    geo_devs = defaultdict(list)
    geo_cities = Counter()
    geo_all_rows = []
    for svc, label in GEOIP_ORDER:
        if svc not in geo_rows:
            continue
        svc_fams = geo_rows[svc]
        all_lim = all(all(r.get("error") == "daily_limit" for r in svc_fams.get(f, [])) for f in view_fams if svc_fams.get(f))
        if all_lim and any(svc_fams.get(f) for f in view_fams):
            geo_limited = True
            geo_all_rows.append([label] + [paint("limit", "90") for _ in view_fams])
            continue
        geo_total += 1
        found_ccs = []
        cells = [label]
        for fam in view_fams:
            rs = svc_fams.get(fam, [])
            ccs = sorted({r["country"] for r in rs if r.get("country")})
            cts = [r["city"] for r in rs if r.get("city")]
            for c_item in cts:
                geo_cities[c_item] += 1
            if ccs:
                cc = ccs[0]
                found_ccs.append(cc)
                col = "1;32" if (not geo_ref or cc == geo_ref) else "1;33"
                cell = paint(_cc_label(cc, flags), col)
                if cts and len(view_fams) == 1:
                    cell += paint(f" · {cts[0]}", "90")
                cells.append(cell)
                if geo_ref and cc != geo_ref:
                    geo_devs[(cc, fam)].append(label)
            else:
                lim = any(r.get("error") == "daily_limit" for r in rs)
                cells.append(paint("limit" if lim else "?", "90"))
        geo_all_rows.append(cells)
        if found_ccs and geo_ref and all(c == geo_ref for c in found_ccs):
            geo_agree += 1

    top_city = geo_cities.most_common(1)[0][0] if geo_cities else ""

    reg_table_rows = []
    reg_country = {}
    for svc, label in REGISTRY_ORDER:
        if svc not in reg_rows:
            continue
        cells = [label]
        for fam in view_fams:
            ccs = sorted({r["country"] for r in reg_rows[svc].get(fam, []) if r.get("country")})
            if ccs:
                reg_country.setdefault(fam, ccs[0])
                cells.append(paint(_cc_label(ccs[0], flags), "1"))
            else:
                cells.append(paint("—", "90"))
        reg_table_rows.append(cells)

    # 6. Output Assembly
    output = []
    if notes_top:
        output.extend(notes_top)

    # Header & Egress Routes Accent Block (┃)
    hdr_lines = []
    if ipregion_mode:
        hdr_lines.append(paint("VPS Audit · IPRegion", "1;36") + paint("  v1.1.0", "90"))
        hdr_lines.append("")
    multi_exit = False
    for fam in view_fams:
        ip_obs = exits_by_fam.get(fam, {})
        ips = sorted(ip_obs.keys())
        if not ips and host_meta.get(f"ipv{fam}") not in (None, "", "unavailable", "unknown"):
            ips = [host_meta[f"ipv{fam}"]]
        if not ips:
            continue
        if len(ips) > 1:
            multi_exit = True
        disp_ip = ", ".join(mask_ip_addr(x) if mask_ip else x for x in ips)
        asn = host_meta.get(f"asn_{fam}") or ""
        org = host_meta.get(f"org_{fam}") or ""
        net_str = (f"AS{asn}" if asn and str(asn).isdigit() else "") + (f" {org}" if org else "")
        reg = reg_country.get(fam) or host_meta.get(f"rdap_country_{fam}") or ""
        reg_part = (paint(t("реестр ", "registry "), "90") + paint(_cc_label(reg, flags), "1")) if reg and reg != "unknown" else ""
        parts = [paint(f"IPv{fam}", "90"), paint(disp_ip, "1")]
        if net_str.strip():
            parts.append(net_str.strip())
        if reg_part:
            parts.append(reg_part)
        hdr_lines.append("  ".join(parts))
        observers = sorted({src for srcs in ip_obs.values() for src in srcs})
        if observers:
            hdr_lines.append("  " + paint(t("выход: ", "egress: ") + " · ".join(observers), "90"))
    if multi_exit:
        hdr_lines.append(paint("! " + t("Обнаружено несколько исходящих IP", "Multiple egress IP addresses detected"), "1;33"))

    good_total = regions_ok + http_ok + geo_agree
    all_total = total_tracked + geo_total
    pct = (good_total * 100 // all_total) if all_total else 100
    badge_col, bar_col = ("1;30;46", "36") if pct >= 80 else (("1;30;43", "33") if pct >= 60 else ("1;30;41", "31"))

    if verdict or tied:
        if hdr_lines:
            hdr_lines.append("")
        leaders = [verdict] if verdict else tied
        note = t("консенсус сервисов и GeoIP", "service & GeoIP consensus") if verdict else t("мнения разделились", "services split evenly")
        for idx, cc in enumerate(leaders):
            badge = paint(f" {cc} ", badge_col)
            cname = paint((format_flag(cc) + " " if flags and format_flag(cc) else "") + _cname(cc, lang), "1")
            city_tail = paint(f" · {top_city}", "90") if idx == 0 and top_city else ""
            tail = ("  " + paint(note, "90")) if idx == 0 else ""
            hdr_lines.append(f"{badge}  {cname}{city_tail}{tail}")
    if all_total:
        bar_w = max(10, min(40, width - 38))
        bar = progress_bar(good_total, all_total, bar_w, color=bar_col)
        stat_txt = t(f"регионов: {regions_ok} · HTTP/API: {http_ok} · GeoIP: {geo_agree}/{geo_total}",
                     f"regions: {regions_ok} · HTTP/API: {http_ok} · GeoIP: {geo_agree}/{geo_total}")
        hdr_lines.append(f"{bar}  {paint(stat_txt, '90')}")

    if hdr_lines:
        output.extend(bar_block(hdr_lines, width=width, color=bar_col))
        output.append("")

    # Card 1: Google, Gemini & YouTube (all 7 methods)
    if google_rows:
        output.extend(render_card(
            "◈ " + t("GOOGLE, GEMINI И YOUTUBE", "GOOGLE, GEMINI & YOUTUBE"),
            _format_table(svc_headers, google_rows, inner, allow_two_col=(len(view_fams) == 1)),
            width=width,
        ))
        output.append("")

    # Card 2A: AI Web, IDE & Creative
    if ai_web_rows:
        output.extend(render_card(
            "◈ " + t("AI · WEB, IDE И КРЕАТИВ", "AI · WEB, IDE & CREATIVE"),
            _format_table(svc_headers, ai_web_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(f"{ai_web_ok}/{len(ai_web_rows)}", "90"),
        ))
        output.append("")

    # Card 2B: AI API Providers
    if ai_api_rows:
        output.extend(render_card(
            "◈ " + t("AI · API ПРОВАЙДЕРЫ", "AI · API PROVIDERS"),
            _format_table(svc_headers, ai_api_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(f"{ai_api_ok}/{len(ai_api_rows)}", "90"),
        ))
        output.append("")

    # Card 3: Core Streaming, Media & Platforms
    if core_rows:
        output.extend(render_card(
            "◈ " + t("СТРИМИНГ, МЕДИА И ПЛАТФОРМЫ", "STREAMING, MEDIA & PLATFORMS"),
            _format_table(svc_headers, core_rows, inner, allow_two_col=True),
            width=width,
        ))
        output.append("")

    # Card 4: Regional Streaming & All Remaining Services (100% coverage)
    if regional_rows:
        output.extend(render_card(
            "◈ " + t("РЕГИОНАЛЬНЫЕ СТРИМИНГИ И СЕРВИСЫ", "REGIONAL STREAMING & SERVICES"),
            _format_table(svc_headers, regional_rows, inner, allow_two_col=True),
            width=width,
            summary=paint(str(len(regional_rows)), "90"),
        ))
        output.append("")

    # Card 5: GeoIP Databases & Network Registries
    if geo_total or geo_limited or reg_table_rows:
        city_part = f" · {top_city}" if top_city else ""
        summary = paint(_cc_label(geo_ref, flags), "1") + paint(f" {geo_agree}/{geo_total}{city_part}", "90")
        g_lines = [progress_bar(geo_agree, max(geo_total, 1), max(10, inner), color="36")]
        if geoip_breakdown or verbose:
            g_lines.extend(_format_table(svc_headers, geo_all_rows, inner, allow_two_col=True))
        else:
            if geo_devs:
                for (cc, fam), names in sorted(geo_devs.items()):
                    fam_tag = paint(f"v{fam}", "90") if len(view_fams) > 1 else ""
                    left_part = ansi_pad(paint(_cc_label(cc, flags), "1;33"), 10) + ", ".join(names)
                    g_lines.append(f"{left_part}  {fam_tag}".rstrip())
            elif geo_agree == geo_total and geo_total > 0:
                g_lines.append(paint("✓ " + t("Все базы GeoIP согласны", "Every GeoIP database agrees"), "1;32"))
            if geo_limited:
                g_lines.append(paint(t("MaxMind: дневной лимит исчерпан", "MaxMind daily limit used up"), "90"))
        if reg_table_rows:
            g_lines.append(paint(t("Реестры сетей:", "Network registries:"), "90"))
            g_lines.extend(_format_table(["", *([""] * len(view_fams))], reg_table_rows, inner, allow_two_col=False))
        output.extend(render_card("◈ " + t("БАЗЫ GEOIP И СЕТЕВЫЕ РЕЕСТРЫ", "GEOIP & NETWORK REGISTRIES"), g_lines, width=width, summary=summary))
        output.append("")

    # Card 6: IP Reputation, Traits & CDN Nodes
    rep_cdn_lines = []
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
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  {detail}  {paint(disp_addr, '90')}")
        else:
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  {paint(t('— нет оценки', '— no score'), '33')}  {paint(disp_addr, '90')}")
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
            rep_cdn_lines.append(f"{paint(f'IPv{fam}', '90')}  " + " · ".join(t_parts))

    cdn_table_rows = []
    for svc, label in CDN_ORDER:
        if svc not in cdn_rows:
            continue
        cells = [label]
        nodes = []
        for fam in view_fams:
            rs = cdn_rows[svc].get(fam, [])
            ec = next((r.get("edge_country") for r in rs if r.get("edge_country")), None)
            nd = next((r.get("node") or r.get("iata") for r in rs if r.get("node") or r.get("iata")), None)
            cells.append(paint(_cc_label(ec, flags), "1") if ec else paint("?", "90"))
            nodes.append(paint(nd, "1") if nd else paint("?", "90"))
        cells.append(paint(" · ", "90").join(nodes))
        cdn_table_rows.append(cells)

    if rep_cdn_lines or cdn_table_rows:
        combined = list(rep_cdn_lines)
        if cdn_table_rows:
            if combined:
                combined.append("")
            cdn_headers = ["CDN"] + [f"IPv{f}" for f in view_fams] + [t("Узел / PoP", "Node / PoP")]
            combined.extend(_format_table(cdn_headers, cdn_table_rows, inner, allow_two_col=False))
        output.extend(render_card("◈ " + t("РЕПУТАЦИЯ IP, ПРИЗНАКИ И CDN УЗЛЫ", "IP REPUTATION, TRAITS & CDN"), combined, width=width))
        output.append("")

    # Card 7: Discrepancies & Notices (Attention)
    if show_attention and attention_items:
        merged = defaultdict(dict)
        for svc_lbl, fam, cell_txt, reason, sev in attention_items:
            merged[(svc_lbl, reason, sev)][fam] = cell_txt
        by_reason = defaultdict(list)
        for (svc_lbl, reason, sev), fam_map in merged.items():
            fams_key = tuple(sorted(fam_map.keys()))
            val_sig = tuple(strip_ansi(fam_map[f]) for f in fams_key)
            by_reason[(reason, fams_key, sev, val_sig)].append((svc_lbl, fam_map))

        att_headers = [t("Сервис", "Service")] + [f"IPv{f}" for f in view_fams] + [t("Причина", "Note")]
        att_rows = []
        att_details = {}
        for (reason, _fams_key, _sev, _sig), entries in sorted(by_reason.items(), key=lambda x: (len(x[1]) >= 4, x[0][2])):
            if len(entries) >= 4:
                lbl = paint(_count_services_label(len(entries), lang), "1")
                fam_map = entries[0][1]
                cells = [lbl] + [fam_map.get(f, paint("·", "90")) for f in view_fams] + [f"{reason}:"]
                att_details[len(att_rows)] = ", ".join(s for s, _ in entries)
                att_rows.append(cells)
            else:
                for svc_lbl, fam_map in entries:
                    cells = [paint(svc_lbl, "1")] + [fam_map.get(f, paint("·", "90")) for f in view_fams] + [reason]
                    att_rows.append(cells)
        formatted_att = _format_table(att_headers, att_rows, inner, allow_two_col=False)
        att_lines = []
        if formatted_att:
            att_lines.append(formatted_att[0])
            for idx, ln in enumerate(formatted_att[1:]):
                att_lines.append(ln)
                if idx in att_details:
                    for chunk in wrap_cell(att_details[idx], max(12, inner - 2))[:3]:
                        att_lines.append("  " + paint(chunk, "90"))
        output.extend(render_card("◈ " + t("РАСХОЖДЕНИЯ И ЗАМЕЧАНИЯ", "DISCREPANCIES & NOTICES"), att_lines, width=width, title_color="1;33"))
        output.append("")

    # Legend
    sep = paint(" · ", "90")
    legend = sep.join([
        paint("✓", "1;32") + " " + paint(t("доступно/регион", "available/region"), "90"),
        paint("○", "36") + " " + paint(t("edge/витрина", "edge/storefront"), "90"),
        paint("✕", "1;31") + " " + paint(t("регион", "region blocked"), "90"),
        paint("⊘", "1;31") + " " + paint(t("блок IP", "IP blocked"), "90"),
        paint("⚡", "1;33") + " " + paint("WAF", "90"),
        paint("?", "90") + " " + paint(t("нет данных", "unknown"), "90"),
    ])
    output.extend(ansi_fit_lines([legend], width))
    return output

def main():
    import signal
    if hasattr(signal, "SIGPIPE"):
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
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
                if r.get("city"):
                    parts.append(str(r["city"]))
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
