"""Thirty-seventh round: a predicated slot and more points for an s8 result.

wa (28200017 60012d50 61fcb804) only did R5 += 0x400 with p all 0, while on silicon it has also
done s1 += 0x800 and s3 <- 2: predicated on some p.
  wa_p1_sJ            p all 1, mk11's regs files
wb (3e02f230 e02014c3) wrote e6 <- 0x1791 and s8 <- 0x923 / 0xFFFBD9 (s9 was 0x923 / 0xFFFDD9).
  wb_rJ               mk.py's regs files, seed sets 2 and 3 (pseudo-random), p all 0
All 312 bytes.

    python3 -I mk37.py [OUTDIR]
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
MK = M11.MK

WA = [0x28200017, 0x60012D50, 0x61FCB804]
WB = [0x3E02F230, 0xE02014C3]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j in (0, 1):
            i += 1
            K.write(out, "wa_p1_s%d" % j, M11.regs(WA, j, 1, i))
            f.write("%d wa_p1_s%d one 312\n" % (i, j))
        for j in (2, 3):
            i += 1
            K.write(out, "wb_r%d" % j, MK.regs("wb", WB, j, 0, i))
            f.write("%d wb_r%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out37"))
