"""What later rounds use of kit 215: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
WORDS = (
    ("w0000001900040000", [0x00000019, 0x00040000, 0xAE010EE3, 0x15201980]),
    ("m177d", [0x000001C0, 0x000C0000, 0x00008242, 0x20000001, 0x02000060, 0x00200008, 0x00000000]),
    ("w02c02012a0000003", [0x02C02012, 0xA0000003]),
    ("w1142a817b20ce19c", [0x1142A817, 0xB20CE19C, 0x40002C00]),
    ("w40c00748", [0x40C00748]),
    ("w42ed60e7", [0x42ED60E7]),
    ("w840c3592a0128510", [0x840C3592, 0xA0128510]),
)
