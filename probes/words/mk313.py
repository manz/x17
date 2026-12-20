"""Three-hundred-and-thirteenth round: which words read silicon's three extra stream bits?

getb8 stubs on band pass 1 put silicon's bit position at 29 through 0x7BD, 30 at 0x823, 31 at
0x18D0 and 32 from 0x92F: three 1-bit reads, one in each stretch (0x7BD .. 0x822,
0x823 .. 0x18CF, 0x18D0 .. 0x92E).  Kit 312's frame (stream 12 34 56 78 .., one word, 3 nops,
the getb8 probe into A15) over every non-nop word x17 runs in those stretches, with p all clear
but p3 (0x7D6 / 0x81B jump on p3 clear; 0x18C9 jumps on p1 set).  A15: 0x12 none, 0x24 1 bit,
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
    0x7BD: [0x003801D6, 0x18A82040, 0xA042A100],
    0x7C0: [0x048989CB],
    0x7C1: [0x043A0008],
    0x7C3: [0x42A41107],
    0x7C4: [0x5180008B],
    0x7C7: [0x1200002C],
    0x7C8: [0x80840DEC],
    0x7C9: [0x5040018B],
    0x7D5: [0x6005D8E6],
    0x7D6: [0x00000003, 0x0E080040, 0x10000000, 0x40000000, 0x00000000, 0x0020C010],
    0x7DC: [0x6405DA86],
    0x7DD: [0x4040032A],
    0x7DE: [0xC0A294B4, 0x42000043],
    0x7E0: [0x1001D008],
    0x7E1: [0x4035380A],
    0x81A: [0x6405DA26],
    0x81B: [0x00000003, 0x0CF40000, 0x10000000, 0x48600000, 0x00000000, 0x0020C000],
    0x821: [0x6405DA66],
    0x822: [0x4080032A],
    0x823: [0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000],
    0x829: [0x00A5D8EF, 0x20A78105],
    0x82B: [0x00A5D8CF, 0x20B180A5],
    0x82D: [0x4462130B],
    0x82E: [0x41400708],
    0x18C5: [0x23A00032, 0x22780000],
    0x18C7: [0xC0147010, 0x4014013B],
    0x18C9: [0x00000003, 0x00680000, 0x18000000, 0x40180000, 0x00000818, 0x30204000],
    0x18CF: [0xCAA0010B],
    0x18D0: [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000],
    0x18D6: [0x80A00010, 0xA80A0000],
    0x18D8: [0x00027557, 0x0006A200, 0x80040400],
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
