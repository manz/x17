"""Four-hundred-and-sixty-eighth round: AAC 0x1CEF to 0x1D37, word by word.

With 1610 the route stops at 0x1D02; 0x1CE2-style x18s and 0x1D27 have no form either.  Kit 463's
frame for each word (alone, A / B seeds, p all 0 / 1; Y:[e_k] = 0x0A00 + k / 0x0D00 + k,
X:[A_k] = 0x0E0000 + k).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk468.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x1CEF, [0xA4000017, 0x2002A004, 0xC0004C01]),
    (0x1CF2, [0x00000002, 0x00002000, 0x00082A6E, 0x01000004, 0x00126A09, 0x00004A00]),
    (0x1CF8, [0x00000003, 0xDF802119, 0x181C0E2E, 0x1800000E, 0x00000300, 0x001C4000]),
    (0x1CFE, [0x80600018, 0x72343004, 0x32300006, 0xE60481D6]),
    (0x1D02, [0x1C400018, 0x52373502, 0x12360004, 0xE60201E4]),
    (0x1D06, [0x38000012, 0xA0070557]),
    (0x1D08, [0xA4000017, 0x2002A004, 0xC0005C01]),
    (0x1D0B, [0x00000002, 0x00002000, 0x008002E4, 0x001840A8, 0x40120300, 0x09010201]),
    (0x1D11, [0x00000002, 0x80002028, 0x00A204A4, 0x08000006, 0x00080200, 0x00C00E00]),
    (0x1D17, [0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800]),
    (0x1D1D, [0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80]),
    (0x1D23, [0x10004019, 0xA4641D00, 0x03802000, 0x40020000]),
    (0x1D27, [0x08600019, 0x081F0011, 0x00001A40, 0x64230000]),
    (0x1D2B, [0x00000002, 0x00000110, 0x008C0000, 0x10380005, 0x00102820, 0xC1004A00]),
    (0x1D31, [0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000]),
    (0x1D37, [0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk463.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out468"))
