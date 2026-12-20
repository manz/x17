"""An x17 image's decoder syllables by q (image.zig's container: P sections, rows of four lanes)."""
import struct

DECODER_PASS = 0xFF


def syllables(path, pas=DECODER_PASS):
    """{q: word} for one pass's P sections (lane l of row r is q = 8 * (r // 2) + 2 * l + r % 2)."""
    b = open(path, "rb").read()
    if b[:4] != b"X17I":
        raise SystemExit("%s: not an x17 image" % path)
    n = struct.unpack_from("<H", b, 6)[0]
    off, q = 8, {}
    for _ in range(n):
        kind, p, _, addr, count = struct.unpack_from("<BBHII", b, off)
        off += 12
        nwords = 4 * count if kind == 1 else (count if kind in (2, 3, 4, 6) else 0)
        words = struct.unpack_from("<%dI" % nwords, b, off)
        off += 4 * nwords
        if kind != 1 or p != pas:
            continue
        for r in range(count):
            row = addr + r
            for lane in range(4):
                q[8 * (row // 2) + 2 * lane + row % 2] = words[4 * r + lane]
    return q
