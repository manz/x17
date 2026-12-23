"""Five-hundred-and-second round: which p 06a00016 00b40034 .. jumps on, and where it lands.

Kit 501: 06a00016 00b40034 8bfff105 writes 06a00016 00040004 ..'s s5 / e8 and, with p all 1, leaves
the kit.  Rows:
  p<k>: kit 463's A frame, p all 0 but p<k>, the word, kit 476's s9 <- e1 copy: an unwritten
        dump means the jump was taken on p<k>.
  back / far / fwd: p all 1 and a marker sled (kit 494's) before the word at 3 .. 426 / 000001c2 80000040 .. ..
        0x326 syllables back, or after it (fwd: the word, two nops, the sled; a landing at
        marker j writes cells j .. 139).  ctl: fwd with nops for the word.
Read 292 bytes.  Wipe first.

    python3 -I mk502.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk477  # noqa: E402

W06A0001600B40034 = [0x06A00016, 0x00B40034, 0x8BFFF105]
HALT = K.asm("x17.halt")


def sled():
    w = []
    for i in range(140):
        w += K.asm("lde e1, #%#x" % (mk477.CELL + i)) + mk477.STORE
    return w


def head():
    return K.asm("ldi s14, #0x5a5a", *K.p_all(1)) + [K.NOP]


def back(word, gap):
    """kit 494's layout with p all 1: head, br1 -> hop, sled, halt, hop: br2 -> word."""
    h = head()
    s = sled()
    br1 = len(h)
    hop = br1 + 3 + len(s) + len(HALT)
    target = hop + 3 + gap
    w = h + K.asm("br #0x0, #%#x" % (hop - br1)) + [K.NOP, K.NOP] + s + HALT
    assert len(w) == hop and hop - br1 < 0x200 and target - hop < 0x200
    w += K.asm("br #0x0, #%#x" % (target - hop)) + [K.NOP, K.NOP] + HALT * (gap // len(HALT))
    assert len(w) == target
    return w + word + [K.NOP, K.NOP] + HALT * 0x40


def fwd(word):
    return head() + word + [K.NOP, K.NOP] + sled() + HALT * 0x40


def rows():
    for k in range(1, 16):
        pre = K.asm("x18.pset p%d" % k)
        yield "p%d" % k, mk463.kit(pre + W06A0001600B40034 + [K.NOP] + mk476.E1S9, False, 0)
    yield "back", back(W06A0001600B40034, 0)
    yield "far", back(W06A0001600B40034, 0x180)
    yield "fwd", fwd(W06A0001600B40034)
    yield "ctl", fwd([K.NOP, K.NOP, K.NOP])


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows(), 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out502"))
