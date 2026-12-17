"""Sweep list for the head classes x17 has no length for (low5 0x1A-0x1F): print it to stdout.

Each bundle is the head, then seven one-syllable markers.  A head of n syllables takes markers
1..n-1 as its own; the rest run.  Set s writes ldi s<k>, #0x10 + k; set e writes lde e<k+1>,
#0x2000 + k (another class, other bits in the swallowed syllables).  The first marker whose
register changed gives n; a file that hangs gives the stall point through the host's q.
Heads: the class alone and with bit 31, 30 or 29 set (the sweep hung on syllable bits 29-31).

    python3 -I lengths.py > LIST && zsh run.sh LIST
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

MARKERS = {
    "s": K.asm(*("ldi s%d, #%#x" % (k, 0x10 + k) for k in range(1, 8))),
    "e": K.asm(*("lde e%d, #%#x" % (k + 1, 0x2000 + k) for k in range(1, 8))),
}
TOPS = {"0": 0, "b31": 1 << 31, "b30": 1 << 30, "b29": 1 << 29}


def main():
    for m, words in MARKERS.items():                        # control: a nop head, every marker runs
        print("C05_%s %s" % (m, " ".join("%08x" % w for w in [K.NOP] + words)))
    for low5 in range(0x1A, 0x20):
        for t, bits in TOPS.items():
            for m, words in MARKERS.items():
                assert len(words) == 7
                print("L%02x_%s_%s %s" % (low5, t, m, " ".join("%08x" % w for w in [low5 | bits] + words)))


if __name__ == "__main__":
    main()
