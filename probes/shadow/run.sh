#!/bin/zsh
# Slot files: one arm, the sweep's 304 bytes.  carry_* and cnt: sm1run -n 2 (two arms), 512 bytes.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 304
