# Shared terminal renderer (embedded into both standalone tools).
import re, unicodedata

def clean_cell(value):
    return "".join(c for c in str(value) if c=="\n" or unicodedata.category(c) not in ("Cc","Cf","Cs"))

def paint(s, code):
    return "\033[" + code + "m" + s + "\033[0m" if COLOR else s

def visible_width(value):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in value)

def pad(value, width, align="left"):
    spaces = " " * max(0, width-visible_width(value))
    return spaces+value if align == "right" else value+spaces

def compact_city(name, width):
    aliases = {"Петропавловск-Камчатский":"П.-Камчатский","Санкт-Петербург":"С.-Петербург", "Южно-Сахалинск":"Ю.-Сахалинск"}
    if visible_width(name)<=width:
        return name
    compact=aliases.get(name,name)
    if visible_width(compact)>width:
        compact={"Санкт-Петербург":"С.-Пб","Петропавловск-Камчатский":"П.-Камч.",
                 "Южно-Сахалинск":"Ю.-Сах.", "Saint Petersburg":"St Petersburg",
                 "Petropavlovsk-Kamchatsky":"P.-Kamch.", "Yuzhno-Sakhalinsk":"Y.-Sakhalinsk"}.get(name,compact)
    return compact

def wrap_cell(value, width):
    """Wrap without dropping long addresses or status text."""
    parts, part = [], ""
    for c in clean_cell(value):
        if c == "\n":
            parts.append(part)
            part = ""
        elif visible_width(part+c) > width and part:
            parts.append(part)
            part = c
        else:
            part += c
    parts.append(part)
    return parts

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("  ━━  "+tr(title),WIDTH):
        print(paint(chunk, "1;36"))
    line()

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers)!=len(ideal) or len(headers)!=len(minimum) or any(m<1 or i<m for i,m in zip(ideal,minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact=compact
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator)*(len(headers)-1)+(0 if compact else 4)
        self.vertical = sum(minimum)+sep_width > self.limit
        while not self.vertical and sum(self.widths)+sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i:self.widths[i]-minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not compact:
            extra = self.limit - sum(self.widths)-sep_width
            flexible = max(range(len(headers)),key=lambda i:ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths)+sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left=="├":
                    line(self.total)
            else:
                print(paint(left+middle.join("─"*(w+2) for w in self.widths)+right, "90"), flush=True)

    def start(self):
        if not self.vertical:
            self.rule("┌","┬","┐")
            self.row([(h,"1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])),c[1]) if isinstance(c,tuple) else (clean_cell(tr(c)),"") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.vertical:
            return [paint(chunk,color) if color else chunk
                    for header,(value,color) in zip(self.headers,values)
                    for chunk in wrap_cell(header+": "+str(value), self.limit)]
        result = []
        def fit(value,w,h,i):
            value = compact_city(value,w) if h in ("Город","Лучший регион") else value
            if i in self.right and visible_width(str(value))>w and re.fullmatch(r"[0-9 ]+(?:,[0-9]+)?%?",str(value)):
                plain = str(value).replace(" ","")
                if len(plain)<=w:
                    return plain
                suffix = "%" if plain.endswith("%") else ""
                return f"{float(plain.rstrip('%').replace(',','.')):.1e}"+suffix
            return value
        chunks = [wrap_cell(fit(value,w,h,i),w)
                  for i,((value,_),w,h) in enumerate(zip(values,self.widths,self.headers))]
        for idx in range(max(map(len,chunks))):
            fields = []
            for j,(parts,w,(_,color)) in enumerate(zip(chunks,self.widths,values)):
                value = pad(parts[idx] if idx<len(parts) else "", w, "right" if j in self.right else "left")
                fields.append(paint(value,color) if color else value)
            joined=paint(self.separator,"90").join(fields)
            result.append(joined if self.compact else paint("│ ","90")+joined+paint(" │","90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical:
            line(self.limit)

    def finish(self):
        self.rule("└","┴","┘")
