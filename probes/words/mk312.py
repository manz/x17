"""Three-hundred-and-twelfth round: which band-pass word reads 3 stream bits?

Packet 0 is 21 00 03 40 68 1c: silicon reads 30a72404 00a0051a ..'s 8 bits at bit 21 on band pass 1 and at 32
on pass 2, and the tail's c0000016 00040007 .. getb at 43 (A15 7), so each pass reads 3 bits x17 does not.
Every x16 / x19 bundle a pass runs (and 30a72404 00a0051a .. itself), alone after the stream enable (kit 126),
then a 16-bit-wide probe: x16.getb of 8 bits into A15 (c0000016 00040007 .. with S2[7:4] = 7).  The
stream is 12 34 56 78 9A BC DE F0 repeated, so A15 names the bits the word took: 0x12 none,
0x24 1, 0x48 2, 0x91 3, 0x23 4, 0x46 5, 0x8D 6, 0x1A 7, 0x34 8, 0x68 9, 0xD1 10, 0xA2 11.
Read 4 bytes (slot 0 = A15).  A timeout: the word jumped or wedged.
  qXXX   the word at q 0xXXX;   none   no word

    python3 -I mk312.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402

PAT = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32
PROBE = [0xC0000016, 0x00040007, 0xE0000070]
WORDS = {
    0x2C00001900060614: [0x2C000019, 0x00060614, 0x0858A000, 0x21F20000],
    0x30A7240400A0051A: [0x30A72404, 0x00A0051A, 0x10000000, 0x08300000, 0x80000838, 0x3300001D],
    0xB0A689D600A04500: [0xB0A689D6, 0x00A04500, 0x60002180],
    0x9C00001600150000: [0x9C000016, 0x00150000, 0xEC100000],
    0x80A5D83601008000: [0x80A5D836, 0x01008000, 0x80000100],
    0x2000001949E803A9: [0x20000019, 0x49E803A9, 0x00000000, 0xE4000001],
    0x0000001900100129: [0x00000019, 0x00100129, 0x00000400, 0xE4000403],
    0x00000019FFF00129: [0x00000019, 0xFFF00129, 0x00000403, 0xE4000403],
    0x6BB: [0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001],
    0x6E8: [0x00000FF9, 0x00240000, 0x17010993, 0x04000000],
    0x1000001600000391: [0x10000016, 0x00000391, 0x61FEE001],
    0x0000001654640000: [0x00000016, 0x54640000, 0x4002E740],
    0x003801D618A82040: [0x003801D6, 0x18A82040, 0xA042A100],
    0x0000001601181848: [0x00000016, 0x01181848, 0x80012800],
    0x9C00001600850003: [0x9C000016, 0x00850003, 0xFEB50007],
    0x2400001900060814: [0x24000019, 0x00060814, 0x00022000, 0x21D38000],
    0x1E000019500D0603: [0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030],
    0x8600001900061214: [0x86000019, 0x00061214, 0x09E42000, 0x21D38000],
    0x1C007FF610870606: [0x1C007FF6, 0x10870606, 0x4C000140],
    0x00C0001966041006: [0x00C00019, 0x66041006, 0x02D80000, 0x06543000],
    0x300000F617065380: [0x300000F6, 0x17065380, 0x6E002034],
    0x0000001670040000: [0x00000016, 0x70040000, 0xE0856C06],
    0x0000001900040000: [0x00000019, 0x00040000, 0xAE010EE3, 0x15201980],
}


def kit(word):
    # 30a72404 00a0051a .. jumps + 0x28 after two delay bundles: land on the probe.
    pad = 0x28 - len(word) if word and word[0] == 0x30A72404 else 3
    return K.seeds() + ENABLE + word + [K.NOP] * pad + PROBE + [K.NOP, K.NOP] + K.out_a(15, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("none", [])] + [("q%x" % q, w) for q, w in sorted(WORDS.items())]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, kit(w))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out312"))
