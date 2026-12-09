#!/usr/bin/env python3
"""Make a 'cover-as-assert' variant of a formal wrapper for ONE cover label.
 - every other `assert (...)` becomes `assume (1'b1)` (no-op), every other cover likewise;
 - the chosen `label: cover (expr);` becomes `label_u: assert (!(expr));` so a BMC counterexample == cover reached.
usage: cover_variant.py in.sv out.sv label | cover_variant.py in.sv --list"""
import re, sys

def match_paren(s, i):  # s[i] == '('
    d = 0
    for j in range(i, len(s)):
        d += (s[j] == '('); d -= (s[j] == ')')
        if d == 0: return j
    raise ValueError("unbalanced")

def labels(src): return re.findall(r"\b(c_\w+)\s*:\s*cover\b", src)
def alabels(src): return re.findall(r"\b(a_\w+)\s*:\s*assert\b", src)

def keep_assert(src, want):
    """keep ONLY the labelled assert `want` (all other asserts/covers become no-ops): per-property runs"""
    out, i = [], 0
    pat = re.compile(r"\b(assert|cover)\s*\(")
    while True:
        m = pat.search(src, i)
        if not m: out.append(src[i:]); break
        j = match_paren(src, m.end() - 1); expr = src[m.end():j]
        out.append(src[i:m.start()])
        lab = re.search(r"(\w+)\s*:\s*$", "".join(out)[-80:])
        if m.group(1) == "assert" and lab and lab.group(1) == want: out.append("assert (%s)" % expr)
        else: out.append("assume (1'b1)")
        i = j + 1
    return "".join(out)

def variant(src, want):
    out, i = [], 0
    pat = re.compile(r"\b(assert|cover)\s*\(")
    while True:
        m = pat.search(src, i)
        if not m: out.append(src[i:]); break
        j = match_paren(src, m.end() - 1); expr = src[m.end():j]
        out.append(src[i:m.start()])
        lab = re.search(r"(\w+)\s*:\s*$", "".join(out)[-80:])
        if m.group(1) == "cover" and lab and lab.group(1) == want:
            out.append("assert (!(%s))" % expr)
        else:
            out.append("assume (1'b1)")
        i = j + 1
    return "".join(out).replace("%s:" % want, "%s_u:" % want, 1)

if __name__ == "__main__":
    src = open(sys.argv[1]).read()
    if sys.argv[2] == "--list": print("\n".join(labels(src)))
    elif sys.argv[2] == "--list-asserts": print("\n".join(alabels(src)))
    elif sys.argv[2] == "--keep": open(sys.argv[4], "w").write(keep_assert(src, sys.argv[3]))
    else: open(sys.argv[2], "w").write(variant(src, sys.argv[3]))
# SPDX-License-Identifier: Apache-2.0
