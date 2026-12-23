"""Three-hundred-and-ninety-eighth round: which loop word clears p6 when e13 reaches 0.

ck25 / ck29: the 00000000 24840060 .. loop leaves at e13 = 0 (47 passes, twice per packet); its close, 0004e956 0118000d ..'s
x16 jump, branches on p6, and x17 has no p6 writer in the loop.  Kit 361 saw 002001d6 13402040 .. (e13 <- e13 -
1) leave p6 at 0 from p all 0 with e13 0x10D0, so a writer that only fires at zero needs p all 1.
census.py's _a frame, gen.py seeds, then e13 = R13 = E, p all 1.  The loop's jump words (00000000 24840060 ..,
00000010 ba040200, 2c024008, 487ee48b, 0004e956 0118000d ..) are left out: they would leave the kit with p set.
  QQQQ_E   the word at 0xQQQQ alone, e13 = R13 = E (2, 1, 0).
Read 292 bytes.  Wipe first.

    python3 -I mk398.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0x002001D613402040: [0x002001D6, 0x13402040, 0xA1ABA700],
    0x0BC000123E080078: [0x0BC00012, 0x3E080078],
    0x0BC000123608007001: [0x0BC00012, 0x36080070],
    0x4A6FA16701: [0x4A6FA167],
    0x02CD35F2A010000101: [0x02CD35F2, 0xA0100001],
    0x00028A3866A4000001: [0x00028A38, 0x66A40000, 0x00000046, 0x54211680],
    0x0BCD20B22BB80388: [0x0BCD20B2, 0x2BB80388],
    0x0BCDB55236180068: [0x0BCDB552, 0x36180068],
    0x001801D600002160: [0x001801D6, 0x00002160, 0xA18AEB00],
}


def kit(words, e):
    setup = ["lde e13, #%#x" % e, "rimm R13, #%#x" % e]
    w = C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, words in W.items():
            for e in ((2, 1, 0) if q == 0x002001D613402040 else (1, 0)):
                i += 1
                name = "%04x_%d" % (q, e)
                K.write(out, name, kit(words, e))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out398"))
