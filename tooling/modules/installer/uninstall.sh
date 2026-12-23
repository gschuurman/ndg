#!/bin/sh
# MENU-TITLE: Uninstall NDG from the head unit (back to stock)
# MENU-DESC: Stops wireless Android Auto and the boot services, removes ndg.service + ndg-early.service, NDG's launch order (/rw_data/applaunch-config.json), every fast-boot RAM bind and /rw_data/ndg, and gives the car's Wi-Fi back to its own network manager. Then it checks that nothing is left. Nothing on /app was ever changed.
# ALWAYS BACK TO STOCK: this script does NOT rely on the installed copy being complete or on which NDG version installed
# it - every artifact any NDG version can leave is removed by name here, and a final check reports anything that is left.
# What NDG can leave behind, all of it handled below:
#   /etc/systemd/system/ndg.service (+ wants link)        installer         (on / : remounted rw for the delete)
#   /etc/systemd/system/ndg-early.service (+ wants link)  fast boot
#   /rw_data/applaunch-config.json (+ .ndg-owner)         fast boot launch order (only if it is NDG's: sha recorded)
#   RAM binds from /run/.ndg_fb over /app files           fast boot (live only; found via /proc/self/mountinfo)
#   /rw_data/ndg                                          the installed tree, its logs and state
#   connman [WiFi] Enable=false                           the AA hotspot turns the car's Wi-Fi off while it runs; a
#                                                         power-off mid-session can leave that saved -> put back to the
#                                                         state recorded at install (/rw_data/.ndg-stock-wifi; default on)
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"
# uninstall removes $DEST, where _common placed our log; keep the log off $DEST so it survives the delete
OUT="/tmp/.ndg_uninstall-$$"; mkdir -p "$OUT" 2>/dev/null; L="$OUT/log.txt"
st(){ printf '%s %s\n' "$(ts)" "$*" > "$ISTAT"; echo "$*" >>"$L"; }
sec "INSTALLER uninstall"

[ "$(id -u)" = 0 ] || { st "error: must run as root"; finish 2; }

# A hub tap runs this INSIDE ndg.service (the button runner is a child of payload.sh). Step 1 stops ndg.service, and
# systemd stops a service by killing every process in it - this script included: on the car the tap then "did nothing"
# (killed before the first change, no status). So first leave ndg.service: re-run as our own transient unit
# (systemd-run, in the car's systemd 225); if that is not possible, move this process out of the service's cgroup.
in_ndg_cg(){ grep -qE 'ndg(-early)?\.service' /proc/self/cgroup 2>/dev/null; }
if [ "${1:-}" != --detached ] && in_ndg_cg; then
  SELF=$(cd "$(dirname "$0")" 2>/dev/null && pwd)/$(basename "$0")
  st "uninstall: starting (leaving the NDG boot service first)..."
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --unit="ndg-uninstall-$$" /bin/sh "$SELF" --detached >>"$L" 2>&1; then
    echo "re-started as transient unit ndg-uninstall-$$ (log: /tmp/.ndg_uninstall-<pid>/log.txt)" >>"$L"; exit 0
  fi
  echo "systemd-run not possible - moving pid $$ out of ndg.service's cgroup instead" >>"$L"
  for c in /sys/fs/cgroup/systemd/cgroup.procs /sys/fs/cgroup/cgroup.procs; do [ -w "$c" ] && echo $$ > "$c" 2>>"$L" && break; done
  in_ndg_cg && { st "error: uninstall could not leave the NDG boot service (it would be stopped with it) - nothing was changed. Reboot and try again, or uninstall from the stick"; finish 3; }
  exec >>"$L" 2>&1 </dev/null   # the runner (our parent) dies with ndg.service: never write to its pipe again
fi

EUNIT="$UNIT_DIR/ndg-early.service"; EWANTS="$UNIT_DIR/multi-user.target.wants/ndg-early.service"
CFG=/rw_data/applaunch-config.json
ndg_cfg(){ [ -f "$CFG" ] && [ "$(sha256sum "$CFG" 2>/dev/null | cut -c1-64)" = "$(cat "$CFG.ndg-owner" 2>/dev/null)" ]; }
ndg_binds(){ grep ' /\.ndg_fb/' /proc/self/mountinfo 2>/dev/null | awk '{print $5}'; }   # field 4 = source in tmpfs, 5 = mountpoint
WANT_WIFI=$(cat "$STOCKWIFI" 2>/dev/null); [ "$WANT_WIFI" = off ] || WANT_WIFI=on   # the car's Wi-Fi before NDG
wifi_wrong(){ [ "$WANT_WIFI" = on ] && wifi_saved_off; }
leftovers(){ _lo=""
  for f in "$UNIT" "$WANTS" "$EUNIT" "$EWANTS"; do [ -e "$f" ] || [ -L "$f" ] && _lo="$_lo $f"; done
  [ -d "$DEST" ] && _lo="$_lo $DEST"; ndg_cfg && _lo="$_lo $CFG"; [ -f "$CFG.ndg-owner" ] && _lo="$_lo $CFG.ndg-owner"
  [ -n "$(ndg_binds)" ] && _lo="$_lo binds:$(ndg_binds | tr '\n' ' ')"
  [ -f "$STOCKWIFI" ] && _lo="$_lo $STOCKWIFI"; wifi_wrong && _lo="$_lo connman:WiFi-saved-off"
  echo "$_lo"; }

if [ -z "$(leftovers)" ]; then st "nothing to uninstall - the head unit is already stock"; inst_status; finish 0; fi
echo "found:$(leftovers)" >>"$L"

# 1) stop wireless Android Auto FIRST, while its own script still runs: its teardown takes the hotspot down and gives
#    wlan0 back to connman (stopping ndg.service first would kill that script and leave the car's Wi-Fi in hotspot mode)
st "uninstall 1/5: stopping wireless Android Auto..."
if [ -f /tmp/.ndg_ap_wpa.pid ]; then
  touch /tmp/.ndg_aa_stop; i=0; while [ $i -lt 20 ] && [ -f /tmp/.ndg_ap_wpa.pid ]; do sleep 1; i=$((i+1)); done
  if [ -f /tmp/.ndg_ap_wpa.pid ]; then   # its script is gone/stuck: the same restore, done here
    echo "AA session did not stop in ${i}s - restoring Wi-Fi directly" >>"$L"
    kill "$(cat /tmp/.ndg_ap_udhcpd.pid 2>/dev/null)" "$(cat /tmp/.ndg_ap_wpa.pid 2>/dev/null)" 2>/dev/null; sleep 1
    while iptables -D INPUT -i wlan0 -p tcp --dport 5288 -s 10.10.0.0/24 -j ACCEPT 2>/dev/null; do :; done
    while iptables -D INPUT -p tcp --dport 5288 -j DROP 2>/dev/null; do :; done
    while iptables -D INPUT -i wlan0 -p udp --dport 67 -j ACCEPT 2>/dev/null; do :; done
    ip addr flush dev wlan0 2>/dev/null; ip link set wlan0 down 2>/dev/null; iw dev wlan0 set type managed 2>/dev/null; ip link set wlan0 up 2>/dev/null
    T 6 connmanctl enable wifi >>"$L" 2>&1; T 6 systemctl start supplicantmanager.path >>"$L" 2>&1
    rm -f /tmp/.ndg_ap_wpa.pid /tmp/.ndg_ap_udhcpd.pid
  else echo "wireless AA stopped (${i}s)" >>"$L"; fi
fi
# a power-off during an AA session can leave the car's Wi-Fi saved as off: back to how it was before NDG (recorded at install)
if wifi_wrong; then
  T 6 connmanctl enable wifi >>"$L" 2>&1; sleep 1
  # connman not up / no Wi-Fi technology right now: fix the saved setting itself (connman reads it at its next start)
  wifi_wrong && sed -i '/^\[WiFi\]/,/^\[/s/^Enable=false/Enable=true/' "$CONNS" 2>>"$L"
  echo "connman had Wi-Fi saved as off (left by the AA hotspot); it was on before NDG -> $(wifi_wrong && echo 'STILL off' || echo on)" >>"$L"
fi
rm -f "$STOCKWIFI"

# 2) stop the boot services (we are not part of them any more, see the top)
st "uninstall 2/5: stopping the NDG boot services..."
if command -v systemctl >/dev/null 2>&1; then
  systemctl stop ndg.service ndg-early.service >>"$L" 2>&1   # (no 'disable': / is read-only; the links are deleted below)
fi

# 3) fast boot: RAM binds over car files (live; they would be gone at the next boot anyway), NDG's launch order
st "uninstall 3/5: removing fast-boot changes..."
for m in $(ndg_binds | sort -r); do umount "$m" 2>>"$L" || umount -l "$m" 2>>"$L"; echo "unbound $m" >>"$L"; done
ndg_cfg && rm -f "$CFG" && echo "removed NDG's launch order $CFG" >>"$L"
rm -f "$CFG.ndg-owner"; rm -rf /run/.ndg_fb

# 4) the units (remount / rw only for this), then the installed tree
st "uninstall 4/5: removing the boot services and /rw_data/ndg..."
root_rw
rm -f "$UNIT" "$WANTS" "$EUNIT" "$EWANTS"
root_restore
command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload >>"$L" 2>&1
rm -rf "$DEST" "$DEST.new" "$DEST.old"
sync

# 5) verify: report stock only when nothing NDG wrote is left
st "uninstall 5/5: checking nothing is left..."
[ -f "$CFG" ] && echo "note: $CFG is still there - it is not NDG's (no matching .ndg-owner), left alone" >>"$L"
LO=$(leftovers)
if [ -n "$LO" ]; then
  st "error: not fully stock - left:$LO (could / be remounted rw?) - run Uninstall again"
else
  st "UNINSTALLED - the head unit is stock again (verified: no NDG units, files, launch order or binds; nothing on /app was changed). Reboot (pinhole) to finish: the NDG tile disappears then."
fi
inst_status
finish 0
