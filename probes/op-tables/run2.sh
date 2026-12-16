#!/bin/zsh
# mk2's 173 files; six_w1 has 64 results, c3n 24, pcf 16, aa 16: read 256 bytes of Y from 0x700.
cd ${0:a:h}
python3 -I mk2.py out2 && zsh ../kitrun.sh out2 256
