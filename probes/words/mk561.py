"""Five-hundred-and-sixty-first round: AAC's short-window grouping, 0x50C .. 0x565, end to end.

Kit 560 ran its words one by one.  Open: whether 0x516's s3 is a stream bit, what clears p3 in 0x54F,
where 0x531's s3 comes from, and 0x55E, which never came back in either p.  mk126's stream-on, kit
463's frame and dump (frame A unless _B):
  516_<XX>: 0x516 then 0x45F (three stream bits into A15), stream XX: s3 and A15.   516_B.
  531_B, 531_e<V>: e9 = V.           54f_B, 54f_z<g>: the g seeds all 0, p all 1.
  553_only3 / 553_only4 / 553_not3 / 553_not4.
  fill_<n>_<p>: 0x55C, 0x55E, 0x560 and 0x562's nop in a row, e2 = n, p4 = p, the rest of p 0.
  5e_only4 / 5e_not4: 0x55E alone.
  run_<XX>_<w>: 0x50C .. 0x565 as they stand (same q modulo 8) on the route's registers, stream XX,
  Y:0x13BF = w; then the dump.
  mem_<XX>_<w>: the same, then s1 .. s8 <- X:0x13C7 .. 0x13CE and s9, s10, s12 <- X:0x13CF .. 0x13D1.
A run that never ends leaves the dump empty.  Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk561.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk191 import half  # noqa: E402
from mk550 import WORD as W45F, lda  # noqa: E402
from mk560 import WORDS  # noqa: E402

W = {q: [int(x, 16) for x in w] for q, *w in (r.split() for r in WORDS.splitlines())}
JUMPS = {"510": 0x1000E008, "52c": 0x4C40074B, "54c": 0x0C00D008, "54d": 0xCAA0002B, "563": 0x4C5FFD8B, "530": 0x64000FC6}
NOPS = (0x511, 0x512, 0x52D, 0x52E, 0x562, 0x565)
ROUTE_E = {1: 0x10AD, 2: 0x13BE, 3: 0x14D1, 5: 0x13BF, 6: 0x12A6, 9: 2, 10: 0x285A, 11: 0x30, 12: 0x3A0, 14: 0xFFFF}
ROUTE_A = {1: 0x1498, 3: 0x31, 4: 1, 5: 0xCFF, 6: 0xA7F, 7: 0xF01, 8: 2, 9: 1, 10: 0x440, 15: 1}
ROUTE_R = {1: 0x13C2, 3: 1, 5: 0xC00, 7: 0x3A0, 8: 0x1451, 9: 0x30, 12: 4}
ROUTE_S = {3: 1, 4: 4, 8: 1, 11: 2}


def block():
    at = {int(q, 16): w for q, w in W.items()}
    at.update({int(q, 16): [w] for q, w in JUMPS.items()})
    at.update({q: [0x40000005] for q in NOPS})
    out, q = [], 0x50C
    while q < 0x566:
        out += at[q]
        q += len(at[q])
    assert q == 0x566
    return out


def route(w):
    out = half(0x13BF, w) + half(0x14D1, 0)
    for k in range(1, 16):
        out += K.asm(*K.load24(k, ROUTE_S.get(k, 0)), "lde e%d, #%#x" % (k, ROUTE_E.get(k, 0)), "rimm R%d, #%#x" % (k, ROUTE_R.get(k, 0)))
        if k != 13:
            out += lda(k, ROUTE_A.get(k, 0))
    return out + K.asm(*["x18.pset p%d" % k for k in range(1, 16) if k not in (1, 2, 7)]) + [K.NOP] * 2


def run(w, mem):
    pre, tail = route(w), []
    if mem:
        load = "x02.vc s%d, A3, A3, A0, A3, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, R0"
        tail = lda(3, 0x13C7) + [K.NOP] * 2 + K.asm(*[load % d for d in (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12)]) + [K.NOP] * 2
    for pad in range(8):
        words = ENABLE + mk463.kit(pre + [K.NOP] * pad + block() + [K.NOP] * 4 + tail, False, 0)
        at = next(i for i in range(len(words)) if words[i:i + 2] == [0x8050266B, 0x80162AAB])
        if at % 8 == 0x50C % 8:
            return words
    raise SystemExit("no pad aligns the block")


def rows():
    k = lambda w, b=False, p=0: ENABLE + mk463.kit(w, b, p)  # noqa: E731
    ps = lambda w, on, pre=(): k(K.asm(*["x18.pset p%d" % j for j in on]) + list(pre) + [K.NOP] * 2 + w)  # noqa: E731
    e = lambda r, v: K.asm("lde e%d, #%#x" % (r, v))  # noqa: E731
    but = lambda n: [j for j in range(1, 16) if j != n]  # noqa: E731
    out = [("run_%02x_31" % b, b, run(0x31, False)) for b in (0xA5, 0x00, 0xFF, 0x5A, 0x36)]
    out += [("mem_%02x_31" % b, b, run(0x31, True)) for b in (0xA5, 0x00, 0xFF, 0x5A, 0x36)]
    out += [("run_a5_%x" % w, 0xA5, run(w, False)) for w in (0, 0x55, 0x7F)] + [("mem_a5_%x" % w, 0xA5, run(w, True)) for w in (0, 0x55, 0x7F)]
    fill = W["55c"] + W["55e"] + W["560"] + [K.NOP]
    out += [("fill_%d_%d" % (n, p), 0xA5, ps(fill, (4,) if p else (), e(2, n))) for n in (3, 1, 0) for p in (0, 1)]
    out += [("5e_only4", 0xA5, ps(W["55e"], (4,))), ("5e_not4", 0xA5, ps(W["55e"], but(4)))]
    out += [("516_%02x" % b, b, k(W["516"] + W45F)) for b in (0x00, 0x5A, 0xA5)] + [("516_B", 0xA5, k(W["516"], True))]
    out += [("531_B", 0xA5, k(W["531"], True))] + [("531_e%d" % v, 0xA5, k(e(9, v) + [K.NOP] * 2 + W["531"])) for v in (0, 1, 2)]
    out += [("54f_B", 0xA5, k(W["54f"], True, 1))] + [("54f_z" + g, 0xA5, k(mk544.zero(g) + W["54f"], False, 1)) for g in ("s", "e", "R", "A")]
    out += [("553_only3", 0xA5, ps(W["553"], (3,))), ("553_only4", 0xA5, ps(W["553"], (4,)))]
    return out + [("553_not3", 0xA5, ps(W["553"], but(3))), ("553_not4", 0xA5, ps(W["553"], but(4)))]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(bytes([b]) * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out561"))
