"""Four-hundred-and-thirty-first round: 005001d7 8002a060 .., the second slot of 00007ff6 01180032 ..'s jump.

Kit 430: the jump runs two delay bundles and 10a00012 ae902006's x12 steps e4 and sets p7 (1577).  Yet at
1ca00018 0013e306 .. (ck44) silicon has e4 = 0x3FE and A12 = 0x480: no trace of 005001d7 8002a060 .. (x17: e4 -= 1, A12 += 1,
X:[A12] read), and 005001d7 8002a060 ..'s checkpoint never arrived.  census.py's _a frame:
  route      kit 429's route frame (R11 = 0x400): 00007ff6 01180032 .., 10a00012 ae902006, 005001d7 8002a060 .., nops, marker
             s9 <- 0x99 at J + 0x11, dump at J + 0x12 (mk430's layout)
  route_n    the same with 005001d7 8002a060 .. a nop
  cb_S_P     005001d7 8002a060 .. alone, seeds S, p all P
Read 292 bytes.  Wipe first.

    python3 -I mk431.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk411  # noqa: E402
import mk429  # noqa: E402
import mk430  # noqa: E402

CB = [0x005001D7, 0x8002A060, 0xC0005401]


def route(cb):
    body = mk430.JMP + mk430.X12 + cb
    body += [K.NOP] * (0x11 - len(body)) + K.asm("ldi s9, #0x99")
    dump, _ = C.dump_a()
    return mk429.frame(0x400) + body + dump + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("route", route(CB)), ("route_n", route([K.NOP]))]
    rows += [("cb_%s_%d" % (s, p), mk411.kit(CB, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out431"))
