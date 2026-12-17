#!/bin/zsh
# fields.py's files: one arm each, the sweep's 304 bytes.
cd ${0:a:h}
python3 -I fields.py out_fields && zsh ../kitrun.sh out_fields 304
