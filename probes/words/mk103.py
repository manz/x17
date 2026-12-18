"""Hundred-and-third round: what lets 1336's loop end?

1336: 9c034359 00080595 52000110 0000002c; kits 101 / 101b / 102 never got past q + 0x1C
(R8 / e8 / s8 = 0 or 3 changed nothing).  Where it ran in a longer program the body ran once and
went on; there the stream was on and the body ended inside a six-word x02 at q + 0x1A
(00000442 20000000 00000001 00180000 001e0848 c00007c4).  Body: s3 += s4 (s4 = 1, s3 = 0), s3 into
slot 0 (inside the body, so it lands whether the loop ends, stalls or runs on), nops, [that x02 at
q + 0x1A]; after it 0x456 into slot 1.  Slot 0 = passes (1: one pass then a stall; more: a loop),
slot 1 = 0x456 once past the loop (8 bytes).  NAME.stream is fed with sm1run -s (enable: ldi s12, #1; ldi s14, #4;
ld0e.sen, as mk75).
  ctl       neither
  str       stream on and fed (12 34 .. F0 repeated)
  x02       the x02 at the end, no stream
  x02_str   both

    python3 -I mk103.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

LOOP = [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]
X02 = [0x00000442, 0x20000000, 0x00000001, 0x00180000, 0x001E0848, 0xC00007C4]
PATTERN = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32
CASES = (("ctl", False, False), ("str", True, False), ("x02", False, True), ("x02_str", True, True))


def enable():
    return K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]


def kit(stream, x02):
    w = K.seeds() + K.asm(*K.p_all(0)) + (enable() if stream else [])
    w += K.asm("ldi s3, #0", "ldi s4, #1", "ldi s5, #0x456") + [K.NOP, K.NOP]
    body = K.asm("alu s3, s3, s4, #14") + K.out_s(3, 0)
    if x02:
        body += [K.NOP] * (0x16 - len(body)) + X02
    else:
        body += [K.NOP] * (0x18 - len(body))
    w += LOOP + body + [K.NOP, K.NOP]
    return w + K.out_s(5, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, stream, x02) in enumerate(CASES, 1):
            K.write(out, name, kit(stream, x02))
            if stream:
                with open(os.path.join(out, name + ".stream"), "wb") as s:
                    s.write(PATTERN)
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out103"))
