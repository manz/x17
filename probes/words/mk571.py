"""Five-hundred-and-seventy-first round: kit 569's cut landings, ended so a late halt completes.

45e0014b's jump lands at q + 0xA, yet its rows are cut: the word arms the halt deadline (484) and the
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
CASES = [("45e0014b", (1,), 0), ("0400b808", (1,), 0), ("445ff58b", (), 1), ("00000017320601a0", (1,), 0), ("6a000019000a0215", (), 0), ("6a000019000a0215", ALL, 0), ("00000017520b0160", (2,), 0),
         ("cd41a8d0800203b4", (1,), 0), ("09d91bb0820203a6", (1,), 0), ("0000001690000008", (1,), 0), ("5461cc8b", ALL, 0), ("0080041084044000", (), 1), ("0080041082024000", (), 1)]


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
