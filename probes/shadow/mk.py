"""A zero-head x00 over 0xB5B5B5B5 syllables (uninitialised SRAM in a halt's shadow, facts
1233, 1234), taken apart, and whether a shadow bundle's register writes reach the next arm.

slot files (the sweep's dump, ../sweep/mk.py layout): the zero x00 with only part painted.
  p_sN     syllable N painted (N = 1..6)
  p_sNsM   syllables N and M painted
  p_sNbK   byte K of syllable N painted
carry and count files, run with a second arm (sm1run -2 0; -n reloads the blob each run), read 512 bytes (to Y:0x7FF):
  Every arm first adds 1 to Y:0x7F2 (s12, s13 as scratch), so 0x7F2 counts the arms that
  entered at q 0 without the replay list being reloaded in between.
  cnt: no flag; each arm counts, then runs the dump (no seeds) and halts.
  carry_paint / carry_zero: arm 1 sets the flag Y:0x7F0 to 1, seeds, then halts at q = 5 mod 8
  with the painted (or a zero) x00 as shadow bundle 1 and a zero x00 as bundle 2.  Arm 2 enters
  at q 0 again, reads the flag, and jumps to the sweep dump at q 0x800 without seeding: the dump
  shows what arm 1 left.  The branch reads the flag into s12 and tests it into p14 (ptst op
  0x1E), and loads e15 with the flag's address, so s12, e15 and p14 are the branch's own.
  The replay list zeroes the flag before arm 1.

    python3 -I mk.py [OUTDIR]
"""
import importlib.util
import itertools
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
SW = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(SW)

PAINT = 0xB5B5B5B5
HALT = [0x00000017, 0x31308000, 0xA0000000]
FLAG = 0x7F0
COUNT = 0x7F2
ARM2 = 0x800
PTST_S12 = 0x40000000 | 14 << 26 | 15 << 21 | 10 << 15 | 12 << 11 | 0x1E << 5 | 0x0D  # p14 <- s12 != 0


def painted(syls=(), bytes_=()):
    b = [0] * 7
    for s in syls:
        b[s] = PAINT
    for s, k in bytes_:
        b[s] |= 0xB5 << (8 * k)
    return b


def slot_list():
    out = []
    for n in range(1, 7):
        out.append(("p_s%d" % n, painted([n])))
    for n, m in itertools.combinations(range(1, 7), 2):
        out.append(("p_s%ds%d" % (n, m), painted([n, m])))
    for n in range(1, 7):
        for k in range(4):
            out.append(("p_s%db%d" % (n, k), painted(bytes_=[(n, k)])))
    return out


def count():
    """Y:COUNT += 1 (lde e15 / ldy into s12, + s13 = 1, the st.y pair back)."""
    w = K.asm("lde e15, #%#x" % COUNT) + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP]
    return w + K.asm("ldi s13, #1", "alu s12, s12, s13, #14") + [K.NOP] + K.store(12, COUNT) + [K.NOP]


def zero_runs(body, addrs):
    """The replay list body with a 4-byte zero run in front for each Y address (even)."""
    n = struct.unpack_from("<I", body)[0]
    runs = b"".join(struct.pack("<III", 0x22038000 + 2 * a, 4 | 4 << 28, 0) for a in addrs)
    return struct.pack("<I", n + len(addrs)) + runs + body[4:]


def counted(index):
    w = count() + SW.mark(SW.INDEX, index) + SW.dump() + K.asm("x17.halt")
    return zero_runs(K.lanes_bin(dict(enumerate(w))), [COUNT])


def carry(shadow1, index):
    q = {}
    entry = count() + K.asm("lde e15, #%#x" % FLAG) + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP, PTST_S12]
    entry += K.asm("jmp #3, #14, %d" % (ARM2 - len(entry)))
    entry += [K.NOP, K.NOP]
    arm1 = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + K.asm("ldi s15, #1")
    arm1 += K.store(15, FLAG) + K.seeds() + [K.NOP, K.NOP]
    w = entry + arm1
    while len(w) % 8 != 5:
        w.append(K.NOP)
    w += HALT + shadow1 + [0] * 7
    for i, x in enumerate(w):
        q[i] = x
    for i, x in enumerate(SW.dump() + K.asm("x17.halt")):
        q[ARM2 + i] = x
    return zero_runs(K.lanes_bin(q), [FLAG, COUNT])


def main(out):
    os.makedirs(out, exist_ok=True)
    tail = SW.dump()
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for i, (name, b) in enumerate(slot_list(), 1):
            K.write(out, name, SW.probe(b, tail, i))
            f.write("%d %s %s\n" % (i, name, " ".join("%08x" % x for x in b)))
        for name, sh in (("carry_paint", painted(range(1, 7))), ("carry_zero", [0] * 7)):
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(carry(sh, i))
            f.write("%d %s %s\n" % (i, name, " ".join("%08x" % x for x in sh)))
        i += 1
        with open(os.path.join(out, "cnt.bin"), "wb") as g:
            g.write(counted(i))
        f.write("%d cnt\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out"))
