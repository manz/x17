"""Three-hundred-and-sixty-first round: the unmeasured a run of words, census frame.

Silicon's packet 0 has e13 0x30 at 0xC9B, 0x2E by 0xE06 and 0xC by 40002a69, where x17 keeps 0x30;
no stub fits inside 466ee167 .. 0004e956 0118000d .. without breaking x17's route, so every unmeasured word on the
route there runs in census.py's frame (_a: s, e2..e15, R, A, p, mark; 73 slots), p all 0, gen.py
(A) and shifted (B) seeds.  A missing mark means the word jumped.
  QQQQ_S    word at 0xQQQQ, seeds S (A or B).
Read 292 bytes.  Wipe first.

    python3 -I mk361.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x466EE167, [0x466EE167]),
    (0x82CD2FF2B2D03002, [0x82CD2FF2, 0xB2D03002]),
    (0x00028A3866740000, [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380]),
    (0x0040001819C28000, [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800]),
    (0x00000162000000000004400038000000, [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC]),
    (0x0BCD20B223B80068, [0x0BCD20B2, 0x23B80068]),
    (0x0BC000D22AF80388, [0x0BC000D2, 0x2AF80388]),
    (0x9C04E9552200298B, [0x9C04E955, 0x2200298B]),
    (0x402DAEE7, [0x402DAEE7]),
    (0x400038E9, [0x400038E9]),
    (0x000001C0000003B8, [0x000001C0, 0x000003B8, 0x01804100, 0xE0500000, 0x27200040, 0x06000008, 0x00000000]),
    (0x0BC000122A08007801, [0x0BC00012, 0x2A080078]),
    (0x0BC000123608007002, [0x0BC00012, 0x36080070]),
    (0x1569A9CB01, [0x1569A9CB]),
    (0x14EA29CB01, [0x14EA29CB]),
    (0x14024008, [0x14024008]),
    (0x090A09CB01, [0x090A09CB]),
    (0x447EC24B, [0x447EC24B]),
    (0x4A6FA167, [0x4A6FA167]),
    (0x02CD35F2A0100001, [0x02CD35F2, 0xA0100001]),
    (0x00028A3866A40000, [0x00028A38, 0x66A40000, 0x00000046, 0x54211680]),
    (0x002000181A828000, [0x00200018, 0x1A828000, 0x0002A200, 0x14006800]),
    (0x00000162000000000004400050000000, [0x00000162, 0x00000000, 0x00044000, 0x50000000, 0x04000808, 0x300410AC]),
    (0x0BCD20B223B8006801, [0x0BCD20B2, 0x23B80068]),
    (0x0BC001922AF80388, [0x0BC00192, 0x2AF80388]),
    (0x1C04E9552A00298E, [0x1C04E955, 0x2A00298E]),
    (0x402DB587, [0x402DB587]),
    (0x0000000024840060, [0x00000000, 0x24840060, 0xB0000000, 0x00500003, 0x57100140, 0x00000010, 0x00000000]),
    (0x002001D613402040, [0x002001D6, 0x13402040, 0xA1ABA700]),
    (0x00000010BA040200, [0x00000010, 0xBA040200]),
    (0x0BC000123E080078, [0x0BC00012, 0x3E080078]),
    (0x0BC000123608007001, [0x0BC00012, 0x36080070]),
    (0x3D69D9CB, [0x3D69D9CB]),
    (0x2CEA59CB, [0x2CEA59CB]),
    (0x2C024008, [0x2C024008]),
    (0x090A11CB, [0x090A11CB]),
    (0x487EE48B, [0x487EE48B]),
    (0x4A6FA16701, [0x4A6FA167]),
    (0x02CD35F2A010000101, [0x02CD35F2, 0xA0100001]),
    (0x00028A3866A4000001, [0x00028A38, 0x66A40000, 0x00000046, 0x54211680]),
    (0x002000181A82800001, [0x00200018, 0x1A828000, 0x0002A200, 0x14006800]),
    (0x0000016200000000000440005000000001, [0x00000162, 0x00000000, 0x00044000, 0x50000000, 0x04000808, 0x300410AC]),
    (0x0BCD20B22BB80388, [0x0BCD20B2, 0x2BB80388]),
    (0x0004E9560118000D, [0x0004E956, 0x0118000D, 0x81FEB200]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag in ((False, "A"), (True, "B")):
                i += 1
                words, _ = C.kit(word, shift, 0, "a")
                name = "%04x_%s" % (q, tag)
                K.write(out, name, words)
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out361"))
