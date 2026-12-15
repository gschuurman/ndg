#!/bin/sh
# MENU-TITLE: Test the stick's NDG now (without installing)
# MENU-DESC: Runs the NDG build on the plugged-in USB stick for THIS session only (from RAM, nothing written to /rw_data). The installed version returns at the next reboot. Use it to try a new build before you Update the head unit.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER test-from-stick"

SRC=$(find_stick_build) || { st "no NDG build found on a USB stick to test"; finish 2; }
[ "$SRC" = "$DEST" ] && { st "that is the installed copy on the head unit, not a stick"; finish 0; }
[ -f "$SRC/payload.sh" ] || { st "error: stick build has no payload.sh"; finish 2; }

NAME=$(bv "$SRC" NDG_NAME); VER=$(bv "$SRC" NDG_VER)
st "launching stick build $NAME v$VER for this session (RAM only; reboot returns to the installed version)"
SS=setsid; command -v setsid >/dev/null 2>&1 || SS=""
( cd "$SRC" && NDG_LAUNCHER=teststick $SS sh ./payload.sh ) </dev/null >/dev/null 2>&1 &
finish 0
