"""Fiftieth round: which p an x16 jump reads, by binary split, and which nested jump wins.

9c000016 00180033 880c1c04 jumped with p all set and not with p all clear or only p1 (mk49), so
neither 1279's p<S1[27:24]> (0 here) nor S1[8:5] (1) is its predicate.  Each file sets exactly the
p_k whose index k has bit j set (k = 1..15); reading taken / not across j = 0..3 spells the index.
mk49's layout (Y:0x700 = 0x07DC taken, 0x00FA fell through).
  ce_b0, ce_b1, ce_b2, ce_b3
  ce_d1_all   the word with 01316800 .. 0000a404 (control 3 on p6) in its slots, p all set:
              0x07DC or 0x023F says which jump wins.
Read 4 bytes.

    python3 -I mk50.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk49", os.path.join(HERE, "mk49.py"))
M49 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M49)


def main(out):
    os.makedirs(out, exist_ok=True)
    W = M49.W
    land_ce = (W + 0x60E, 0x07DC)
    ce = M49.W1CE + [K.NOP, K.NOP]
    files = [("ce_b%d" % j, ce, {k for k in range(1, 16) if k >> j & 1}, [land_ce]) for j in range(4)]
    files.append(("ce_d1_all", M49.W1CE + M49.W1D1 + [K.NOP], set(range(1, 16)), [land_ce, (W + 3 + 0x6E, 0x023F)]))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body, ps, lands) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(M49.image(body, ps, lands))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out50"))
