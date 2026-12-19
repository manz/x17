"""Hundred-and-twenty-sixth round: kit 124's sequence with the stream on.

Kits 122-125 (no stream) never gave 1353's sequence s6 = 0x68, though silicon does in a longer
program, where the bit reader is live.  Same sequence and state as kit 124's "dec", with the stream
enabled first (mk75's enable) and fed from NAME.stream (sm1run -s).  Slot 0 = s6.  Read 4 bytes.
  s_ff     stream FF..
  s_00     stream 00..
  s_pat    stream 12 34 56 78 9A BC DE F0 repeated

    python3 -I mk126.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk124", os.path.join(HERE, "mk124.py"))
M124 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M124)

ENABLE = K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]
STREAMS = (("s_ff", b"\xff" * 256), ("s_00", b"\x00" * 256), ("s_pat", bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32))


def kit():
    w = M124.kit(False, False)
    seeds = K.seeds()
    assert w[:len(seeds)] == seeds
    return seeds + ENABLE + w[len(seeds):]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, data) in enumerate(STREAMS, 1):
            K.write(out, name, kit())
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(data)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out126"))
