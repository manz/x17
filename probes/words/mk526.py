"""Five-hundred-and-twenty-sixth round: where 20029e4f 20c38000's store lands.

The route's packet 0 ends with Y:0x0 = 1 in x17 (20029e4f 20c38000's st.wr #0x14F2, e1, #0x6 stores s6 at
Y:[old e1 = 0]) and Y:0x14F3 = 1 on silicon, which x17 never writes; mk98's marker st.wr did land at
Y:[old e1] with lde e1 one bundle before.  Kit 463's frame (p 0), Y:v .. v+1 and 0x14F1 .. 0x14F4
cleared, s6 <- 0x77, e1 <- v, k nops, 20029e4f 20c38000, 41c00628 (st1 Y:[e1]), three nops, then Y:v, v+1,
0x14F1 .. 0x14F4 -> Y:0x700 .. 0x705 and a halt:
  e<v>_<k>: v = 0, 1, 44423030 61648001; k = 0, 1, 3.
Read 292 bytes; cells 0 .. 5.  Wipe first.

    python3 -I mk526.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402

W20029E4F20C3800001 = [0x20029E4F, 0x20C38000, 0x41C00628]
ST9 = [0x2007C00F, 0x21238000]  # Y:[e1] <- s9


def cells(v):
    return [v, v + 1, 0x14F1, 0x14F2, 0x14F3, 0x14F4]


def clear(v):
    w = K.asm("ldi s9, #0")
    for a in cells(v):
        w += K.asm("lde e1, #%#x" % a) + ST9
    return w


def readout(v):
    w = []
    for i, a in enumerate(cells(v)):
        w += K.asm("lde e2, #%#x" % a, "dld s0, A0, s9, e2", "lde e1, #%#x" % (0x700 + i)) + ST9
    return w


def kit(v, k):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP]
    w += clear(v) + K.asm("ldi s6, #0x77", "lde e1, #%#x" % v) + [K.NOP] * k + W20029E4F20C3800001 + [K.NOP] * 3
    return w + readout(v) + K.asm("x17.halt") * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("e%x_%d" % (v, k), v, k) for v in (0, 1, 0x1094) for k in (0, 1, 3)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, v, k) in enumerate(rows, 1):
            K.write(out, name, kit(v, k))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out526"))
