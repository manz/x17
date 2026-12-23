"""Four-hundred-and-ninety-fourth round: where c0000010 28b87f8d's bcc (c0000010 28b87f8d) lands.

Its second word is class 001 (x17 refuses it); kit 490 had it leave whatever p held; checkpoints
cannot sit on it (firstprobe never displaces a branch).  Each row: s14 <- 0x5A5A, a br p0
over a sled to the word (two nop slots), then the word, two nops and halts.  The sled is 140
mk477 markers (lde e1, #0x700 + i; st.wr: Y:[e1] <- s14), each 3 syllables, then a halt, a
3-syllable hop and GAP halts before the word: a landing D syllables back runs the markers from
there on, so the written cells give D = GAP + 6 + 3 * (cells) - (offset into a marker) (a halt
is 3 syllables).
  near: GAP 0 (D 7 .. 426).   far: GAP 0x180 (D 0x187 .. 0x32A; bcc's x4 reading is D 0x1CC).
  ctl: the word replaced by a nop (no cells).
Read 292 bytes.  Wipe first.

    python3 -I mk494.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk477  # noqa: E402

WC000001028B87F8D = [0xC0000010, 0x28B87F8D]
HALT = K.asm("x17.halt")


def kit(word, gap):
    """head, br1 -> hop, slots, sled, halt, hop: br2 -> word, slots, halts (gap), word.  A br's
    offset is 10-bit signed, so far rows take two hops; the halt after the sled stops a landing's
    run before the hop."""
    head = K.asm("ldi s14, #0x5a5a") + [K.NOP]
    sled = []
    for i in range(140):
        sled += K.asm("lde e1, #%#x" % (mk477.CELL + i)) + mk477.STORE
    br1 = len(head)
    hop = br1 + 3 + len(sled) + len(HALT)
    target = hop + 3 + gap
    w = head + K.asm("br #0x0, #%#x" % (hop - br1)) + [K.NOP, K.NOP] + sled + HALT
    assert len(w) == hop and hop - br1 < 0x200 and target - hop < 0x200
    w += K.asm("br #0x0, #%#x" % (target - hop)) + [K.NOP, K.NOP] + HALT * (gap // len(HALT))
    assert len(w) == target
    return w + word + [K.NOP, K.NOP] + HALT * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("near", kit(WC000001028B87F8D, 0)), ("far", kit(WC000001028B87F8D, 0x180)), ("ctl", kit([K.NOP, K.NOP], 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out494"))
