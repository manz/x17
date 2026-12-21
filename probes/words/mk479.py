"""Four-hundred-and-seventy-ninth round: where each Y address lands in the host window.

pkt_k1 (one packet, window peek 0x22030000..0x2203FFFF) holds x17's Y:0x2E80 + n at window
cell 0x2E80 + 2n, and Y:0xFDxx at cell 0x3Fxx (sm1_isa.md: Y:0xFDFF at 0x2203FFFE, Y:0xFD94 at
0x2203FF28); low Y reads linear.  One row: the program stores marker 0x5A00 + i at Y address i of
ADDRS (s14 <- marker, lde e1, the dump's st.wr #0x3e00, e1, #0xe), then halts.  Readout: the whole
64 KiB window, one peek, after a scrub.  Each marker's cell gives that address's fold.

    python3 -I mk479.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402

STORE = [0x2007C00F, 0x21C38000]  # st.wr #0x3e00, e1, #0xe: Y:[e1] <- s14
ADDRS = (
    [0x0100, 0x0800, 0x1000, 0x1800, 0x2000, 0x2800, 0x2E00, 0x2E7F]
    + list(range(0x2E80, 0x2E90))
    + [0x2EA0, 0x2EC0, 0x2EFF, 0x2F00, 0x2F40, 0x2F80, 0x2FFF, 0x3000, 0x3400, 0x3800, 0x3C00, 0x3F00, 0x3FFF]
    + [0x4000, 0x5000, 0x6000, 0x8000, 0xA000, 0xC000, 0xE000, 0xF000, 0xFC00, 0xFD00]
    + [0xFD80, 0xFD81, 0xFD90, 0xFDA0, 0xFDC0, 0xFDFE, 0xFE00, 0xFF00, 0xFFFF]
)


def kit():
    w = []
    for i, a in enumerate(ADDRS):
        w += K.asm("ldi s14, #%#x" % (0x5A00 + i), "lde e1, #%#x" % a) + STORE
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "ymap", kit())
    with open(os.path.join(out, "INDEX"), "w") as f:
        f.write("1 ymap window 65536\n")
    with open(os.path.join(out, "ADDRS"), "w") as f:
        f.write("".join("%d %04x %04x\n" % (i, 0x5A00 + i, a) for i, a in enumerate(ADDRS)))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out479"))
