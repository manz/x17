#!/bin/zsh
# Slot files: one arm, the sweep's 304 bytes.  carry_*: run with sm1run -n 2 (two arms), same read.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 304
