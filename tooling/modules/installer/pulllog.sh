#!/bin/sh
# MENU-TITLE: Copy NDG logs to the USB stick
# MENU-DESC: Copies the head unit's saved NDG logs (/rw_data/ndg/logs) onto a plugged-in USB stick, under ndg-logs/<time>/, so you can read them on a computer. Nothing on the car or /app is changed.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER pull-logs"

SRC="$DEST/logs"
[ -d "$SRC" ] || { st "no head-unit NDG logs yet ($SRC) - install, then reboot once"; inst_status; finish 2; }

# a writable USB stick that is NOT the installed copy; prefer the NDG stick (has ndg-build.conf), else the first writable mount
STK=""
for d in /media/usb/*/* /media/usb/* /run/media/*/* /mnt/usb/*/* /mnt/*; do
  [ -d "$d" ] && [ -w "$d" ] || continue
  _rp=$(cd "$d" 2>/dev/null && pwd) || continue
  case "$_rp" in "$DEST"|"$DEST"/*) continue;; esac
  [ -z "$STK" ] && STK="$_rp"
  [ -f "$d/ndg-build.conf" ] && { STK="$_rp"; break; }
done
[ -n "$STK" ] || { st "no writable USB stick found - plug the stick in and try again"; finish 2; }

OUTD="$STK/ndg-logs/$TS"
mkdir -p "$OUTD" 2>/dev/null || { st "error: cannot write to the stick ($STK)"; finish 4; }
_n=$(ls -1 "$SRC" 2>/dev/null | wc -l | tr -d ' ')
cp -a "$SRC"/. "$OUTD"/ 2>/dev/null
# fast boot + AA helper evidence (not under logs/): early.log/heal.log, and the live helper logs of THIS boot
[ -d "$DEST/.fastboot" ] && { mkdir -p "$OUTD/fastboot"; cp -a "$DEST/.fastboot"/. "$OUTD/fastboot"/ 2>/dev/null; cp /run/.ndg_fb/state "$OUTD/fastboot/state.now" 2>/dev/null; }
[ -d /run/ndg_aa ] && { mkdir -p "$OUTD/aa-now"; cp /run/ndg_aa/*.log "$OUTD/aa-now"/ 2>/dev/null
  for _p in AppProjection vbtd-51; do echo "$_p: pid=$(pidof $_p) $(for q in $(pidof $_p); do grep -o 'ndg_[a-z_]*\.so' /proc/$q/maps 2>/dev/null | sort -u | tr '\n' ' '; done)"; done > "$OUTD/aa-now/procs.txt" 2>/dev/null; }
sync
if [ -n "$(ls -A "$OUTD" 2>/dev/null)" ]; then
  st "copied $_n head-unit log session(s) to $(basename "$STK")/ndg-logs/$TS"
else
  st "error: nothing copied (stick full or read-only?)"; finish 4
fi
inst_status
finish 0
