"""Five-hundred-and-seventy-fourth round: kit 573's stream rows, with the stream there before the read.

sm1run arms the engine, then queues the stream: a short program reads first, and is cut or reads zeros
(565 .. 573).  Here a delay loop (3 ms or so) follows the stream enable.  Rows as kit 573's:
  z_<d>: control, mk312's getb8 probe alone on stream pat, d 1 with the delay, 0 without.  A15 0x12.
  s<qqq>_<p><s>, t<qqq>_<n>_<s>: as kit 573.  5fa and 5fd (572) are the controls of the frame.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk574.py [OUTDIR]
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
from mk565 import WORDS as LOOP  # noqa: E402
from mk573 import READS, ST, W  # noqa: E402

W = dict(W, **{q: w for q, w in LOOP if q in ("d086941602304507", "000a245134c41b00")})
STEP = K.asm("alu s12, s12, s14, #16") + [K.NOP] + K.asm("ptst p3, s0, #11, #11") + [K.NOP]
DELAY = K.asm("ldi s14, #1", *K.load24(12, 100000)) + [K.NOP] * 2 + STEP + K.asm("jmp #2, #3, #0x%x" % (0x10000 - len(STEP))) + [K.NOP] * 2


def row(w, p=0, delay=DELAY):
    return ENABLE + delay + mk463.kit(w + [K.NOP] * 3 + PROBE, False, p)


def rows():
    out = [("z_%d" % d, row([], 0, DELAY * d), "pat") for d in (1, 0)]
    out += [("s%s_%d%s" % (q, p, s), row(W[q], p), s) for q in ("d086941602304507", "000a245134c41b00") for p in (0,) for s in ("pat", "alt")]
    out += [("s%s_%d%s" % (q, p, s), row(W[q], p), s) for q in READS for p in (0, 1) for s in ST]
    out += [("t%s_%d_%s" % (q, n, s), row(W[q] * n), s) for q in READS for n in (2, 3) for s in ("pat", "one", "alt")]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(ST[stream])
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out574"))
