"""Can one bundle hold a running MAC and a second operation?  Normal flow, one bundle a file,
the sweep's dump (../sweep/mk.py layout) plus X read-backs in slots 76..79: read 320 bytes.

Every file: seeds, X:[A1] = 0x100 and X:[A4..A7] = 0x444, 0x555, 0x666, 0x777 (s15 as scratch,
then reseeded), xd primed by a pure X load of X:[A1] (x03.tap0 s9, #1, s0, s0, s0, then s9
and A1 reseeded), the bundle, the dump, then X:[A4..A7] read back (x03.tap0) into slots 76..79.

a_*  the x03 tap (mode 5 running MAC, x03.tap s3, #1, s7, s12, s11) with more fields set.
  a_tap           control: the plain tap.
  a_alu_opNN[_xK] the tap plus x03.alu's head fields (s5 <- op NN of s6, s8): head[18:15] = 5,
                  [14:11] = 6, [29:26] = 8, [10:5] = NN.  _x names extra bits from x03.alu's
                  template (outside the head) also set: all, or one of s1b8 s1b10 s2b14 s3b19
                  s3b27 s4b15 s5b24 s5b25 s5b26.
  a_st_enE_hH     the tap plus x03.xst's enable s5[19:18] = E (1..3) and head[31:30] = H.  The
                  xst source field (s1[31:29], s2[0]) is the tap's sHi (s12) and its A field
                  s1[2:0] the tap's An (1), so a store lands at A<4 + H> (X read-backs 76..79).
b_*  x00.mac (multiply s4 <- s1 * s2 beside a MAC into s5 over x_s = s3), the operands 16-bit
     (b16) or 24-bit (b24, s1..s3 loaded wide):
  b_W_mM_xlL      mode s1[13:11] = M (0..7), xl s4[15:13] = L (0: xd << 8, the primed 0x100;
                  4: s4 as the low half).

    python3 -I mk.py [OUTDIR]
"""
import functools
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
SW = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(SW)

XVALS = {1: 0x100, 4: 0x444, 5: 0x555, 6: 0x666, 7: 0x777}
EXTRA = {"s1b8": (1, 8), "s1b10": (1, 10), "s2b14": (2, 14), "s3b19": (3, 19), "s3b27": (3, 27),
         "s4b15": (4, 15), "s5b24": (5, 24), "s5b25": (5, 25), "s5b26": (5, 26)}
WIDE = {1: 0x3456AB, 2: -0x29C3E1, 3: 0x12F00D}


@functools.cache
def pre():
    w = list(K.seeds())
    for k, v in XVALS.items():
        w += K.asm("ldi s15, #%#x" % v, "stx A%d, s15" % k)
    w += K.asm("x03.tap0 s9, #1, s0, s0, s0", "ldi s15, #0xf23", "ldi s9, #0x923", "lda A1, #0x210")
    return tuple(w)


@functools.cache
def tail():
    w = list(SW.dump())
    for i, k in enumerate((4, 5, 6, 7)):
        w += K.asm("x03.tap0 s9, #%d, s0, s0, s0" % k) + [K.NOP] + K.out_s(9, 76 + i)
    return tuple(w)


@functools.cache
def word(line):
    return tuple(K.asm(line))


def probe(bundle, index, setup=()):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(pre()) + list(setup)
            + [K.NOP, K.NOP] + list(bundle) + [K.NOP, K.NOP] + list(tail()))


def tap_alu(op, extras=()):
    w = list(word("x03.tap s3, #1, s7, s12, s11"))
    w[0] |= 5 << 15 | 6 << 11 | 8 << 26 | op << 5
    for s, b in extras:
        w[s] |= 1 << b
    return w


def tap_st(en, h):
    w = list(word("x03.tap s3, #1, s7, s12, s11"))
    w[5] = (w[5] & ~(3 << 18)) | en << 18
    w[0] |= h << 30
    return w


def mac(mode, xl):
    w = list(word("x00.mac s4, s5, s1, s2, s3, #0, #0"))
    w[1] = (w[1] & ~(7 << 11)) | mode << 11
    w[4] = (w[4] & ~(7 << 13)) | xl << 13
    return w


def file_list():
    out = [("a_tap", list(word("x03.tap s3, #1, s7, s12, s11")), ())]
    for op in (0x0E, 0x06, 0x01):
        out.append(("a_alu_op%02x" % op, tap_alu(op), ()))
        out.append(("a_alu_op%02x_xall" % op, tap_alu(op, EXTRA.values()), ()))
    for name, sb in EXTRA.items():
        out.append(("a_alu_op0e_x%s" % name, tap_alu(0x0E, [sb]), ()))
    for en in (1, 2, 3):
        for h in (0, 3):
            out.append(("a_st_en%d_h%d" % (en, h), tap_st(en, h), ()))
    wide = tuple(x for k, v in WIDE.items() for x in K.asm(*K.load24(k, v)))
    for tag, setup in (("b16", ()), ("b24", wide)):
        for mode in range(8):
            for xl in (0, 4):
                out.append(("%s_m%d_xl%d" % (tag, mode, xl), mac(mode, xl), setup))
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, setup) in enumerate(file_list(), 1):
            K.write(out, name, probe(b, i, setup))
            f.write("%d %s %s\n" % (i, name, " ".join("%08x" % x for x in b)))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out"))
