import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CJK = re.compile(r"[㐀-鿿]")
SEQ = re.compile(
    r"""\s*(?:r?(?:'[^'\\]*(?:\\.[^'\\]*)*'|"[^"\\]*(?:\\.[^"\\]*)*")\s*)+""",
    re.S,
)
SINGLE = re.compile(r"r?(['\"])(.*?)(?<!\\)\1", re.S)
TOKENS = re.compile(r"(?<![\w.])(AppText|tr|trArgs)\(")

def decode(raw):
    parts = []
    for m in SINGLE.finditer(raw):
        body = m.group(2)
        out = []
        i = 0
        while i < len(body):
            ch = body[i]
            if ch == "\\" and i + 1 < len(body):
                nxt = body[i + 1]
                out.append({"n": "\n", "r": "\r", "t": "\t", "\\": "\\", "'": "'", '"': '"', "$": "$"}.get(nxt, nxt))
                i += 2
                continue
            if ch == "$":
                return None
            out.append(ch)
            i += 1
        parts.append("".join(out))
    return "".join(parts)

trans = json.load(open(ROOT / "tool" / "l10n_en.json", encoding="utf-8"))
missing = {}
bad_dynamic = []
count = 0
for p in (ROOT / "lib").rglob("*.dart"):
    text = p.read_text(encoding="utf-8")
    rel = p.relative_to(ROOT).as_posix()
    for m in TOKENS.finditer(text):
        sm = SEQ.match(text, m.end())
        if not sm:
            continue
        s = decode(sm.group(0))
        if s is None:
            body = sm.group(0)
            if CJK.search(body):
                bad_dynamic.append((rel, text.count("\n", 0, m.start()) + 1, body.strip()[:120]))
            continue
        if not CJK.search(s):
            continue
        count += 1
        if s not in trans:
            missing[s] = missing.get(s, 0) + 1
print("checked", count, "missing", len(missing))
for s, n in sorted(missing.items()):
    print("MISS", repr(s), n)
print("dynamic-with-$, ", len(bad_dynamic))
for rel, line, body in bad_dynamic[:50]:
    print("DYN", rel, line, repr(body))
