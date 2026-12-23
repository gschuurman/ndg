#!/bin/sh
# MENU-TITLE: Update the installed NDG to the stick's version
# MENU-DESC: Replaces the NDG installed on the head unit (/rw_data/ndg) with the build on the plugged-in USB stick. Use after plugging a stick that has a newer version. Reversible like Install; nothing on /app is changed.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER update"

[ "$(id -u)" = 0 ] || { st "error: must run as root"; finish 2; }
inst_present || { st "NDG is not installed on the head unit yet - use Install"; finish 2; }

SRC=$(find_stick_build) || { st "no NDG build found on a USB stick to update from"; finish 2; }
[ "$SRC" = "$DEST" ] && { st "only the installed copy is present - plug a stick with the new build"; finish 0; }
[ -f "$SRC/payload.sh" ] && [ -f "$SRC/ndg-build.conf" ] || { st "error: stick build tree incomplete"; finish 2; }

VER=$(bv "$SRC" NDG_VER); NAME=$(bv "$SRC" NDG_NAME); IV=$(bv "$DEST" NDG_VER)
st "updating head unit: v$IV -> $NAME v$VER (from $SRC)"

rm -rf "$DEST.new" 2>/dev/null; mkdir -p "$DEST.new" || { st "error: cannot write to /rw_data"; finish 4; }
( cd "$SRC" && for item in * .[!.]*; do
    [ -e "$item" ] || continue
    case "$item" in logs|payloads|recordings|VarUpgrade|ndg-switch.conf) continue;; esac
    cp -a "$item" "$DEST.new/" 2>/dev/null
  done )
# keep the head unit's own boot caches (AA-first start: hotspot name + Wi-Fi present; firmware hash cache) across the update
for _k in .ndg_aa_boot .fpcache; do [ -f "$DEST/$_k" ] && [ ! -f "$DEST.new/$_k" ] && cp -p "$DEST/$_k" "$DEST.new/$_k" 2>/dev/null; done
[ -f "$DEST.new/payload.sh" ] && [ -f "$DEST.new/modules/installer/_boot.sh" ] || { st "error: copy to /rw_data failed"; rm -rf "$DEST.new"; finish 4; }
chmod -R u+rwX "$DEST.new" 2>/dev/null

rm -rf "$DEST.old" 2>/dev/null; mv "$DEST" "$DEST.old"
if mv "$DEST.new" "$DEST"; then rm -rf "$DEST.old"; else mv "$DEST.old" "$DEST"; st "error: could not swap in the new build"; finish 4; fi

# refresh the unit (paths are unchanged, but keep it in step with any new _boot.sh)
record_stock_wifi
root_rw
write_unit
drop_stale_fastboot
# >>> mod:fastboot
[ -f "$DEST/modules/fastboot/_unit.sh" ] && { . "$DEST/modules/fastboot/_unit.sh"; fb_write_unit; }
# <<< mod:fastboot
root_restore
sync
command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload >>"$L" 2>&1

st "updated to $NAME v$VER (was v$IV) - active at the next boot"
inst_status
finish 0
