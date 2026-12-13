#!/usr/bin/env python3
"""Generate zero-delay Verilog models from a Liberty file for the cells a netlist uses.
usage: lib2v.py <lib> <netlist.v> <out.v>"""
import re, sys

def tokenize(txt):
    txt = re.sub(r'/\*.*?\*/', '', txt, flags=re.S)
    txt = txt.replace('\\\n', ' ')
    return re.findall(r'"[^"]*"|[^\s(){}:;,"]+|[(){}:;,]', txt)

def parse(t, i):
    items = []
    while i < len(t) and t[i] != '}':
        name = t[i]; i += 1
        if t[i] == ':':
            i += 1; val = []
            while t[i] != ';':
                val.append(t[i]); i += 1
            i += 1
            items.append(('attr', name, ' '.join(val).strip('"'), None))
        elif t[i] == '(':
            i += 1; args = []
            while t[i] != ')':
                if t[i] != ',':
                    args.append(t[i].strip('"'))
                i += 1
            i += 1
            if i < len(t) and t[i] == '{':
                ch, i = parse(t, i + 1); i += 1
                items.append(('group', name, args, ch))
            else:
                if i < len(t) and t[i] == ';':
                    i += 1
                items.append(('cattr', name, args, None))
        else:
            raise SystemExit('parse error near token %r' % t[i])
    return items, i

def attr(items, k):
    for it in items:
        if it[0] == 'attr' and it[1] == k:
            return it[2]
    return None

def vexpr(e):
    if re.search(r"['*+]", e):
        raise ValueError('unsupported operator in ' + e)
    return e.replace('!', '~')

def cell_to_v(args, body):
    name = args[0]
    pins = [(g[2][0], g[3]) for g in body if g[0] == 'group' and g[1] == 'pin']
    ins = [p for p, c in pins if attr(c, 'direction') == 'input']
    outs = [p for p, c in pins if attr(c, 'direction') == 'output']
    for p, c in pins:
        if attr(c, 'three_state') or attr(c, 'direction') not in ('input', 'output'):
            raise ValueError('tri-state/inout pin ' + p)
    if any(g[0] == 'group' and g[1] in ('statetable', 'bus') for g in body):
        raise ValueError('statetable/bus')
    L = ['module %s (%s);' % (name, ', '.join(ins + outs))]
    L += ['  input %s;' % p for p in ins] + ['  output %s;' % p for p in outs]
    seq = [g for g in body if g[0] == 'group' and g[1] in ('ff', 'latch')]
    for g in seq:
        v = g[2][0]; vn = g[2][1] if len(g[2]) > 1 else None
        c = g[3]
        L.append('  reg %s;' % v)
        if vn:
            L.append('  wire %s = ~%s;' % (vn, v))
        clr = attr(c, 'clear'); pre = attr(c, 'preset')
        sens = []; head = []
        if clr:
            L.append('  wire %s_clr = %s;' % (v, vexpr(clr)))
            sens.append('posedge %s_clr' % v)
            head.append(('%s_clr' % v, "1'b0"))
        if pre:
            L.append('  wire %s_pre = %s;' % (v, vexpr(pre)))
            sens.append('posedge %s_pre' % v)
            head.append(('%s_pre' % v, "1'b1"))
        if g[1] == 'ff':
            L.append('  wire %s_ck = %s;' % (v, vexpr(attr(c, 'clocked_on'))))
            L.append('  always @(%s) begin' % ' or '.join(['posedge %s_ck' % v] + sens))
            nxt = vexpr(attr(c, 'next_state'))
        else:
            L.append('  wire %s_en = %s;' % (v, vexpr(attr(c, 'enable'))))
            L.append('  always @* begin')
            nxt = vexpr(attr(c, 'data_in'))
        first = True
        for w, val in head:
            L.append('    %s (%s) %s <= %s;' % ('if' if first else 'else if', w, v, val))
            first = False
        tail = '%s <= %s;' % (v, nxt)
        if g[1] == 'latch':
            tail = 'if (%s_en) %s <= %s;' % (v, v, nxt)
        L.append('    %s %s' % ('' if first else 'else', tail))
        L.append('  end')
    for p, c in pins:
        if attr(c, 'direction') == 'output':
            f = attr(c, 'function')
            if f is None:
                raise ValueError('output %s has no function' % p)
            L.append('  assign %s = %s;' % (p, vexpr(f)))
    L.append('endmodule')
    return '\n'.join(L)

def main():
    lib, net, out = sys.argv[1:4]
    tree, _ = parse(tokenize(open(lib).read()), 0)
    cells = {}
    def walk(items):
        for it in items:
            if it[0] == 'group':
                if it[1] == 'cell':
                    cells[it[2][0]] = it
                else:
                    walk(it[3])
    walk(tree)
    pat = r'^\s*([A-Za-z0-9_]+)\s+\\?\S+\s*\('
    used = set(re.findall(pat, open(net).read(), re.M))
    used = {u for u in used if u in cells}
    sk = []; emitted = 0
    with open(out, 'w') as f:
        for n in sorted(used):
            try:
                f.write(cell_to_v(cells[n][2], cells[n][3]) + '\n\n'); emitted += 1
            except Exception as e:
                sk.append((n, str(e)))
    print('lib cells: %d, used in netlist: %d, emitted: %d' % (len(cells), len(used), emitted))
    for n, e in sk:
        print('SKIPPED', n, e)
    if sk:
        sys.exit(2)

if __name__ == '__main__':
    main()
