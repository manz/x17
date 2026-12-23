"""Three-hundred-and-eighty-sixth round: where c0000003 20180001 ..'s Y store lands.

Kit 385: c0000003 20180001 .. (c0000003 20180001 180e6000 a2800007 00004002 003ce600, the c0000003 20000001 .. loop's entry)
stores s3 in Y: B rows put 0x191 at Y:[0x858] (e4 0x880 - 0x28?); on the route Y:[0x13C8] = e4
took s3 = 8.  Here c0000003 20180001 .. runs alone, p all 0, gen.py seeds with s3 = 0x4321 and one register
moved; Y is not preset.  Peek Y a run of words for 0x4321.
  c65_base    gen.py seeds (e3 0x1030, e4 0x1040).
  c65_e4      e4 <- 0x1200.
  c65_e3      e3 <- 0x1200.
  c65_e4b     e4 <- 0x1100, e3 <- 0x1180.
Read 292 bytes.  Wipe first.

    python3 -I mk386.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WC000000320180001 = [0xC0000003, 0x20180001, 0x180E6000, 0xA2800007, 0x00004002, 0x003CE600]
ROWS = [("base", []), ("e4", ["lde e4, #0x1200"]), ("e3", ["lde e3, #0x1200"]), ("e4b", ["lde e4, #0x1100", "lde e3, #0x1180"])]


def kit(extra):
    w = C.seeds(False) + K.asm("ldi s3, #0x4321", *extra, *K.p_all(0)) + [K.NOP]
    w += WC000000320180001 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (tag, extra) in enumerate(ROWS, 1):
            name = "c000000320180001_" + tag
            K.write(out, name, kit(extra))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out386"))
