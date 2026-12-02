"""LiftWatch translations.

Text in the app is written in English and looked up with tr('...') (see
lib/l10n/l10n.dart). Each language is a JSON file, l10n/<lang>.json, that
maps the English text to the translation.

  python tool/l10n.py keys            every key the code uses, one per line
  python tool/l10n.py check           missing / unused keys and placeholder
                                      mismatches per language
  python tool/l10n.py build           writes lib/l10n/translations.g.dart
  python tool/l10n.py prune           drops translations the code no longer uses

Keys are found in tr('...') and trn(n, '...', '...') calls with literal
text, and in the collection after a `// l10n: keys` comment.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'
L10N = ROOT / 'l10n'
OUT = LIB / 'l10n' / 'translations.g.dart'
LANGS = ['es', 'fr', 'de', 'pt', 'ja', 'ar']

sys.stdout.reconfigure(encoding='utf-8')


def unescape(body):
    out, i = [], 0
    simple = {'n': '\n', 't': '\t', 'r': '\r'}
    while i < len(body):
        c = body[i]
        if c == '\\' and i + 1 < len(body):
            n = body[i + 1]
            if n == 'u' and body[i + 2] == '{':
                j = body.index('}', i)
                out.append(chr(int(body[i + 3:j], 16)))
                i = j + 1
            elif n == 'u':
                out.append(chr(int(body[i + 2:i + 6], 16)))
                i += 6
            else:
                out.append(simple.get(n, n))
                i += 2
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def read_string(src, i):
    """src[i] is a quote (not raw). Returns (end, value or None if it has
    interpolation)."""
    q = src[i]
    triple = src.startswith(q * 3, i)
    ql = q * 3 if triple else q
    j = i + len(ql)
    buf = []
    plain = True
    while j < len(src):
        if src[j] == '\\':
            buf.append(src[j:j + 2])
            j += 2
            continue
        if src.startswith(ql, j):
            return j + len(ql), unescape(''.join(buf)) if plain else None
        if src[j] == '$':
            plain = False
            if src.startswith('${', j):
                d, k = 1, j + 2
                while k < len(src) and d:
                    if src[k] in '\'"':
                        k, _ = read_string(src, k)
                        continue
                    d += src[k] == '{'
                    d -= src[k] == '}'
                    k += 1
                j = k
                continue
        buf.append(src[j])
        j += 1
    return j, None


def skip_code(src, i):
    """Skips comments; returns the next index that is code."""
    while True:
        if src.startswith('//', i) and not src.startswith('// l10n: keys', i):
            j = src.find('\n', i)
            i = len(src) if j < 0 else j
        elif src.startswith('/*', i):
            i = src.index('*/', i) + 2
        else:
            return i


def call_args(src, i):
    """src[i] is '('. Returns (end, [arg source spans]) at top level."""
    depth, j, start, args = 0, i, i + 1, []
    while j < len(src):
        c = src[j]
        if c in '\'"':
            raw = src[j - 1] == 'r'
            if raw:
                q = c
                j = src.index(q, j + 1) + 1
            else:
                j, _ = read_string(src, j)
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0:
                args.append((start, j))
                return j + 1, args
        elif c == ',' and depth == 1:
            args.append((start, j))
            start = j + 1
        j += 1
    return j, args


def literal(src, span):
    """The value of an argument that is one plain string literal."""
    a, b = span
    text = src[a:b].strip()
    if not text or text[0] not in '\'"':
        return None
    off = src.index(text[0], a)
    end, value = read_string(src, off)
    if src[end:b].strip():
        return None
    return value


def keys_in(src):
    found = []
    for m in re.finditer(r'(?<![\w.])(trn?)\(', src):
        line_start = src.rfind('\n', 0, m.start()) + 1
        line = src[line_start:m.start()]
        if '//' in line or line.lstrip().startswith(('String tr(', 'String trn(')):
            continue
        _, args = call_args(src, m.end() - 1)
        picks = args[:1] if m.group(1) == 'tr' else args[1:3]
        for span in picks:
            v = literal(src, span)
            if v is not None:
                found.append((v, src.count('\n', 0, m.start()) + 1))
    for m in re.finditer(r'// l10n: keys[^\n]*\n', src):
        i = m.end()
        while src[i] not in '[{':
            i += 1
        depth, j = 0, i
        while j < len(src):
            c = src[j]
            if c in '\'"':
                end, v = read_string(src, j)
                # map keys and list items alike; skip the Lift/CardColor keys
                if v is not None:
                    found.append((v, src.count('\n', 0, j) + 1))
                j = end
                continue
            if src.startswith('//', j):
                j = src.find('\n', j)
                continue
            depth += c in '[{('
            depth -= c in ']})'
            j += 1
            if depth == 0:
                break
    return found


def all_keys():
    keys = {}
    for p in sorted(LIB.rglob('*.dart')):
        if p.name.endswith('.g.dart'):
            continue
        rel = p.relative_to(ROOT).as_posix()
        for k, line in keys_in(p.read_text(encoding='utf-8')):
            keys.setdefault(k, f'{rel}:{line}')
    return keys


def slots(s):
    return sorted(set(re.findall(r'\{\d+\}', s)))


def load(lang):
    p = L10N / f'{lang}.json'
    return json.loads(p.read_text(encoding='utf-8')) if p.exists() else {}


def dart_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$').replace('\n', '\\n') + "'"


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'check'
    keys = all_keys()
    if cmd == 'keys':
        for k in keys:
            print(json.dumps(k, ensure_ascii=False))
        print(f'# {len(keys)} keys', file=sys.stderr)
        return 0
    if cmd == 'check':
        bad = 0
        for lang in LANGS:
            t = load(lang)
            missing = [k for k in keys if k not in t]
            unused = [k for k in t if k not in keys]
            wrong = [k for k in keys if k in t and slots(t[k]) != slots(k)]
            print(f'{lang}: {len(t)} entries, {len(missing)} missing, {len(unused)} unused, {len(wrong)} placeholder mismatches')
            for k in missing[:int(sys.argv[2]) if len(sys.argv) > 2 else 5]:
                print('   missing', json.dumps(k, ensure_ascii=False), keys[k])
            for k in wrong:
                print('   placeholders', json.dumps(k, ensure_ascii=False), '->', json.dumps(t[k], ensure_ascii=False))
            bad += len(missing) + len(wrong)
        return 1 if bad else 0
    if cmd == 'build':
        lines = ['// Generated by tool/l10n.py build from l10n/*.json. Do not edit.', '',
                 'const translations = <String, Map<String, String>>{', "  'en': {},"]
        for lang in LANGS:
            t = load(lang)
            lines.append(f"  '{lang}': {{")
            for k in keys:
                if k in t:
                    lines.append(f'    {dart_str(k)}: {dart_str(t[k])},')
            lines.append('  },')
        lines.append('};')
        OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
        print('wrote', OUT.relative_to(ROOT))
        return 0
    if cmd == 'prune':
        for lang in LANGS:
            t = load(lang)
            kept = {k: v for k, v in t.items() if k in keys}
            (L10N / f'{lang}.json').write_text(json.dumps(kept, ensure_ascii=False, indent=1) + '\n', encoding='utf-8', newline='\n')
            print(f'{lang}: removed {len(t) - len(kept)} unused')
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main())
