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
    """Prefer whitespace boundaries, breaking tokens only when they cannot fit."""
    width=max(1,width)
    result=[]
    for paragraph in clean_cell(value).split("\n"):
        line=""
        for token in re.findall(r"\S+| +",paragraph):
            if token.isspace():
                if line: line+=token
                continue
            if line and visible_width(line+token)>width:
                result.append(line.rstrip())
                line=""
            while visible_width(token)>width:
                part=""
                for c in token:
                    if part and visible_width(part+c)>width: break
                    part+=c
                if line: result.append(line.rstrip());line=""
                result.append(part)
                token=token[len(part):]
            line+=token
        if line or not paragraph: result.append(line.rstrip())
    return result or [""]

def record_field(label,value,width=None,color=""):
    """Keep long identifiers/addresses on the next full-width line when needed."""
    width=WIDTH if width is None else width
    label=clean_cell(tr(label)); value=clean_cell(tr(value))
    prefix=label+": " if label else ""
    if visible_width(prefix+value)<=width and "\n" not in value:
        return [paint(prefix,"90")+(paint(value,color) if color else value)]
    result=[paint(x,"90") for x in wrap_cell(label,width)] if label else []
    indent="" if any(visible_width(token)>width-2 for token in value.split()) else "  "
    for part in wrap_cell(value,max(1,width-len(indent))):
        result.append(indent+(paint(part,color) if color else part))
    return result

def line(width=None):
    print(paint("─" * (width or WIDTH), "90"), flush=True)

def section(title):
    print()
    for chunk in wrap_cell("▌ "+tr(title),WIDTH):
        print(paint(chunk, "1;36"))

class Table:
    """Fixed columns with terminal-width-aware wrapping; ANSI applied after padding."""
    def __init__(self, headers, ideal, minimum, right=(), width=None, compact=False):
        self.headers = [clean_cell(tr(x)) for x in headers]
        headers = self.headers
        if not headers or len(headers)!=len(ideal) or len(headers)!=len(minimum) or any(m<1 or i<m for i,m in zip(ideal,minimum)):
            raise ValueError("Invalid table geometry")
        self.widths = list(ideal)
        if compact and len(headers)==2 and headers[0] in ("Параметр","Parameter"):
            self.widths[0]=max(minimum[0],min(24,self.widths[0]))
        self.right = set(right)
        self.limit = WIDTH if width is None else width
        self.compact=compact
        self.key_value=compact and len(headers)==2 and headers[0] in ("Параметр","Parameter")
        self.separator = "  " if compact else " │ "
        sep_width = visible_width(self.separator)*(len(headers)-1)+(0 if compact else 4)
        self.vertical = sum(minimum)+sep_width > self.limit
        while not self.vertical and sum(self.widths)+sep_width > self.limit:
            pos = max(range(len(headers)), key=lambda i:self.widths[i]-minimum[i])
            self.widths[pos] -= 1
        if not self.vertical and not self.compact:
            extra = self.limit - sum(self.widths)-sep_width
            flexible = max(range(len(headers)),key=lambda i:ideal[i])
            self.widths[flexible] += extra
        self.total = sum(self.widths)+sep_width

    def rule(self, left="├", middle="┼", right="┤"):
        if not self.vertical:
            if self.compact:
                if left=="├":
                    return
            else:
                print(paint(left+middle.join("─"*(w+2) for w in self.widths)+right, "90"), flush=True)

    def start(self):
        if not self.vertical and not self.key_value:
            self.rule("┌","┬","┐")
            self.row([(h,"1;90" if self.compact else "1;36") for h in self.headers])
            self.rule()

    def render(self, cells):
        values = [(clean_cell(tr(c[0])),c[1]) if isinstance(c,tuple) else (clean_cell(tr(c)),"") for c in cells]
        if len(values) != len(self.headers):
            raise ValueError("Неверное количество столбцов")
        if self.compact and self.key_value:
            label, value=values[0][0], values[1][0]
            color=values[1][1]
            values[0]=(label,"90")
            if (self.vertical or visible_width(label)>self.widths[0]
                    or any(visible_width(token)>self.widths[1] for token in value.split())):
                return record_field(label,value,self.limit,color)
        if self.compact and (self.vertical or any(
                any(visible_width(token)>w for token in value.split())
                for (value,_),w in zip(values,self.widths))):
            return [chunk for header,(value,color) in zip(self.headers,values)
                    if value for chunk in record_field(header,value,self.limit,color)]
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
            result.append(joined.rstrip() if self.compact else paint("│ ","90")+joined+paint(" │","90"))
        return result

    def row(self, cells):
        for row in self.render(cells):
            print(row, flush=True)
        if self.vertical and not self.compact:
            line(self.limit)

    def finish(self):
        self.rule("└","┴","┘")
