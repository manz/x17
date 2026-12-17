#!/bin/zsh
# 160 files, up to 16 results (64 bytes of Y from 0x700) each, two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 64
