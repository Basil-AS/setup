# Shared terminal renderer (embedded into both standalone tools).
import re, unicodedata

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")

def strip_ansi(value):
    return ANSI_RE.sub("", str(value))

def clean_cell(value):
    return "".join(c for c in str(value) if c == "\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs"))

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR and code else s

def visible_width(value):
    text = strip_ansi(value)
    total = 0
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        cp = ord(c)
        if unicodedata.combining(c) or (0xFE00 <= cp <= 0xFE0F) or cp == 0x200D:
            i += 1
            continue
        if 0x1F1E6 <= cp <= 0x1F1FF and i + 1 < n and 0x1F1E6 <= ord(text[i + 1]) <= 0x1F1FF:
            total += 2
            i += 2
            continue
        if unicodedata.east_asian_width(c) in ("W", "F") or (0x1F300 <= cp <= 0x1FAFF) or cp in (0x2705, 0x26A0, 0x26A1):
            total += 2
        else:
            total += 1
        i += 1
    return total

def pad(value, width, align="left"):
    spaces = " " * max(0, width - visible_width(value))
    return spaces + value if align == "right" else value + spaces

def ansi_pad(text, width, align="left"):
    spaces = " " * max(0, width - visible_width(text))
    return spaces + text if align == "right" else text + spaces

def format_flag(code):
    if isinstance(code, str) and len(code) == 2 and code.isascii() and code.isalpha():
        up = code.upper()
        if up != "ZZ":
            return chr(0x1F1E6 + ord(up[0]) - 65) + chr(0x1F1E6 + ord(up[1]) - 65)
    return ""

def progress_bar(filled, total, width, color="36", dim="90"):
    width = max(1, int(width))
    done = max(0, min(width, width * int(filled) // max(int(total), 1)))
    return paint("━" * done, color) + paint("─" * (width - done), dim)

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский": "П.-Камчатский", "Санкт-Петербург": "С.-Петербург", "Южно-Сахалинск": "Ю.-Сахалинск"}
    if visible_width(name) <= width:
        return name
    compact = aliases.get(name, name)
    if visible_width(compact) > width:
        compact = {"Санкт-Петербург": "С.-Пб", "Петропавловск-Камчатский": "П.-Камч.",
                   "Южно-Сахалинск": "Ю.-Сах.", "Saint Petersburg": "St Petersburg",
                   "Petropavlovsk-Kamchatsky": "P.-Kamch.", "Yuzhno-Sakhalinsk": "Y.-Sakhalinsk"}.get(name, compact)
    return compact

def wrap_cell(value, width):
    """Prefer whitespace boundaries, breaking tokens only when they cannot fit."""
    width = max(1, width)
    result = []
    for paragraph in clean_cell(value).split("\n"):
        line = ""
        for token in re.findall(r"\S+| +", paragraph):
            if token.isspace():
                if line:
                    line += token
                continue
            if line and visible_width(line + token) > width:
                result.append(line.rstrip())
                line = ""
            while visible_width(token) > width:
                part = ""
                i = 0
                while i < len(token):
                    step = 2 if (0x1F1E6 <= ord(token[i]) <= 0x1F1FF and i + 1 < len(token) and 0x1F1E6 <= ord(token[i + 1]) <= 0x1F1FF) else 1
                    piece = token[i:i + step]
                    if part and visible_width(part + piece) > width:
                        break
                    part += piece
                    i += step
                if line:
                    result.append(line.rstrip())
                    line = ""
                result.append(part)
                token = token[len(part):]
            line += token
        if line or not paragraph:
            result.append(line.rstrip())
    return result or [""]

def ansi_fit_lines(lines, inner_width):
    inner_width = max(1, int(inner_width))
    fitted = []
    for raw in lines:
        text = str(raw)
        if "\n" not in text and visible_width(text) <= inner_width:
            fitted.append(text)
        else:
            fitted.extend(wrap_cell(strip_ansi(text), inner_width))
    return fitted

def bar_block(lines, width=None, mark="┃", color="36"):
    w = max(8, WIDTH if width is None else int(width))
    inner = max(1, w - 3)
    out = []
    prefix = paint(mark, color)
    for raw in lines:
        text = str(raw)
        if not strip_ansi(text).strip():
            out.append(prefix)
            continue
        for part in ansi_fit_lines([text], inner):
            out.append(prefix + "  " + part)
    return out

def render_card(title, lines, width=None, title_color="1;36", summary="", border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    clean_title = clean_cell(tr(title))
    if w < 30:
        header = "▌ " + clean_title + (" · " + strip_ansi(summary) if summary else "")
        out = [paint(part, title_color) for part in wrap_cell(header, w)]
        for raw in lines:
            out.extend(wrap_cell(strip_ansi(raw), w))
        return out
    inner = w - 4
    label = " " + paint(clean_title, title_color) + (paint(" · ", border_color) + summary if summary else "") + " "
    if visible_width(label) > w - 3:
        plain = clean_title + (" · " + strip_ansi(summary) if summary else "")
        trimmed = wrap_cell(plain, max(1, w - 5))[0]
        label = " " + paint(trimmed, title_color) + " "
    dash_count = max(0, w - 3 - visible_width(label))
    top = paint("╭─", border_color) + label + paint("─" * dash_count + "╮", border_color)
    body = [paint("│", border_color) + " " + ansi_pad(row, inner) + " " + paint("│", border_color)
            for row in ansi_fit_lines(lines, inner)]
    bottom = paint("╰" + "─" * (w - 2) + "╯", border_color)
    return [top, *body, bottom]

def render_card_pair(left, right, width=None, gap=1, border_color="90"):
    w = max(16, WIDTH if width is None else int(width))
    l_title, l_lines, l_color, l_summary = left
    r_title, r_lines, r_color, r_summary = right
    if w < 76:
        return (render_card(l_title, l_lines, width=w, title_color=l_color, summary=l_summary, border_color=border_color)
                + [""]
                + render_card(r_title, r_lines, width=w, title_color=r_color, summary=r_summary, border_color=border_color))
    lw = (w - gap) // 2 + ((w - gap) % 2)
    rw = (w - gap) // 2
    l_fitted = ansi_fit_lines(l_lines, lw - 4)
    r_fitted = ansi_fit_lines(r_lines, rw - 4)
    height = max(len(l_fitted), len(r_fitted))
    l_fitted += [""] * (height - len(l_fitted))
    r_fitted += [""] * (height - len(r_fitted))
    l_card = render_card(l_title, l_fitted, width=lw, title_color=l_color, summary=l_summary, border_color=border_color)
    r_card = render_card(r_title, r_fitted, width=rw, title_color=r_color, summary=r_summary, border_color=border_color)
    sep = " " * gap
    return [lc + sep + rc for lc, rc in zip(l_card, r_card)]

def record_field(label, value, width=None, color=""):
    """Keep long identifiers/addresses on the next full-width line when needed."""
    width = WIDTH if width is None else width
    label = clean_cell(tr(label))
    value = clean_cell(tr(value))
    prefix = label + ": " if label else ""
    if visible_width(prefix + value) <= width and "\n" not in value:
        return [paint(prefix, "90") + (paint(value, color) if color else value)]
    result = [paint(x, "90") for x in wrap_cell(label, width)] if label else []
    indent = "" if any(visible_width(token) > width - 2 for token in value.split()) else "  "
    for part in wrap_cell(value, max(1, width - len(indent))):
        result.append(indent + (paint(part, color) if color else part))
    return result

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("▌ " + tr(title), WIDTH):
        print(paint(chunk, "1;36"))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers) != len(ideal) or len(headers) != len(minimum) or any(m < 1 or i < m for i, m in zip(ideal, minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        if compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter"):
            self.widths[0] = max(minimum[0], min(24, self.widths[0]))
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact = compact
        self.key_value = compact and len(headers) == 2 and headers[0] in ("Параметр", "Parameter")
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator) * (len(headers) - 1) + (0 if compact else 4)
        self.vertical = sum(minimum) + sep_width > self.limit
        while not self.vertical and sum(self.widths) + sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i: self.widths[i] - minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not self.compact:
            extra = self.limit - sum(self.widths) - sep_width
            flexible = max(range(len(headers)), key=lambda i: ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths) + sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left == "├":
                    return
            else:
                print(paint(left + middle.join("─" * (w + 2) for w in self.widths) + right, "90"), flush=True)

    def start(self):
        if not self.vertical and not self.key_value:
            self.rule("┌", "┬", "┐")
            self.row([(h, "1;90" if self.compact else "1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])), c[1]) if isinstance(c, tuple) else (clean_cell(tr(c)), "") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.compact and self.key_value:
            label, value = values[0][0], values[1][0]
            color = values[1][1]
            values[0] = (label, "90")
            if (self.vertical or visible_width(label) > self.widths[0]
                    or any(visible_width(token) > self.widths[1] for token in value.split())):
                return record_field(label, value, self.limit, color)
        if self.compact and (self.vertical or any(
                any(visible_width(token) > w for token in value.split())
                for (value, _), w in zip(values, self.widths))):
            return [chunk for header, (value, color) in zip(self.headers, values)
                    if value for chunk in record_field(header, value, self.limit, color)]
        if self.vertical:
            return [paint(chunk, color) if color else chunk
                    for header, (value, color) in zip(self.headers, values)
                    for chunk in wrap_cell(header + ": " + str(value), self.limit)]
        result = []
        def fit(value, w, h, i):
            value = compact_city(value, w) if h in ("Город", "Лучший регион") else value
            if i in self.right and visible_width(str(value)) > w and re.fullmatch(r"[0-9 ]+(?:,[0-9]+)?%?", str(value)):
                plain = str(value).replace(" ", "")
                if len(plain) <= w:
                    return plain
                suffix = "%" if plain.endswith("%") else ""
                return f"{float(plain.rstrip('%').replace(',', '.')):.1e}" + suffix
            return value
        chunks = [wrap_cell(fit(value, w, h, i), w)
                  for i, ((value, _), w, h) in enumerate(zip(values, self.widths, self.headers))]
        for idx in range(max(map(len, chunks))):
            fields = []
            for j, (parts, w, (_, color)) in enumerate(zip(chunks, self.widths, values)):
                value = pad(parts[idx] if idx < len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value, color) if color else value)
            joined = paint(self.separator, "90").join(fields)
            result.append(joined.rstrip() if self.compact else paint("│ ", "90") + joined + paint(" │", "90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical and not self.compact:
            line(self.limit)

    def finish(self):
        self.rule("└", "┴", "┘")
