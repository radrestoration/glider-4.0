#!/bin/bash -e
# Runs the C64 version in VICE (x64sc). Doesn't build anything: it runs the
# disc found next to this script (a release zip) or in build/ (the source
# tree - make c64-disk makes it).
#   ./run-c64.sh          glider-c64.d81: the whole house (VICE's 1581)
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
[ "$1" = "--d64" ] && EXT=d64

DISC=
for f in glider-c64.$EXT build/glider-c64.$EXT; do
    [ -f "$f" ] && { DISC="$PWD/$f"; break; }
done
if [ -z "$DISC" ]; then
    echo "no glider-c64.$EXT here or in build/ - run make c64-disk"
    exit 1
fi

exec "$X64SC" -VICIIfilter 0 +drive8truedrive -virtualdev8 -autostart "$DISC"
