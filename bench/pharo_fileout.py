"""Translate class definitions in our bracket syntax (GNU Smalltalk style, as in bench/micro/micro.st)
into a Pharo script in chunk format, so that Pharo runs the same benchmark source (epic #654,
step 3; guide docs/benchmarks.md).

Handles what the benchmark files use: `Super subclass: Name [ | ivars | methods ]`, methods
`pattern [ body ]` and `Name class >> pattern [ body ]`, comments, strings, symbols and character
literals. Class-variable declarations (`Var := expr.`) and `extend` are not handled (refused)."""

import re

TOKEN = re.compile(r"\"[^\"]*\"|'(?:[^']|'')*'|\$.|[\[\]]|[^\"'$\[\]]+", re.S)


def _block_end(text, start):
    """Index just after the `]` closing the `[` at text[start]."""
    depth = 0
    for m in TOKEN.finditer(text, start):
        t = m.group(0)
        if t == "[":
            depth += 1
        elif t == "]":
            depth -= 1
            if depth == 0:
                return m.end()
    raise ValueError("unbalanced brackets")


def _skip_comments(text, i):
    while True:
        m = re.compile(r"\s*(\"[^\"]*\")?\s*", re.S).match(text, i)
        if m.end() == i:
            return i
        i = m.end()


def classes(text, only=None):
    """[(superclass, name, ivars, [(is_class_side, source)])] in file order."""
    out, i = [], 0
    head = re.compile(r"(\w+) subclass: (\w+) \[", re.S)
    while True:
        i = _skip_comments(text, i)
        if i >= len(text):
            return out
        m = head.match(text, i)
        if not m:
            raise ValueError(f"unsupported top-level form near: {text[i:i + 60]!r}")
        end = _block_end(text, m.end() - 1)
        sup, name, body = m.group(1), m.group(2), text[m.end():end - 1]
        i = end
        ivars, methods, j = "", [], 0
        j = _skip_comments(body, j)
        iv = re.compile(r"\|([^|]*)\|").match(body, j)
        if iv:
            ivars, j = " ".join(iv.group(1).split()), iv.end()
        while True:
            j = _skip_comments(body, j)
            if j >= len(body):
                break
            k = body.index("[", j)
            pattern = body[j:k].strip()
            if ":=" in pattern:
                raise ValueError(f"{name}: class variables are not supported")
            e = _block_end(body, k)
            src = body[k + 1:e - 1]
            side = False
            cm = re.match(r"(\w+) class >> (.*)$", pattern, re.S)
            if cm:
                side, pattern = True, cm.group(2)
            methods.append((side, pattern + "\n\t" + src.strip()))
            j = e
        if only is None or name in only:
            out.append((sup, name, ivars, methods))


def chunk(s):
    return s.replace("!", "!!") + "!\n"


def pharo_script(texts, package):
    """Chunk-format script defining the classes of the given sources in package."""
    out = []
    for text, only in texts:
        for sup, name, ivars, methods in classes(text, only):
            out.append(chunk(f"{sup} subclass: #{name} instanceVariableNames: '{ivars}' classVariableNames: '' package: '{package}'"))
            for side, src in methods:
                target = f"{name} class" if side else name
                out.append(chunk(f"{target} compile: '{src.replace(chr(39), chr(39) * 2)}' classified: 'benchmark'"))
    return "".join(out)
