"""Four-hundredth round: does p1 gate the jumps that close 00000000 24840060 .. loop.

Kit 399 / ck29-ck31: 00000010 ba040200 clears p1 at e13 = 0 (1550) and silicon leaves the loop right after,
with p6 / p5 still 1; no loop word reads p1 in x17's decode.  0004e956 0118000d .. (x16 jump on p6 in x17) fell
through with p6 = 0, p1 = 1.  Here 0004e956 0118000d .. and 00000000 24840060 .. (x00 ctl jump, p5 in x17) run alone with
p all 1 but the listed ps cleared, e13 = R13 = 1.  A row that jumps loses the frame.
census.py's _a frame, gen.py seeds.
  e06_p6X_p1Y   0004e956 0118000d .. with p6 = X, p1 = Y.
  d5f_p5X_p1Y   00000000 24840060 .. with p5 = X, p1 = Y.
Read 292 bytes.  Wipe first.

    python3 -I mk400.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0004E9560118000D = [0x0004E956, 0x0118000D, 0x81FEB200]
W0000000024840060 = [0x00000000, 0x24840060, 0xB0000000, 0x00500003, 0x57100140, 0x00000010, 0x00000000]


def kit(words, clear):
    setup = ["lde e13, #1", "rimm R13, #1"]
    pl = K.p_all(1) + ["x18.pclr p%d" % k for k in clear]
    w = C.seeds(False) + K.asm(*setup, *pl) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for nm, words, pj in (("0004e9560118000d", W0004E9560118000D, 6), ("0000000024840060", W0000000024840060, 5)):
        for x, y in ((1, 0), (1, 1), (0, 0)):
            clear = tuple(k for k, v in ((pj, x), (1, y)) if not v)
            rows.append(("%s_p%d%d_p1%d" % (nm, pj, x, y), words, clear))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, clear) in enumerate(rows, 1):
            K.write(out, name, kit(words, clear))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out400"))
