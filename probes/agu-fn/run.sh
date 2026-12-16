#!/bin/zsh
# P6 on silicon: 8 results (Y:0x700..0x70F) per file, two repeats.  Wedge risk on fn 16..31: one fn and run a file.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 32
