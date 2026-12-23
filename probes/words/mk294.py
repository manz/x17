"""What later rounds use of kit 294: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
W75 = [0x00C5D899, 0x02142000, 0x25010016, 0x09C63001]
W72 = [0x18C5DAF7, 0xC00E0000, 0x8360040A]
W79 = [0x1C000015, 0x26C383A0]
W71 = [0x42E40227]
ST = ("lde e1, #1", "lde e2, #0x2a70", "lde e3, #0x1f", "lde e4, #0x2ed6", "lde e5, #-1", "lde e6, #0x31",
      "lde e7, #0x60", "lde e8, #9", "lde e9, #0x3fd", "rimm R1, #0x880", "rimm R2, #0x60", "rimm R3, #0x31",
      "rimm R6, #1", "rimm R7, #1", "rimm R10, #1", "rimm R11, #1", "rimm R12, #1", "ldi s3, #0x1f",
      "ldi s4, #4", "ldi s8, #1")
PLANT = ((0x2EC4, 0), (0x2ED6, 1), (0x2ED7, 0x2345), (0x2EC5, 0x55))
