"""Five-hundred-and-ninety-third round: the AAC words of 0x880 .. 0xA8F and 0x1796 .. 0x17DE no kit has read.

Not on packet 3's route so far: the other codebooks' and window shapes' handlers.  Kit 592's sweep.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk593.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk592 import sweep  # noqa: E402

WORDS = [
    ("9dc", [0x83000017, 0x00000010, 0x2000006A]),
    ("9e6", [0xA0148A10, 0x40140274]),
    ("9ee", [0x94146610, 0x4814010A]),
    ("9f1", [0x40168070, 0x47660000]),
    ("9f3", [0xA6000010, 0xAA97292C]),
    ("9f7", [0x06000019, 0x00046200, 0x00000008, 0x37800000]),
    ("9fb", [0xA1538019, 0x37C4050D, 0x00000000, 0xE0000001]),
    ("a3d", [0x040238AF, 0xA00C0048]),
    ("a3f", [0x0C02FB4F, 0xA00C0210]),
    ("a43", [0x00000010, 0xA0072920]),
    ("a48", [0x04404014, 0xC2000218]),
    ("a4a", [0x00008002, 0x00000000, 0x00060A00, 0x00000000, 0x00062830, 0xC00C4200]),
    ("a52", [0x14CA8130, 0x80404000]),
    ("a55", [0x01FF8397, 0x60F05980, 0xEA00A000]),
    ("a58", [0x30000016, 0x80002003, 0x8A000036]),
    ("a5b", [0x00000018, 0x21040000, 0x00000066, 0x4031AA80]),
    ("a5f", [0x80A00019, 0x02045004, 0x02460000, 0x0C232A82]),
    ("a64", [0x00BF5802, 0x00000080, 0x00060600, 0x30200000, 0x00121808, 0xC50C1A00]),
    ("a6b", [0x00400018, 0x00042080, 0x01303000, 0x8C622C01]),
    ("a6f", [0xFFFC01E0, 0x0000E837, 0x100C0418, 0x003000A0, 0x02126000, 0x16000002, 0x5203506A]),
    ("a76", [0xCC82A9D5, 0xA1600180]),
    ("a78", [0x51430056, 0x4C00200A, 0x2C000001]),
    ("a80", [0x50E30136, 0x5400200C, 0x26000001]),
    ("a86", [0x9C00100E, 0x30060301]),
    ("a88", [0x0D4298D7, 0x00C42700, 0xCA200000]),
    ("a8b", [0xD80319D9, 0xBEE00380, 0x12C00000, 0xCC000882]),
    ("a8f", [0x20402014, 0xC2000218]),
    ("aae", [0xB8000016, 0x00058002, 0xE6000030]),
    ("ab1", [0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E420000, 0x00000100]),
    ("ab7", [0x4C0A8135, 0xA1600301]),
    ("1796", [0x00A00110, 0xA8048000]),
    ("1798", [0x00156A10, 0x4014010D]),
    ("179a", [0x00000019, 0x0002A018, 0x330000CA, 0xC8000580]),
    ("179e", [0x0C000019, 0x082C0030, 0x00000200, 0x6B600000]),
    ("17a2", [0xA0143210, 0x4014026E]),
    ("17ab", [0xA0000010, 0xB626D2C9]),
    ("17af", [0x0000000F, 0xA0202858]),
    ("17b2", [0x04000010, 0xA697E3EC]),
    ("17b4", [0x98421813, 0x2BE0AF02]),
    ("17be", [0x00000002, 0x0002A038, 0x000000AC, 0x60000000, 0x00000006, 0x40020000]),
    ("17c4", [0x14A29412, 0xA5906001]),
    ("17c6", [0x59538017, 0xA8000505, 0x000A007A]),
    ("17c9", [0x00000003, 0x00000170, 0x0140A000, 0x57001405, 0x01004835, 0x30300100]),
    ("17cf", [0x990301F0, 0x00028000]),
    ("17d1", [0x00000002, 0xC0000170, 0x0004A000, 0x75000002, 0x00044835, 0x30001E00]),
    ("17d7", [0x990301F0, 0x000281FE]),
    ("17d9", [0x00000016, 0x01800040, 0x21FFD62C]),
    ("17de", [0x00000017, 0x360000E0, 0x41F50622]),
    ("17e3", [0x00000017, 0x36040080, 0x41F18623]),
]


def rows():
    return sweep(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out593"))
