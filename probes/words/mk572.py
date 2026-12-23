"""What later rounds use of kit 572: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

from mk312 import PAT, PROBE  # noqa: E402

STREAMS = {"pat": PAT, "ff": b"\xff" * 256, "esc": b"\x0f\xcb" + b"\xff" * 254, "one": b"\x00\xff" + b"\xff" * 254}
