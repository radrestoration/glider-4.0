#!/bin/bash -e
# Runs the BBC Master version in b-em. Doesn't build anything: it runs the
# disc image found next to this script (a release zip) or in build/ (the
# source tree - make bbc-disk makes it).
#   ./run-bbc.sh            Master 128, autoboots disc 1 (SHIFT+BREAK)
#   ./run-bbc.sh --disc N   boots disc N (glider-bbc-N.dsd) instead
#   ./run-bbc.sh --manual   same model, just inserts it; type *RUN !BOOT yourself
# The discs are double-sided (.dsd), each with the program and some of the houses: the title's
# Choose house says which disc a house is on - change it with b-em's Disc menu when it asks.
# Tool paths: tools.cfg next to this script, if there (tools.cfg.tmpl).
# BEM_DIR: run b-em from there (where its roms/ are), e.g. BEM=./b-em.
cd "$(dirname "$0")"
[ -f tools.cfg ] && . ./tools.cfg
BEM=${BEM:-b-em}
BEM_DIR=${BEM_DIR/#\~/$HOME}

# b-em model 10 = BBC Master 128 (b-em.cfg [model_10], as in the Undead port).
# Master only: the game needs shadow RAM and four sideways RAM banks.
MODEL=10
MANUAL=
for arg in "$@"; do
    case "$arg" in
        --manual) MANUAL=1 ;;
        --disc) ;;
        [0-9]) N=$arg ;;
        *) echo "unknown option: $arg" >&2; exit 1 ;;
    esac
done

DISC=
NAME=glider-bbc.dsd
[ -n "$N" ] && [ "$N" != 1 ] && NAME=glider-bbc-$N.dsd
for f in $NAME build/$NAME; do
    [ -f "$f" ] && { DISC="$PWD/$f"; break; }
done
if [ -z "$DISC" ]; then
    echo "no $NAME here or in build/ - run make bbc-disk"
    exit 1
fi

[ -n "$BEM_DIR" ] && cd "$BEM_DIR"
if [ -n "$MANUAL" ]; then
    exec $BEM -m$MODEL -disc "$DISC"
else
    exec $BEM -m$MODEL -disc "$DISC" -autoboot
fi
