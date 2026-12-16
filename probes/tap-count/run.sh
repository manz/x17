#!/bin/zsh
# P1 on silicon: 19 results (Y:0x700..0x725) per variant, two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 76
