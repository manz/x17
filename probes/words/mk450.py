"""Four-hundred-and-fiftieth round: what 017519c0 00000088 ..'s p3 clear reads.

Kit 449 / ck54: from the route's registers 017519c0 00000088 .. leaves p3 = 0 (R5, s15, e1 inert); kit 444's
seed frames left p3 = 1.  So it tests something zero on the route and not in gen.py's seeds.
Each file is kit 449's "one" with a single register the route has at 0 set to its gen.py (A)
seed:  s_K, e_K, R_K, A_K.  Read 292 bytes.  Wipe first.

    python3 -I mk450.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402
import mk449  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one", mk449.kit(mk449.C43))]
    for k in range(1, 16):
        if mk449.S[k - 1] == 0 and k != 13:
            rows.append(("s%d" % k, mk449.kit(mk449.C43, s=mk443.bump(mk449.S, k - 1, 0x100 * k + 0x23))))
        if mk449.E[k - 1] == 0:
            rows.append(("e%d" % k, mk449.kit(mk449.C43, e=mk443.bump(mk449.E, k - 1, 0x1000 + 0x10 * k))))
        if mk449.R[k - 1] == 0:
            rows.append(("r%d" % k, mk449.kit(mk449.C43, r=mk443.bump(mk449.R, k - 1, 0x3000 + k))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out450"))
