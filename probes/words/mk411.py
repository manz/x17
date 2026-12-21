"""Four-hundred-and-eleventh round: every AAC route word from 0xF18 to 0xF7D.

With 1557 (0xEC8's p6) the route falls through 0xEE4 as silicon does and runs on to 0xF18, an
x18 x17 refuses; kit 365 stopped there.  A sweep: each word alone, census.py's _a frame, gen.py
(A) and shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at AAC q 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk411.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0xF18, [0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004]),
    (0xF1C, [0x10000019, 0x082C0010, 0x00000200, 0x64240000]),
    (0xF20, [0x408002CA]),
    (0xF21, [0x40E29546]),
    (0xF22, [0x00001002, 0x00000000, 0x06C06000, 0x00000000, 0x000EC908, 0x00904200]),
    (0xF28, [0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143, 0x00000000, 0xC2000110, 0x21000000]),
    (0xF2F, [0x0C001808]),
    (0xF31, [0x1200000C]),
    (0xF32, [0x10000019, 0x1B880318, 0x00020000, 0xEC000001]),
    (0xF36, [0x11365016, 0x0000051B, 0x6001A000]),
    (0xF39, [0x80152CCB]),
    (0xF3A, [0x0000018F, 0xA0201058]),
    (0xF3C, [0x200C2808]),
    (0xF3F, [0xE0200070, 0xBA060009]),
    (0xF41, [0x00000019, 0x0002A068, 0x22000062, 0xDA000200]),
    (0xF45, [0x00600310, 0xA007B1A0]),
    (0xF47, [0x005001D9, 0x0002A038, 0x330060A6, 0xDA000280]),
    (0xF4B, [0x416EA1E7]),
    (0xF4C, [0xE8600110, 0xAF46000C]),
    (0xF4E, [0x00000019, 0x0002A360, 0x330000A6, 0xCE002A80]),
    (0xF52, [0x5C026D46]),
    (0xF53, [0x402CAEE7]),
    (0xF54, [0x414002EA]),
    (0xF55, [0x422CA187]),
    (0xF56, [0x00025953, 0x2A030F00]),
    (0xF58, [0x402CAEE7]),
    (0xF59, [0x8150AEEB]),
    (0xF5A, [0x80841EAC]),
    (0xF5B, [0x51E000CB]),
    (0xF5E, [0x41600F67]),
    (0xF5F, [0x82C0A012, 0xA0000000]),
    (0xF61, [0x808A0DEC]),
    (0xF62, [0x5040008B]),
    (0xF65, [0x000C99CB]),
    (0xF66, [0x4C402B0B]),
    (0xF69, [0x41EC2187]),
    (0xF6A, [0x4E000019, 0x00061215, 0x89CD2000, 0x21B08000]),
    (0xF6E, [0xA4151810, 0x5A14012D]),
    (0xF70, [0x0017B550, 0x4E160003]),
    (0xF72, [0x00600710, 0x74464800]),
    (0xF74, [0x38001801, 0x0002A585, 0xE8010000, 0x00000020, 0x00000000, 0xC3000910, 0x35001002]),
    (0xF7B, [0x12600210, 0xB4F6000C]),
    (0xF7D, [0x3897D001, 0x0072A525, 0xD8010000, 0x0050002F, 0x00000000, 0xC2000920, 0x31000000]),
]


def kit(words, shift, p):
    w = C.seeds(shift) + K.asm(*K.p_all(p)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, words in WORDS:
            for s in "AB":
                for p in (0, 1):
                    i += 1
                    name = "%04x_%s_%d" % (q, s, p)
                    K.write(out, name, kit(words, s == "B", p))
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out411"))
