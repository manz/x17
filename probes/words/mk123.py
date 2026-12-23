"""What later rounds use of kit 123: seeds, frames and readouts.  No kit of its own."""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
_spec = importlib.util.spec_from_file_location("words_mk122", os.path.join(HERE, "mk122.py"))
M122 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M122)
WORD, YCELLS, copy_e = M122.WORD, M122.YCELLS, M122.copy_e
SLOT1, SLOT2, LAND = [0xB0A689D6, 0x00A04500, 0x60002180], [0x8050302B], [0x80362A8B]
