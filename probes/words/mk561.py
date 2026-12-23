"""Five-hundred-and-sixty-first round: the short-window grouping, a run of words, end to end.

Kit 560 ran its words one by one.  Open: whether 00600038 80030040 ..'s s3 is a stream bit, what clears p3 in 42000019 00060614 ..,
where 00000002 00000048 ..'s s3 comes from, and 00018410 00020000, which never came back in either p.  mk126's stream-on, kit
463's frame and dump (frame A unless _B):
  516_<XX>: 00600038 80030040 .. then 00000419 53304000 .. (three stream bits into A15), stream XX: s3 and A15.   516_B.
  531_B, 531_e<V>: e9 = V.           54f_B, 54f_z<g>: the g seeds all 0, p all 1.
  553_only3 / 553_only4 / 553_not3 / 553_not4.
  fill_<n>_<p>: 00000010 a0064840, 00018410 00020000, 28000012 a8551535 and 40000005's nop in a row, e2 = n, p4 = p, the rest of p 0.
  5e_only4 / 5e_not4: 00018410 00020000 alone.
  run_<XX>_<w>: a run of words as they stand (same q modulo 8) on the route's registers, stream XX,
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
JUMPS = {"1000e008": 0x1000E008, "4c40074b": 0x4C40074B, "0c00d008": 0x0C00D008, "caa0002b": 0xCAA0002B, "4c5ffd8b": 0x4C5FFD8B, "64000fc6": 0x64000FC6}
# The run in program order; None is a nop.
ORDER = (
    "8050266b", "80162aab", "23c0001228080010", "1000e008", None, None, "48000fc6", "1c0278f442000934", "0060003880030040", "0000000360300002", "0000000360180002", "000000036000000218108000",
    "4c40074b", None, None, "410278e6", "64000fc6", "0000000200000048", "2095000460300519", "200020046018051b", "000000036000000218106000", "803420cb", "23a0001226080000", "0c00d008",
    "caa0002b", "4100024a", "4200001900060614", "0000000300400000", "80628eac", "40ac9327", "402004a7", "00000010a0064840", "0001841000020000", "28000012a8551535", None, "4c5ffd8b",
    "40640667", None,
)
ROUTE_E = {1: 0x10AD, 2: 0x13BE, 3: 0x14D1, 5: 0x13BF, 6: 0x12A6, 9: 2, 10: 0x285A, 11: 0x30, 12: 0x3A0, 14: 0xFFFF}
ROUTE_A = {1: 0x1498, 3: 0x31, 4: 1, 5: 0xCFF, 6: 0xA7F, 7: 0xF01, 8: 2, 9: 1, 10: 0x440, 15: 1}
ROUTE_R = {1: 0x13C2, 3: 1, 5: 0xC00, 7: 0x3A0, 8: 0x1451, 9: 0x30, 12: 4}
ROUTE_S = {3: 1, 4: 4, 8: 1, 11: 2}


def block():
    at = dict(W, **{q: [w] for q, w in JUMPS.items()})
    return [w for q in ORDER for w in (at[q] if q else [K.NOP])]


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
        if at % 8 == 4:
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
    fill = W["00000010a0064840"] + W["0001841000020000"] + W["28000012a8551535"] + [K.NOP]
    out += [("fill_%d_%d" % (n, p), 0xA5, ps(fill, (4,) if p else (), e(2, n))) for n in (3, 1, 0) for p in (0, 1)]
    out += [("5e_only4", 0xA5, ps(W["0001841000020000"], (4,))), ("5e_not4", 0xA5, ps(W["0001841000020000"], but(4)))]
    out += [("0060003880030040_%02x" % b, b, k(W["0060003880030040"] + W45F)) for b in (0x00, 0x5A, 0xA5)] + [("0060003880030040_B", 0xA5, k(W["0060003880030040"], True))]
    out += [("0000000200000048_B", 0xA5, k(W["0000000200000048"], True))] + [("0000000200000048_e%d" % v, 0xA5, k(e(9, v) + [K.NOP] * 2 + W["0000000200000048"])) for v in (0, 1, 2)]
    out += [("4200001900060614_B", 0xA5, k(W["4200001900060614"], True, 1))] + [("4200001900060614_z" + g, 0xA5, k(mk544.zero(g) + W["4200001900060614"], False, 1)) for g in ("s", "e", "R", "A")]
    out += [("0000000300400000_only3", 0xA5, ps(W["0000000300400000"], (3,))), ("0000000300400000_only4", 0xA5, ps(W["0000000300400000"], (4,)))]
    return out + [("0000000300400000_not3", 0xA5, ps(W["0000000300400000"], but(3))), ("0000000300400000_not4", 0xA5, ps(W["0000000300400000"], but(4)))]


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
