"""Garry's Mod Lua -> standard Lua (LuaJIT), for running GMod's and AIS's Lua offline (dev tool).

GMod's Lua adds C-style operators and comments and `continue`: `!=` `&&` `||` `!`, `//` and `/* */`
comments, and `continue` in loops. The source is tokenized (strings, long strings and comments kept as
they are) and rewritten: the operators become `~=` `and` `or` `not`, the comments Lua ones, and each
`continue` a `goto` to a label put just before the `end` (or `until`) of its innermost loop (a label at
the end of a block is outside the scope of the block's locals: LuaJIT accepts it).

    translate(source) -> standard Lua source (same line numbers)
"""
import re

_LONG_OPEN = re.compile(r"\[(=*)\[")
_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_NUM = re.compile(r"0[xX][0-9A-Fa-f]+(?:[uU]?[lL]{0,2})?|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?(?:[uU]?[lL]{0,2}|i)?")


def tokens(src):
    """(kind, text) tokens: name, num, str, comment, op, space."""
    i, n = 0, len(src)
    out = []
    while i < n:
        c = src[i]
        if c in " \t\r\n":
            j = i
            while j < n and src[j] in " \t\r\n":
                j += 1
            out.append(("space", src[i:j]))
            i = j
            continue
        if src.startswith("--", i):
            m = _LONG_OPEN.match(src, i + 2)
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, m.end())
                j = n if j < 0 else j + len(close)
            else:
                j = src.find("\n", i)
                j = n if j < 0 else j
            out.append(("comment", src[i:j]))
            i = j
            continue
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            out.append(("comment", "--" + src[i + 2:j]))
            i = j
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            body = src[i + 2:j - 2]
            eq = "="
            while ("]" + eq + "]") in body:
                eq += "="
            out.append(("comment", "--[" + eq + "[" + body + "]" + eq + "]"))
            i = j
            continue
        if c == "[":
            m = _LONG_OPEN.match(src, i)
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, m.end())
                j = n if j < 0 else j + len(close)
                out.append(("str", src[i:j]))
                i = j
                continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n":
                    break
                j += 1
            out.append(("str", src[i:j + 1]))
            i = j + 1
            continue
        m = _NAME.match(src, i)
        if m:
            out.append(("name", m.group(0)))
            i = m.end()
            continue
        m = _NUM.match(src, i)
        if m and m.group(0):
            out.append(("num", m.group(0)))
            i = m.end()
            continue
        for op in ("...", "..", "==", "~=", "!=", "<=", ">=", "&&", "||", "::", "<<", ">>", "//"):
            if src.startswith(op, i):
                out.append(("op", op))
                i += len(op)
                break
        else:
            out.append(("op", c))
            i += 1
    return out


OPENERS = {"function", "do", "then", "repeat"}  # (each closed by end, or until for repeat)


_BASECLASS = re.compile(r"\bDEFINE_BASECLASS\s*\(\s*([\"'][^\"']*[\"'])\s*\)")


def translate(src):
    # (GMod's preprocessor macro)
    src = _BASECLASS.sub(r"local BaseClass = baseclass.Get( \1 )", src)
    toks = tokens(src)
    out = []
    # block stack: [kind, uses_continue, label]; kind: "loop" (for/while ... do), "repeat", "other"
    stack = []
    pending_loop = 0  # for/while seen, waiting for their `do`
    nlabel = [0]

    def prev_sig(k):
        for t in reversed(out[:k] if k is not None else out):
            if t[0] not in ("space", "comment"):
                return t
        return None

    for idx, (kind, text) in enumerate(toks):
        if kind == "op":
            if text == "!=":
                text = "~="
            elif text == "&&":
                text = " and "
            elif text == "||":
                text = " or "
            elif text == "!":
                text = " not "
            out.append(("op", text))
            continue
        if kind != "name":
            out.append((kind, text))
            continue
        if text in ("for", "while"):
            pending_loop += 1
            out.append((kind, text))
            continue
        if text == "do":
            if pending_loop:
                pending_loop -= 1
                blk = ["loop", False, None, ["inner", ""]]
                stack.append(blk)
                out.append((kind, text))
                out.append(blk[3])  # (" do " if the body uses continue: a return stays last in its block)
            else:
                stack.append(["other", False, None])
                out.append((kind, text))
            continue
        if text in ("function", "then"):
            stack.append(["other", False, None])
            out.append((kind, text))
            continue
        if text == "repeat":
            stack.append(["repeat", False, None])
            out.append((kind, text))
            continue
        if text in ("elseif", "else"):
            # (closes the then-block and opens another: the same entry stays; elseif ... then pushes again)
            if text == "elseif" and stack:
                stack.pop()
            out.append((kind, text))
            continue
        if text in ("end", "until"):
            blk = stack.pop() if stack else ["other", False, None]
            if blk[1] and blk[0] == "loop":
                blk[3][1] = " do "
                out.append(("label", " end ::" + blk[2] + ":: "))
            elif blk[1] and blk[0] == "repeat":
                out.append(("label", " ::" + blk[2] + ":: "))
            out.append((kind, text))
            continue
        if text == "continue":
            # (a name used as a field or a variable, `x.continue` or `continue = `: left as it is)
            p = prev_sig(None)
            nxt = next((t for t in toks[idx + 1:] if t[0] not in ("space", "comment")), None)
            if (p and p[1] in (".", ":")) or (nxt and nxt[1] in ("=", ".", ":", "(")):
                out.append((kind, text))
                continue
            loop = next((b for b in reversed(stack) if b[0] in ("loop", "repeat")), None)
            if loop is None:
                out.append((kind, text))
                continue
            if not loop[1]:
                nlabel[0] += 1
                loop[1], loop[2] = True, f"__continue{nlabel[0]}"
            out.append(("name", f"goto {loop[2]}"))
            continue
        out.append((kind, text))
    return "".join(t[1] for t in out)


if __name__ == "__main__":
    import sys
    from pathlib import Path
    import lupa
    import lupa.luajit21 as lj  # (GMod runs LuaJIT)
    L = lj.LuaRuntime()
    chk = L.eval("function(s, n) local f, e = load(s, n) return f ~= nil, e end")
    bad = 0
    files = [Path(p) for a in sys.argv[1:] for p in (sorted(Path(a).rglob("*.lua")) if Path(a).is_dir() else [a])]
    for f in files:
        ok, err = chk(translate(f.read_text(encoding="utf-8", errors="replace")), str(f))
        if not ok:
            bad += 1
            print("ERR", err)
    print(len(files), "files,", bad, "not loadable after translation")
