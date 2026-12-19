#!/bin/sh
# MENU-TITLE: Install NDG to the head unit (boots without the USB stick)
# MENU-DESC: Copies this NDG build to /rw_data/ndg and adds a boot service so NDG (including wireless Android Auto) starts at every boot with NO stick in. Remounts / for a moment to write one service file; nothing on /app is changed. Fully reversible with Uninstall. After this the VarUpgrade stick is only a recovery tool.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER install"

[ "$(id -u)" = 0 ] || { st "error: must run as root"; finish 2; }
[ -d /rw_data ] || { st "error: /rw_data not present on this unit"; finish 2; }

SRC=$(cd "$USB_ROOT" 2>/dev/null && pwd)
[ -n "$SRC" ] && [ -f "$SRC/payload.sh" ] && [ -f "$SRC/ndg-build.conf" ] || { st "error: NDG build tree not found to install from"; finish 2; }
[ "$SRC" = "$DEST" ] && { st "already running from the head unit - use Update to refresh"; inst_status; finish 0; }

VER=$(bv "$SRC" NDG_VER); NAME=$(bv "$SRC" NDG_NAME)
st "installing $NAME v$VER -> $DEST"

# 1) copy the build tree to a staging dir, then swap it in atomically. Skip the user's own + per-run data.
rm -rf "$DEST.new" 2>/dev/null; mkdir -p "$DEST.new" || { st "error: cannot write to /rw_data"; finish 4; }
( cd "$SRC" && for item in * .[!.]*; do
    [ -e "$item" ] || continue
    case "$item" in logs|payloads|recordings|VarUpgrade|ndg-switch.conf) continue;; esac
    cp -a "$item" "$DEST.new/" 2>/dev/null
  done )
[ -f "$DEST.new/payload.sh" ] && [ -f "$DEST.new/modules/installer/_boot.sh" ] || { st "error: copy to /rw_data failed"; rm -rf "$DEST.new"; finish 4; }
chmod -R u+rwX "$DEST.new" 2>/dev/null

rm -rf "$DEST.old" 2>/dev/null; [ -d "$DEST" ] && mv "$DEST" "$DEST.old"
if mv "$DEST.new" "$DEST"; then rm -rf "$DEST.old"; else [ -d "$DEST.old" ] && mv "$DEST.old" "$DEST"; st "error: could not move staging into place"; finish 4; fi

# 2) the boot service (remount / rw only for the unit write, then back to ro)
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

if inst_present; then
  st "installed $NAME v$VER - starts at the next boot, no stick needed (test now with: systemctl start ndg.service)"
else
  st "error: service file not written (could not remount / rw?) - tree is at $DEST but will not auto-start"
fi
inst_status
finish 0
