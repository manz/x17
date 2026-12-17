"""Round four: do a decode arm's Y stores reach the dump at all?

mk3's decode arms (sm1run -2 0x18) completed, yet no marker landed, not even in the control that
only stores and halts.  Here, with no jumps:
  plain   pass 1 (q 0): Y:0x702 = 0x0101, halt.  Decode arm (q 0x18): Y:0x700 = 0x0777, halt.
          Expected dump: 0777 xxxx 0101 ...
  p1only  pass 1 as plain; the decode arm halts at once.  Expected: Y:0x700 unwritten, 0x702 = 0x0101.
  sty     as plain, the decode arm's store through x17.sty e1 (the stop-free store) instead of st.y.
Read 16 bytes, each with `-2 0x18`.

    python3 -I mk4.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

ENTRY = 0x18


def image(dec):
    q = {}
    p1 = K.asm("ldi s9, #0x101") + K.store(9, K.YOUT + 2) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    assert len(p1) <= ENTRY
    q.update(enumerate(p1))
    q.update((ENTRY + i, w) for i, w in enumerate(dec + K.asm("x17.halt") + [K.NOP, K.NOP]))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = {
        "plain": K.asm("ldi s10, #0x777") + K.store(10, K.YOUT) + [K.NOP],
        "p1only": [],
        "sty": K.asm("ldi s3, #0x777", "lde e1, #%#x" % K.YOUT) + [K.NOP] + K.asm("x17.sty e1, #3, #0") + [K.NOP],
    }
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, dec) in enumerate(files.items(), 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(dec))
            f.write("%d %s one 16 -2 0x18\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out4"))
