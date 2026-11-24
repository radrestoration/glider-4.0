#!/bin/bash -e
# Runs the BBC Master version in b-em. Doesn't build anything: it runs the
# disc image found next to this script (a release zip) or in build/ (the
# source tree - make bbc-disk makes it).
#   ./run-bbc.sh            Master 128, autoboots the disc (SHIFT+BREAK)
#   ./run-bbc.sh --manual   same model, just inserts it; type *RUN !BOOT yourself
# The disc is double-sided (.dsd): the game loads backgrounds from :2.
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
        *) echo "unknown option: $arg" >&2; exit 1 ;;
    esac
done

DISC=
for f in glider-bbc.dsd build/glider-bbc.dsd; do
    [ -f "$f" ] && { DISC="$PWD/$f"; break; }
done
if [ -z "$DISC" ]; then
    echo "no glider-bbc.dsd here or in build/ - run make bbc-disk"
    exit 1
fi

[ -n "$BEM_DIR" ] && cd "$BEM_DIR"
if [ -n "$MANUAL" ]; then
    exec $BEM -m$MODEL -disc "$DISC"
else
    exec $BEM -m$MODEL -disc "$DISC" -autoboot
fi
