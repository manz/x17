"""Three-hundred-and-sixty-third round: what clears p9 in a run of words band loop.

82cd2ff2 b2d03002 sets p9 every pass (1508) and 10808017 20000000 .. jumps back to 40229a07 on p9 (1494); silicon's packet 0
leaves after two passes (e13 0x30 -> 0x2E), x17 never does.  The band tails 402efba7 .. 403f046b,
402ef587 .. 403ee20b and 402ef587 .. 403ebfcb hold the unmeasured x15 / x10 / x19 / x12 words the loop
runs each pass: each runs in census.py's _a frame (73 slots, mark last), A and B seeds, p all P.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk363.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x402EFBA7, [0x402EFBA7]),
    (0x80000015A36EE900, [0x80000015, 0xA36EE900]),
    (0x4080001061640001, [0x40800010, 0x61640001]),
    (0x100091D0000081FF, [0x100091D0, 0x000081FF]),
    (0x1C00001910048141, [0x1C000019, 0x10048141, 0x00C40000, 0x00010010]),
    (0x94000012A0028512, [0x94000012, 0xA0028512]),
    (0x402EF587, [0x402EF587]),
    (0xC0000015A56D5100, [0xC0000015, 0xA56D5100]),
    (0x8080001061640000, [0x80800010, 0x61640000]),
    (0x100091D0000101FF, [0x100091D0, 0x000101FF]),
    (0x9C00001910048141, [0x9C000019, 0x10048141, 0x00C60000, 0x00018010]),
    (0x08000012A0010511, [0x08000012, 0xA0010511]),
    (0x402EF58701, [0x402EF587]),
    (0xC0000015A36D5100, [0xC0000015, 0xA36D5100]),
    (0x808000106164000001, [0x80800010, 0x61640000]),
    (0x100091D0000081FF01, [0x100091D0, 0x000081FF]),
    (0x9C0000191004814101, [0x9C000019, 0x10048141, 0x00C60000, 0x00018010]),
    (0x08000012A001051101, [0x08000012, 0xA0010511]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag in ((False, "A"), (True, "B")):
                for p in (0, 1):
                    i += 1
                    words, _ = C.kit(word, shift, p, "a")
                    name = "%04x_%s_%d" % (q, tag, p)
                    K.write(out, name, words)
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out363"))
