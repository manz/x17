"""Three-hundred-and-fifth round: the 0x6..eb jump form (618000eb, 0x4B7, 0x567).

Silicon reaches 00000000 204c0008 .. twice in packet 0; x17 once.  6040d9eb and 0x567 6040c3eb carry a
[20:5] offset to c405daa6 (+0x6CF / +0x61F), and 618000eb one to c405daa6 (+7); x17 has no
decode for the form and runs them as nops.  Kit 216's frame.  Read 276 bytes.
  b7f_p0 b7f_p1 b7f_prog   618000eb (+7: markers R3 .. R5 skipped if taken after slots R1, R2)
  w4b7_p0 w4b7_p1 w4b7_prog 6040d9eb (+0x6CF lands outside the frame: a timeout = taken)

    python3 -I mk305.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402
from mk285 import PP  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for name, w in (("618000eb", 0x618000EB), ("w6040d9eb", 0x6040D9EB)):
        for tag, ps in (("p0", ()), ("p1", ALL_P), ("prog", PP)):
            files.append(("%s_%s" % (name, tag), frame([w], ps=ps)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out305"))
