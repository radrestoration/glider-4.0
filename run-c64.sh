#!/bin/bash -e
# Runs the C64 version in VICE (x64sc). Doesn't build anything: it runs the
# disc found next to this script (a release zip) or in build/ (the source
# tree - make c64-disk makes it).
#   ./run-c64.sh          glider-c64.d81: The House, both files (VICE's 1581)
#   ./run-c64.sh --house house-of-doom   glider-c64-house-of-doom.d81: another house (every disc is the whole game:
#                         the program is the same, the room files are the house's)
#   ./run-c64.sh --d64    glider-c64.d64: the rooms that fit one 1541 side
# Tool paths: tools.cfg next to this script, if there (tools.cfg.tmpl).
#
# +drive8truedrive -virtualdev8: VICE's ROM-less virtual drive, which
# loads straight from the image (no drive ROM needed) - so load times in
# VICE are NOT those of a real drive; the strip shows them anyway.
cd "$(dirname "$0")"
[ -f tools.cfg ] && . ./tools.cfg
X64SC=${X64SC:-x64sc}
X64SC=${X64SC/#\~/$HOME}

EXT=d81
NAME=glider-c64
[ "$1" = "--d64" ] && EXT=d64
[ "$1" = "--house" ] && { NAME=glider-c64-$2; shift 2; }

DISC=
for f in $NAME.$EXT build/$NAME.$EXT; do
    [ -f "$f" ] && { DISC="$PWD/$f"; break; }
done
if [ -z "$DISC" ]; then
    echo "no $NAME.$EXT here or in build/ - run make c64-disk"
    exit 1
fi

exec "$X64SC" -VICIIfilter 0 +drive8truedrive -virtualdev8 -autostart "$DISC"
