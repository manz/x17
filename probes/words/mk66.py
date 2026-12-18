"""Sixty-sixth round: does this x03 clear p1?

wa_*  80000003 20000009 07402000 8a980008 0000c004 041c0100 (x03, 6 words): on silicon p1 goes
        1 -> 0 across it, where x17 leaves p1.  mk11's regs files (seeds 0 / 1) with p all 1 and
        with p all 0 (312 bytes).

    python3 -I mk66.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)

WA = [0x80000003, 0x20000009, 0x07402000, 0x8A980008, 0x0000C004, 0x041C0100]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j, p in ((0, 1), (1, 1), (0, 0)):
            i += 1
            K.write(out, "wa_s%d_p%d" % (j, p), M11.regs(WA, j, p, i))
            f.write("%d wa_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out66"))
