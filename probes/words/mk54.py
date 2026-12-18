"""Fifty-fourth round: an ALAC word after the ptst fix.

w137_sJ  44dfb076 007610b0 e0d60000 (an ALAC decoder now stops on it; on silicon s11 went 0x10 -> 1
         across it).  mk11's regs files, p all 0 (312 bytes).

    python3 -I mk54.py [OUTDIR]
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

W137 = [0x44DFB076, 0x007610B0, 0xE0D60000]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, j in enumerate((0, 1), 1):
            K.write(out, "w137_s%d" % j, M11.regs(W137, j, 0, i))
            f.write("%d w137_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out54"))
