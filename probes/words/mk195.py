"""Hundred-and-ninety-fifth round: three words between 5805d986 and 404003aa where silicon's state at
404003aa differs from x17's (e13 0x13CE, e11 0x30, e6 0x31, p6 0 / p7 1).

  lde_full   7c0279c6 (lde e15, #0x13CE by x17's field [29:26]) alone; does it land in e13?
  rop_e31    0xAA1 402016c7 (rop s0, R0, e6, R0, #0) alone, e6 0x31; x17 writes e11 from it.
  rop_e0     the same with e6 0.
  tst_e31    2ba00012 32080000 2ba00012 32080000 (tst) alone, e6 0x31.
  tst_e0     the same with e6 0.
Kit 184's frame: seeds, p prog, the over lines, 2 nops, the word, 12 nops, the 69-slot readout.  276 B.
prog: x17's p at 2ba00012 32080000 (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk195.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk184 import full  # noqa: E402

PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
LDE = [0x7C0279C6]
ROP = [0x402016C7]
TST = [0x2BA00012, 0x32080000]


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("lde_full", full(LDE, 0, PROG_P)),
        ("rop_e31", full(ROP, 0, PROG_P, ("lde e6, #0x31",))),
        ("rop_e0", full(ROP, 0, PROG_P, ("lde e6, #0",))),
        ("tst_e31", full(TST, 0, PROG_P, ("lde e6, #0x31",))),
        ("tst_e0", full(TST, 0, PROG_P, ("lde e6, #0",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out195"))
