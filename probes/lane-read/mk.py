"""X data on P's lane tops: does it read back every time at full clock?

Descriptor words to plant after the configure reset (`x17 map`'s): entry 3 (+0x944) 8158A84F,
4 (+0x948) 8628B455, 5 (+0x94C) 86F8C05B, 6 (+0x950) 87C8CC61, beside mode 0's own:
X:0x2780 -> lane 3, 0x2A80 -> lane 0, 0x2D80 -> lane 1, 0x3080 -> lane 2, 0x300 words each (rows
0xD00..0xFFF).  The control, x, is X:0x800 (mode 0's X).

Each file tests one region: OUTER times, write 0x300 words, then read them all 8 times.  Word 2i is
i * 0x5535 and word 2i + 1 its complement, so eight loads always sum to -4; any other sum is a bad
group.  A bad group is read again at once.
  <region>_d      eight x02.vc loads back to back, one a bundle (each fetches 6 syllables)
  <region>_f<L>   the load's 6 syllables lie in the three lanes other than L; two 1-syllable
                  bundles in lane L follow it
  <region>_m      as _d, each load's bundle also multiplies two loaded words
  <region>_y      as _m, with a Y load or a Y store after every load
  <region>_j      as _m, the loads in the two delay slots of taken jumps
  <region>_a      _y's Y traffic between _j's jumps
  <region>_h      _a for some 5 s at divider 0, with the outer count at Y:0x7F0 (0x22038FE0) after
                  every outer, for a host that reads and writes SRAM meanwhile.  Never touched by it:
                  Y:0x1400..0x17FF (0x2203A800..0x2203AFFF) and lane n's rows 0x800..0xBFF
                  (0x22022000 + 0x4000 n, 0x1000 bytes)
  <region>_s      _a with every loaded word stored back where it came from, loads and stores in
                  turn.  A word read wrong is stored wrong, so it stays bad for the later passes
                  of that outer and on the second read; a lost store does not show
  <region>_c      _s, but the complement goes back, two bundles after it is computed, so every word
                  changes on every pass and the sum stays the same: a lost store shows on the next
                  pass (not after the last).  The second read of a bad group finds the new words
regions x, l0..l3.  inject / inject_a / inject_h / inject_s / inject_c: that kind
on x with one word spoiled after each write (every pass must count it: 160 bad groups).

Results at Y:0x700, slot k = two halfwords (bits 15:0, 23:8), read 164 bytes:
  0 done (0x5A5)   1 bad groups   2 groups bad again on the second read
  3.. first bad group:  outer, pass, address after the group, the 8 words, the 8 words read again
  22.. second bad group, the same
Counts are 16 bits.  `mk.py --decode FILE` names the wrong words of lines "name hw hw ..".

    python3 -I mk.py OUTDIR | python3 -I mk.py --decode FILE
"""
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

BASE = {"x": 0x800, "l3": 0x2780, "l0": 0x2A80, "l1": 0x2D80, "l2": 0x3080}
SIZE, PASSES, STEP = 0x300, 8, 0x5535
OUTER = {"d": 3000, "f": 1700, "m": 3000, "y": 1900, "j": 2300, "a": 1700, "h": 13000, "s": 7000, "c": 5000}
NOP = "alu s0, s0, s0, #0"
SLOTS = 41
COUNT = 0x78  # the slot at Y:0x7F0


def load(d, a, x=0, xa="s0", xb="s0", mpy=None):
    """s<d> <- X:[a], a + 1; s<x> <- xa + xb (x 0: none); s10 <- the product of mpy's two s."""
    md, ma, mb = ("s10",) + mpy if mpy else ("s0", "s0", "s0")
    return "x02.vc s%d, %s, %s, A0, %s, %s, %s, %s, s0, #1, #%d, #%d, %s, %s, #0, #0, #0, #0, R0" % (
        d, a, a, a, md, ma, mb, x >> 2, x & 3, xa, xb)


def step(dst, src, fn, r):
    return "x02.vc s0, A0, %s, A0, %s, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #%d, %s" % (dst, src, fn, r)


def put(n, a):
    return "x02.vs s0, %s, %s, A0, %s, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #%d, #%d, #0, R0" % (a, a, a, n & 7, n >> 3)


def raw(words):
    return ["@%08x" % w for w in words]


def group(a, dense):
    """s1..s8 <- the next eight words at a; s9 <- their sum."""
    if dense:
        w = [load(1, a, 9), load(2, a)] + [load(k, a, 9, "s9", "s%d" % (k - 2)) for k in range(3, 9)]
        return w + ["alu s9, s9, s7, #14", "alu s9, s9, s8, #14"]
    w = ["alu s9, s0, s0, #0"] * 2
    for k in range(1, 9):
        w += [load(k, a), "alu s9, s9, s%d, #14" % (k - 1) if k > 1 else NOP, NOP]
    return w + ["alu s9, s9, s8, #14", NOP]


YLOAD, YSTORE = ["ldy s13, e6"], raw([0x2007C00F, 0x20038000 | 10 << 21])


TEMP = {k: 14 if k % 2 else 12 for k in range(1, 9)}


def busy(a, kind):
    """group's sum with a multiply in every load, Y traffic (y, a) and taken jumps (j, a) around them."""
    loads = []
    for k in range(1, 9):
        x = (9, "s0", "s0") if k == 1 else (9, "s9", "s%d" % (k - 2)) if k > 2 else ()
        loads.append(load(k, a, *x, mpy=("s%d" % (k - 1 or 8), "s%d" % (k - 2 if k > 2 else 7))))
    w = ["lde e1, #0x1100", "lde e6, #0x1000"] if kind in "yasc" else []
    if kind == "c":
        ops = loads[:2]
        for k in range(1, 9):
            ops += [loads[k + 1] if k < 7 else NOP] + ([put(TEMP[k - 1], "A7")] if k > 1 else [])
            ops += ["alu s%d, s11, s%d, #16" % (TEMP[k], k)]
        ops += [NOP, put(TEMP[8], "A7"), NOP]
    if kind == "s":
        ops = loads[:2] + [x for k in range(1, 7) for x in (put(k, "A7"), loads[k + 1])] + [put(7, "A7"), put(8, "A7")]
    if kind in "sc":
        for i in range(0, len(ops), 2):
            w += YLOAD + ["jmp #1, #0, j%d" % i, ops[i], ops[i + 1], NOP, NOP, "j%d: %s" % (i, NOP)] + YSTORE
    for i in range(0, 8, 2) if kind not in "sc" else ():
        y = [YLOAD, YSTORE] if kind in "ya" else [[], []]
        if kind in "ja":
            w += y[0] + ["jmp #1, #0, j%d" % i, loads[i], loads[i + 1], NOP, NOP, "j%d: %s" % (i, NOP)] + y[1]
        else:
            w += [loads[i]] + y[0] + [loads[i + 1]] + y[1]
    return w + ["alu s9, s9, s7, #14", "alu s9, s9, s8, #14"]


CHECK = ["alu s12, s9, s15, #14", "ptst p2, s0, #31, #0x0B"]


def handler(n):
    """A bad group; n 0 / 1 logs it, 2 only counts."""
    at = 3 + 19 * n
    w = ["bad%d: " % n + NOP]
    if n < 2:
        for i, a in enumerate((6, 4, 2)):
            w += raw(K.out_a(a, at + i))
        w += [x for k in range(1, 9) for x in raw(K.out_s(k, at + 2 + k))]
    w += [step("A3", "A2", 3, "R7"), NOP] + group("A3", True) + CHECK
    if n < 2:
        w += [x for k in range(1, 9) for x in raw(K.out_s(k, at + 10 + k))]
    w += [step("A8", "A8", 0, "R0"), "jmp #3, #2, cont", NOP, NOP]
    return w + [step("A9", "A9", 0, "R0"), "jmp #1, #0, cont", NOP, NOP]


def source(region, kind, outer, pad, inject=False):
    base = BASE[region]
    w = [x for k in [*range(SLOTS), COUNT] for x in raw(K.store(0, K.YOUT + 2 * k) + [K.NOP] + K.store(0, K.YOUT + 2 * k + 1) + [K.NOP])]
    w += ["ldi s15, #4", "rimm R5, #%#x" % (base + SIZE), "rimm R7, #8", "rimm R8, #%d" % PASSES, "rimm R9, #0",
          "rimm R10, #1", "rimm R11, #%d" % outer, "lda A6, #0", "lda A8, #0", "lda A9, #0"] + [NOP] * 2
    w += ["outer: lda A3, #%#x" % base, "ldi s1, #0", "ldi s5, #%d" % STEP, "ldi s6, #-1", NOP]
    w += ["fill: alu s2, s6, s1, #16", put(1, "A3"), put(2, "A3"), "alu s1, s1, s5, #14", "pcond p1, R5, A3, #30",
          "jmp #3, #1, fill", NOP, NOP]
    if inject:
        w += ["lda A3, #%#x" % (base + 0x123), "ldi s1, #0x777", NOP, put(1, "A3")]
    w += ["lda A4, #0"] + [NOP] * (2 + pad)
    w += ["pass: lda A2, #%#x" % base] + (["lda A7, #%#x" % base] if kind in "sc" else []) + (["ldi s11, #-1"] if kind == "c" else []) + [NOP] * 3
    g = busy("A2", "a" if kind == "h" else kind) if kind in "myjahsc" else group("A2", kind == "d")
    w += ["grp: " + g[0]] + g[1:] + CHECK
    w += ["jmp #2, #2, bad", NOP, NOP]
    w += ["cont: pcond p1, R5, A2, #30", NOP, "jmp #3, #1, grp", NOP, NOP]
    w += [step("A4", "A4", 0, "R0"), NOP, "pcond p1, R8, A4, #30", NOP, "jmp #3, #1, pass", NOP, NOP]
    w += [step("A6", "A6", 0, "R0"), NOP] + (raw(K.out_a(6, COUNT)) if kind == "h" else [])
    w += ["pcond p1, R11, A6, #30", NOP, "jmp #3, #1, outer", NOP, NOP]
    w += raw(K.out_a(8, 1)) + raw(K.out_a(9, 2)) + ["ldi s12, #0x5a5", NOP] + raw(K.out_s(12, 0))
    w += ["x17.halt"] + [NOP] * 24
    w += ["bad: pcond p4, R9, A8, #30", NOP, "jmp #2, #4, bad0", NOP, NOP]
    w += ["pcond p4, R10, A8, #30", NOP, "jmp #2, #4, bad1", NOP, NOP, "jmp #1, #0, bad2", NOP, NOP]
    return w + handler(0) + handler(1) + handler(2)


def words(lines):
    """Assemble, with each raw syllable standing in as a nop of its own until the labels are placed."""
    out = K.asm(*[NOP if x[0] == "@" else x for x in lines])
    q = 0
    for i, x in enumerate(lines):
        if x[0] == "@":
            assert out[q] == K.NOP
            out[q] = int(x[1:], 16)
            q += 1
        else:
            body = x.split(": ", 1)[-1]
            q += SYL.setdefault(body.split()[0], None) or size(body)
    assert q == len(out), (q, len(out))
    return out


SYL = {}


def size(body):
    op = body.split()[0]
    if op == "jmp":
        SYL[op] = 1
    else:
        SYL[op] = len(K.asm(body))
    return SYL[op]


def kit(region, kind, outer=None, inject=False):
    outer = outer or OUTER[kind[0]]
    if kind in "dmyjahsc":
        return words(source(region, kind, outer, 0, inject))
    want = (2 * int(kind[1]) + 2) % 8
    for pad in range(8):
        text = source(region, kind, outer, pad, inject)
        i = next(k for k, t in enumerate(text) if t.startswith("grp:"))
        if (len(K.asm(*[NOP if t[0] == "@" else t.split(": ", 1)[-1] for t in text[:i] if "jmp" not in t]))
                + sum("jmp" in t for t in text[:i]) + 2) % 8 == want:
            return words(text)
    raise SystemExit("no pad aligns " + kind)


def decode(path):
    for line in open(path):
        f = line.split()
        if len(f) < 1 + 2 * SLOTS:
            continue
        v = [int(x, 16) for x in f[1:1 + 2 * SLOTS]]
        s = [(v[2 * k + 1] & 0xFFFF) << 8 | v[2 * k] & 0xFF for k in range(SLOTS)]
        print("%-8s done %d  bad groups %d  bad again %d" % (f[0], s[0] == 0x5A5, s[1] & 0xFFFF, s[2] & 0xFFFF))
        base = BASE[f[0].split("_")[0]] if f[0].split("_")[0] in BASE else BASE["x"]
        for n in range(min(2, s[1])):
            e = s[3 + 19 * n:22 + 19 * n]
            for k in range(8):
                a = (e[2] & 0xFFFF) - 8 + k
                i = a - base
                want = (i // 2) * STEP ^ (0xFFFFFF if i & 1 else 0)
                flips = f[0].split("_")[1][:1] == "c" or f[0] == "inject_c"
                if flips and e[1] & 1:
                    want ^= 0xFFFFFF
                after = want ^ 0xFFFFFF if flips else want
                if e[3 + k] != want or e[11 + k] != after:
                    print("   outer %d pass %d X:0x%04X want %06x read %06x again %06x" % (e[0], e[1], a, want, e[3 + k], e[11 + k]))


def main(out):
    os.makedirs(out, exist_ok=True)
    names = [(r, k) for k in ("d", "f0", "f1", "f2", "f3", "m", "y", "j", "a", "h", "s", "c") for r in BASE]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (r, k) in enumerate(names, 1):
            K.write(out, "%s_%s" % (r, k), kit(r, k))
            f.write("%d %s_%s one 164\n" % (i, r, k))
        K.write(out, "inject", kit("x", "d", 20, True))
        f.write("%d inject one 164\n" % (len(names) + 1))
        K.write(out, "inject_a", kit("x", "a", 20, True))
        f.write("%d inject_a one 164\n" % (len(names) + 2))
        K.write(out, "inject_h", kit("x", "h", 20, True))
        f.write("%d inject_h one 164\n" % (len(names) + 3))
        K.write(out, "inject_s", kit("x", "s", 20, True))
        f.write("%d inject_s one 164\n" % (len(names) + 4))
        K.write(out, "inject_c", kit("x", "c", 20, True))
        f.write("%d inject_c one 164\n" % (len(names) + 5))


if __name__ == "__main__":
    if sys.argv[1] == "--decode":
        decode(sys.argv[2])
    else:
        main(sys.argv[1])
