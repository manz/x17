"""Five-hundred-and-seventy-first round: kit 569's cut landings, ended so a late halt completes.

0x626's jump lands at q + 0xA, yet its rows are cut: the word arms the halt deadline (484) and the
dump is longer than the 7 words it allows.  Here an lde with h[30] = 0 (an armer, 479) comes right
before the halt, so the halt falls inside a fresh deadline.  Sleds, s5 and s6 as in kit 569:
  <qqq>_p<k>_<a>: the cut words again; 626, 631 and 64b are controls.
  z_<n>: no word under test, the ending alone (n = 0) or kit 463's plain one (n = 1).
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk571.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk569 import ALL, W, sled  # noqa: E402

ARMER = 0xA0000026  # lde.arm: the word 479 measured
CASES = [("626", (1,), 0), ("631", (1,), 0), ("64b", (), 1), ("60b", (1,), 0), ("94f", (), 0), ("94f", ALL, 0), ("95d", (2,), 0),
         ("974", (1,), 0), ("983", (1,), 0), ("997", (1,), 0), ("98b", ALL, 0), ("985", (), 1), ("987", (), 1)]


def ended(w):
    kit, halts = ENABLE + mk463.kit(w, False, 0), K.asm("x17.halt") * 0x200
    assert kit[-len(halts):] == halts
    return kit[:-len(halts)] + [K.NOP] * 2 + [ARMER] + halts


def rows():
    out = [("z_0", ended([K.NOP])), ("z_1", ENABLE + mk463.kit([K.NOP], False, 0))]
    for q, ps, after in CASES:
        tag = "all" if len(ps) == 15 else str(ps[0]) if ps else "0"
        out += [("%s_p%s_%d" % (q, tag, a), ended(sled(W[q], ps, after, a))) for a in (0, 3)]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out571"))
