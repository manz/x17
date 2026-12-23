"""Five-hundred-and-ninetieth round: the alu's stream ops, 0x20 to 0x23, by m [25:23] and # [22:19].

The three decoders use thirteen variants of op 0x22.  Around 40900c45 one takes a bit position >> 3
and the next the same & 7, so some move the stream pointer.  The stream has no 16-bit window twice in
its first 4096 bits: the two getb8 after each word (A15, then A13) name the position it left.
  v<word>_<n>_<v>: n bits read first, every source of the word = v.
  g<word>_<n>: a word with no source, n bits read first.
  u<word>_<b><n>: the same at a run of n bits b ended by its opposite.
  seek_<v>: 40900c45's three words together on bit position v.
  base_<n>: n bits read and no word.
Kit 463's dump.  Read 292 bytes, .stream files beside.  Wipe first; the canary matters here.

    python3 -I mk590.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk574 import DELAY  # noqa: E402

NOP3 = [K.NOP] * 3
PROBE2 = [0xC0000016, 0x00040007, 0xE0000070, *NOP3, 0xC0000016, 0x00040006, 0xE0000070, *NOP3]
MOVES = (0x40083445, 0x40100C45, 0x40903445, 0x41085445, 0x49103445, 0x41911445, 0x4192AC45, 0x42085445)
GETS = (0x40850445, 0x41804445, 0x43010445, 0x43880445)
LAST = (0x7FEE0445, 0x4F686465, 0x63D01405, 0x57001405, 0x7C347C25)


def windows():
    """The x^16 + x^14 + x^13 + x^11 + 1 LFSR's bits, 512 bytes."""
    reg, bits = 0xACE1, []
    for _ in range(4096):
        bits.append(reg & 1)
        reg = reg >> 1 | ((reg ^ reg >> 2 ^ reg >> 3 ^ reg >> 5) & 1) << 15
    return packed(bits)


def packed(bits):
    return bytes(int("".join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8))


def run(b, n):
    return packed(([b] * n + [1 - b] + [0, 1, 1, 0, 1, 0, 0, 1] * 32)[:256])


def sources(word, v):
    regs = {word >> 11 & 15, word >> 26 & 15} - {0}
    return K.asm(*["ldi s%d, #%#x" % (k, v) for k in sorted(regs)])


def frame(word, first=0, v=None):
    read = [0x40000405 | 5 << 15 | (first - 1) << 19, *NOP3] if first else []
    pre = [y for w in word for y in sources(w, v)] if v is not None else []
    return ENABLE + DELAY + mk463.kit(read + pre + NOP3 + list(word) + NOP3 + PROBE2, False, 0)


def rows():
    lfsr = windows()
    out = [("base_%d" % n, frame([], n), lfsr) for n in (0, 5, 13)]
    out += [("g%08x_%d" % (w, n), frame([w], n), lfsr) for w in GETS for n in (0, 5, 13)]
    out += [("u%08x_%d%d" % (w, b, n), frame([w]), run(b, n)) for w in GETS[:3] for b in (0, 1) for n in (1, 3, 9, 12)]
    out += [("v%08x_%d_%x" % (w, n, v), frame([w], n, v), lfsr) for w in MOVES for n in (0, 5) for v in (0, 1, 3, 8, 0x10)]
    seek = [K.asm("ldi s1, #%#x" % (v >> 3)) + K.asm("ldi s2, #%#x" % (v & 7)) + NOP3 + [0x40900C45, 0x40081445, 0x43880445] for v in (0, 3, 8, 21, 40)]
    out += [("seek_%d" % v, frame(w, 5), lfsr) for v, w in zip((0, 3, 8, 21, 40), seek)]
    return out + [("v%08x_%d_%x" % (w, 5, v), frame([w], 5, v), lfsr) for w in LAST for v in (0, 3)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out590"))
