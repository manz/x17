#!/bin/zsh
# and / alu: 16 / 24 results, norm: 12 results (Y:0x700.., 4 bytes each), two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 96
