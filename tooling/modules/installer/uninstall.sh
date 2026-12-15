#!/bin/sh
# MENU-TITLE: Uninstall NDG from the head unit (back to stock)
# MENU-DESC: Stops the boot service and removes /etc/systemd/system/ndg.service and /rw_data/ndg. The head unit is stock again - nothing on /app was ever changed. A wireless-AA session running right now keeps going until the next unplug/reboot.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
# uninstall removes $DEST, where _common placed our log; keep the log off $DEST so it survives the delete
OUT="/tmp/.ndg_uninstall-$$"; mkdir -p "$OUT" 2>/dev/null; L="$OUT/log.txt"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER uninstall"

[ "$(id -u)" = 0 ] || { st "error: must run as root"; finish 2; }

if [ ! -f "$UNIT" ] && [ ! -d "$DEST" ]; then st "nothing to uninstall - the head unit is already stock"; inst_status; finish 0; fi

if command -v systemctl >/dev/null 2>&1; then
  systemctl stop ndg.service >>"$L" 2>&1
  systemctl disable ndg.service >>"$L" 2>&1
fi

root_rw
rm -f "$UNIT" "$WANTS"
root_restore
command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload >>"$L" 2>&1

rm -rf "$DEST"
sync

if [ -f "$UNIT" ] || [ -d "$DEST" ]; then
  st "error: could not fully remove (unit=$([ -f "$UNIT" ] && echo left || echo gone) dir=$([ -d "$DEST" ] && echo left || echo gone)) - check / was remounted rw"
else
  st "uninstalled - the head unit is stock again (nothing on /app was changed)"
fi
inst_status
finish 0
