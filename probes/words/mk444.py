"""Four-hundred-and-forty-fourth round: a run of words.

ck51: inside 00029dd7 37208000 ..'s call (1588) 40229226 matches and 017519c0 00000088 .. does not (e1 0x2E8D, s15
0x11C3, p2 1 on silicon).  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk439.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0x420291AFA6500000, [0x420291AF, 0xA6500000]),
    (0x4202924FA8500000, [0x4202924F, 0xA8500000]),
    (0x4202918FA2500000, [0x4202918F, 0xA2500000]),
    (0x420291CFA4500000, [0x420291CF, 0xA4500000]),
    (0x4202920FAA500000, [0x4202920F, 0xAA500000]),
    (0x4202926FAC500000, [0x4202926F, 0xAC500000]),
    (0x420291EFB0500000, [0x420291EF, 0xB0500000]),
    (0x420290CFAE500000, [0x420290CF, 0xAE500000]),
    (0x420290EFBC500000, [0x420290EF, 0xBC500000]),
    (0x4202910FB4500000, [0x4202910F, 0xB4500000]),
    (0x4202912FB8500000, [0x4202912F, 0xB8500000]),
    (0x4202914FBA500000, [0x4202914F, 0xBA500000]),
    (0x4202916FB6500000, [0x4202916F, 0xB6500000]),
    (0x43E0001908010000, [0x43E00019, 0x08010000, 0x00001B24, 0x68580000]),
    (0x07C0001224080000, [0x07C00012, 0x24080000]),
    (0x07C0001228080018, [0x07C00012, 0x28080018]),
    (0x07C0001222080030, [0x07C00012, 0x22080030]),
    (0x07C000122608000801, [0x07C00012, 0x26080008]),
    (0x4405D186, [0x4405D186]),
    (0x9C05D4552BE39990, [0x9C05D455, 0x2BE39990]),
    (0x0000000300000080, [0x00000003, 0x00000080, 0x07806000, 0x00000001, 0x0008D078, 0x20D00100]),
    (0x9C05D4B529E3A190, [0x9C05D4B5, 0x29E3A190]),
    (0x000000030000010007804000, [0x00000003, 0x00000100, 0x07804000, 0x02800001, 0x000AD078, 0x20000100]),
    (0x017469C000000008, [0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004]),
    (0x017519C000000088, [0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out444"))
