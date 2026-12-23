"""Five-hundred-and-eighty-fifth round: the stream reads kits 578 and 580 found in a run of words.

  s<qqqq>_<s><p>: the word, frame A, p all p, streams a5 a5 .., ff ff .. and 5a 5a .., then mk312's getb8
  probe into A15: what the word read and where it put it.  400a8405, 402a8405 and 40198405 are 40098405's shape.
  n<v>: 00982450 80e04000 with s4 = v, stream a5: is s4 its bit count?
  a883_<b>: 189cd401 00000501 .. with A<k> = 0x2A0 where bit b of k is set, else 0: the A its p5 tests.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk585.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PROBE  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk583 import NOP2, W, every_a  # noqa: E402

READS = {q: W[q] for q in ("b00004170c033b06", "40098405", "189cd40100000501", "c000041692404384", "a095541768202506", "a897d41708002d03")}
READS.update({"400a8405": [0x400A8405], "402a8405": [0x402A8405], "40198405": [0x40198405]})


def frame(word, pre=(), p=0):
    return ENABLE + DELAY + mk463.kit(list(pre) + word + [K.NOP] * 3 + PROBE, False, p)


def rows():
    out = [("s%s_%02x%d" % (q, s, p), frame(w, (), p), s) for q, w in READS.items() for s in (0xA5, 0xFF, 0x5A) for p in (0, 1)]
    out += [("n%x" % v, frame(W["0098245080e04000"], K.asm(*K.load24(4, v)) + NOP2), 0xA5) for v in (1, 3, 9, 0xE0009, 16)]
    return out + [("a189cd40100000501_%d" % b, frame(W["189cd40100000501"], every_a([(k, 0x2A0 * (k >> b & 1)) for k in range(1, 16)])), 0xFF) for b in range(4)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(bytes([stream]) * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out585"))
