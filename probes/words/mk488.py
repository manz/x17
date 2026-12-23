"""What later rounds use of kit 488: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
WORDS = [
    (0x0884C80420000501, [0x0884C804, 0x20000501, 0x00020000, 0x10000000, 0x00020000, 0x03C40000]),
    (0x2200001900064214, [0x22000019, 0x00064214, 0x884B2008, 0x25E08002]),
    (0x40229086, [0x40229086]),
    (0x48029E46, [0x48029E46]),
    (0x88A7380400C80508, [0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000]),
]
WORD = dict(WORDS)
