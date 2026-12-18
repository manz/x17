"""Fifty-fifth round: the next ALAC word.

w13a_sJ  840410f6 00f50300 f7428020 (an ALAC decoder now stops on it; on silicon e8 0 -> 0xFD83 =
         e7 somewhere in the next bundles).  mk11's regs files, p all 0 (312 bytes).

    python3 -I mk55.py [OUTDIR]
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

W13A = [0x840410F6, 0x00F50300, 0xF7428020]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, j in enumerate((0, 1), 1):
            K.write(out, "w13a_s%d" % j, M11.regs(W13A, j, 0, i))
            f.write("%d w13a_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out55"))
