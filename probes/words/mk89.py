"""Eighty-ninth round: what does a word x17 refuses as ldi2 do?

80000010 30f87c05 (0x10 with a class-001 second; x17's ldi2 path refuses it; the disassembler's
guess is bcc #0, #5).  mk11's regs files (312 bytes): seeds 0 / 1 with p all 1, seeds 0 with p all 0.
A jump would show as a damaged dump in the files whose p takes it.

    python3 -I mk89.py [OUTDIR]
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

W = [0x80000010, 0x30F87C05]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (j, p) in enumerate(((0, 1), (1, 1), (0, 0)), 1):
            K.write(out, "wa_s%d_p%d" % (j, p), M11.regs(W, j, p, i))
            f.write("%d wa_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out89"))
