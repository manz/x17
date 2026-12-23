"""Five-hundred-and-eleventh round: 20e5d8af 20e98024's st.y (20e5d8af 20e98024) and p7.

ck111: the route's second pass reaches 1c000015 2ce383b8 with R6 = s6 = s7 = 2 and p7 = 1; 00e5db19 01442000 .. gives p7 0
for R6 = 2 (kits 505, 506, 510), so 20e5d8af 20e98024 between them is the candidate.  Kit 463's frames, p
all 0 / 1, then 20e5d8af 20e98024, kit 476's s9 <- e1 copy:
  1329_<f>_<p>; and A frame, p 0, s6 = s7 = R6 = v first: 1329_v<v>.
Read 292 bytes.  Wipe first.

    python3 -I mk511.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W20E5D8AF20E98024 = [0x20E5D8AF, 0x20E98024]


def rows():
    for f in "AB":
        for p in (0, 1):
            yield "20e5d8af20e98024_%s_%d" % (f, p), [], f == "B", p
    for v in (0, 1, 2, 3, 0x10):
        pre = K.asm("ldi s6, #%d" % v, "ldi s7, #%d" % v, "rimm R6, #%#x" % v)
        yield "20e5d8af20e98024_v%x" % v, pre, False, 0


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre, b, p) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(pre + [K.NOP] + W20E5D8AF20E98024 + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out511"))
