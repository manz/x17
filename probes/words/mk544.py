"""Five-hundred-and-forty-fourth round: 40800236 00046200 ..'s s2, 00000019 06a00700 ..'s p8 and the words after 06021156 30250300 ...

Kit 542: 40800236 00046200 .. leaves s2 = 0 in both frames (a constant, or a load through A16+, which kit 463
does not seed), and 00000019 06a00700 .. sets p8 in frame A, p 0 (x17 leaves it 0; 2001c008 branches on p8).
  1ff4s_<f>: kit 543's A16 .. A20 seeds and X plants before 40800236 00046200 .., p 0.
  19f0_z<g>: frame A, p 0, with every s / e / R / A (or all four) register 0 before 00000019 06a00700 ...
  19f0_<f>_<p>: B p 0 and A p 1, kit 463's frames.
  <q>_A_0, <q>_B_1, <q>_e (s9 <- e1): the image's multi-syllable words from 0x1FF8, branches left
  out; x17's next stop c0000016 00340000 .. is among them.
Read 292 bytes.  Wipe first.

    python3 -I mk544.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk542  # noqa: E402
import mk543  # noqa: E402

W = dict(mk542.WORDS)
WORDS = [
    (0x1FF8, [0x30250300, 0xE8126130]),
    (0xC002934E00140000, [0xC002934E, 0x00140000]),
    (0x1FFE, [0x00000008, 0x05C02000, 0x00000000, 0x0000C000, 0x8042000C]),
    (0xC000001600340000, [0xC0000016, 0x00340000, 0xE0100030]),
    (0x2007, [0x00234800, 0x00008101, 0x81D08000]),
    (0x9C00001600550000, [0x9C000016, 0x00550000, 0xE4100000]),
    (0xC462119621028002, [0xC4621196, 0x21028002, 0x80000130]),
    (0x2013, [0x00001000, 0x20000000, 0xA0508080]),
    (0x40429D5790028010, [0x40429D57, 0x90028010, 0xA0000004]),
    (0x084211D806088980, [0x084211D8, 0x06088980, 0x00000900, 0x25E08800]),
    (0x00846C00004C0020, [0x00846C00, 0x004C0020, 0x00004000, 0x00000003, 0x10106080, 0x06000030, 0x00000000]),
    (0x2025, [0x09800008, 0x00404580]),
    (0x2029, [0x00208000, 0x803EDF00]),
    (0xC088041120400021, [0xC0880411, 0x20400021]),
    (0xC080041120800023, [0xC0800411, 0x20800023]),
    (0xB802382E10F58100, [0xB802382E, 0x10F58100]),
    (0xB802939610058100, [0xB8029396, 0x10058100, 0xE2A76172]),
    (0xC405D79621000000, [0xC405D796, 0x21000000, 0x80000020]),
    (0x00000000000000000000000020000005, [0x00000000, 0x00000000, 0x20000005, 0x00000020, 0x00000010, 0x00000000]),
    (0x0085D03942142000, [0x0085D039, 0x42142000, 0x01C20020, 0x00000000]),
    (0x9C85D05520838C00, [0x9C85D055, 0x20838C00]),
    (0x428215AF20838202, [0x428215AF, 0x20838202]),
    (0x2000008F20838000, [0x2000008F, 0x20838000]),
    (0x4202900FA2500000, [0x4202900F, 0xA2500000]),
    (0x4202902FA4500000, [0x4202902F, 0xA4500000]),
    (0xFFFFF80260000007, [0xFFFFF802, 0x60000007, 0x00002000, 0x80800000, 0x00024808, 0x00000E00]),
    (0x2086, [0x20010109, 0x60003800]),
]
ZERO = {"s": "ldi s%d, #0", "e": "lde e%d, #0", "R": "rimm R%d, #0", "A": "lda A%d, #0"}


def zero(groups):
    return K.asm(*[ZERO[g] % k for g in groups for k in range(1, 16)]) + [K.NOP] * 2


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1ff4s_%s" % f, mk459.plant(mk543.CELLS) + mk463.kit(mk543.SEED + W[0x4080023600046200], f == "B", 0)) for f in "AB"]
    rows += [("19f0_z%s" % g, mk463.kit(zero(g) + W[0x0000001906A00700], False, 0)) for g in ("s", "e", "R", "A", "seRA")]
    rows += [("0000001906a00700_B_0", mk463.kit(W[0x0000001906A00700], True, 0)), ("0000001906a00700_A_1", mk463.kit(W[0x0000001906A00700], False, 1))]
    for q, w in WORDS:
        rows += [("%04x_A_0" % q, mk463.kit(w, False, 0)), ("%04x_B_1" % q, mk463.kit(w, True, 1)),
                 ("%04x_e" % q, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out544"))
