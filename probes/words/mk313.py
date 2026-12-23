"""Three-hundred-and-thirteenth round: which words read silicon's three extra stream bits?

getb8 stubs on band pass 1 put silicon's bit position at 29 through 003801d6 18a82040 .., 30 at 01764c02 00000118 .., 31 at
189dd004 0002a504 .. and 32 from 0x92F: three 1-bit reads, one in each stretch (003801d6 18a82040 .. to 4080032a,
01764c02 00000118 .. to caa0010b, 189dd004 0002a504 .. .. 0x92E).  Kit 312's frame (stream 12 34 56 78 .., one word, 3 nops,
the getb8 probe into A15) over every non-nop word x17 runs in those stretches, with p all clear
but p3 (00000003 0e080040 .. / 00000003 0cf40000 .. jump on p3 clear; 00000003 00680000 .. jumps on p1 set).  A15: 0x12 none, 0x24 1 bit,
0x48 2.  Read 4 bytes.  A timeout: the word jumped or waits.
  qXXX   the word at q 0xXXX

    python3 -I mk313.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT, PROBE  # noqa: E402

WORDS = {
    0x003801D618A82040: [0x003801D6, 0x18A82040, 0xA042A100],
    0x048989CB01: [0x048989CB],
    0x043A0008: [0x043A0008],
    0x42A41107: [0x42A41107],
    0x5180008B: [0x5180008B],
    0x1200002C: [0x1200002C],
    0x80840DEC: [0x80840DEC],
    0x5040018B: [0x5040018B],
    0x6005D8E6: [0x6005D8E6],
    0x000000030E080040: [0x00000003, 0x0E080040, 0x10000000, 0x40000000, 0x00000000, 0x0020C010],
    0x6405DA86: [0x6405DA86],
    0x4040032A: [0x4040032A],
    0xC0A294B442000043: [0xC0A294B4, 0x42000043],
    0x1001D008: [0x1001D008],
    0x4035380A: [0x4035380A],
    0x6405DA26: [0x6405DA26],
    0x000000030CF40000: [0x00000003, 0x0CF40000, 0x10000000, 0x48600000, 0x00000000, 0x0020C000],
    0x6405DA66: [0x6405DA66],
    0x4080032A: [0x4080032A],
    0x01764C0200000118: [0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000],
    0x00A5D8EF20A78105: [0x00A5D8EF, 0x20A78105],
    0x00A5D8CF20B180A5: [0x00A5D8CF, 0x20B180A5],
    0x4462130B: [0x4462130B],
    0x4140070801: [0x41400708],
    0x23A0003222780000: [0x23A00032, 0x22780000],
    0xC01470104014013B: [0xC0147010, 0x4014013B],
    0x0000000300680000: [0x00000003, 0x00680000, 0x18000000, 0x40180000, 0x00000818, 0x30204000],
    0xCAA0010B: [0xCAA0010B],
    0x189DD0040002A504: [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000],
    0x80A00010A80A0000: [0x80A00010, 0xA80A0000],
    0x000275570006A200: [0x00027557, 0x0006A200, 0x80040400],
}


def kit(word):
    pre = K.asm(*K.p_all(0), "x18.pset p3")
    return K.seeds() + pre + ENABLE + word + [K.NOP] * 3 + PROBE + [K.NOP, K.NOP] + K.out_a(15, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("q%x" % q, w) for q, w in sorted(WORDS.items())]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, kit(w))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out313"))
