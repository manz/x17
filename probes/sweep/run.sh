#!/bin/zsh
# Sweep on silicon: run.sh LIST [OUTDIR]; 76 results (304 bytes of Y from 0x700) a file, two repeats.
# Bundles that stall on a stream or jump away wedge or skip the dump: run them in their own list.
cd ${0:a:h}
O=${2:-out}
python3 -I mk.py $1 $O && zsh ../kitrun.sh $O 304
