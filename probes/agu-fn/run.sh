#!/bin/zsh
# P6 on silicon: X:0x280..0x287 per file, two repeats.  Wedge risk on fn 16..31: one fn and run a file.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 32
