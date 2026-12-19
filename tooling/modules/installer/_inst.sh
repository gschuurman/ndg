# NDG installer — shared helpers. Sourced AFTER _common.sh by install/update/uninstall/teststick/_watch.
# REVERSIBLE BY DESIGN: the only persistent things NDG ever writes are the directory /rw_data/ndg (our own), the
# systemd unit /etc/systemd/system/ndg.service (+ wants symlink), with fast boot also ndg-early.service (+ link) and
# /rw_data/applaunch-config.json (+ .ndg-owner), and /rw_data/.ndg-stock-wifi (the car's Wi-Fi state before NDG).
# Nothing on /app or any vendor file is written (fast boot's changes to car files are RAM binds). uninstall.sh removes
# every one of these by name, restores the Wi-Fi state, and verifies nothing is left.
DEST=/rw_data/ndg
UNIT_DIR=/etc/systemd/system
UNIT="$UNIT_DIR/ndg.service"
WANTS="$UNIT_DIR/multi-user.target.wants/ndg.service"
IJSON=/tmp/.ndg_install.json
ISTAT=/tmp/.ndg_install_status

# read a field from an NDG build dir's ndg-build.conf
bv(){ sed -n "s/^$2=//p" "$1/ndg-build.conf" 2>/dev/null | head -n 1 | tr -d '"\\' | tr -d '[:cntrl:]'; }
jss(){ printf '%s' "$1" | tr -d '"\\' | tr -d '[:cntrl:]'; }   # JSON-safe string

# remount / read-write for a unit write, then back to read-only if it was ro. Pair root_rw / root_restore.
ROOT_WAS_RO=0
root_rw(){ ROOT_WAS_RO=0
  case " $(awk '$2=="/"{print $4}' /proc/mounts 2>/dev/null | tr ',' ' ') " in
    *" ro "*) mount -o remount,rw / 2>/dev/null && ROOT_WAS_RO=1 ;;
  esac; }
root_restore(){ [ "$ROOT_WAS_RO" = 1 ] && mount -o remount,ro / 2>/dev/null; ROOT_WAS_RO=0; }

# write the systemd unit + its wants symlink (caller handles the remount around this)
write_unit(){
  mkdir -p "$(dirname "$WANTS")" 2>/dev/null
  cat > "$UNIT" <<UNITEOF
[Unit]
Description=NDG (persisted) - stick-free wireless Android Auto and tools
After=ApplicationLauncher.service
Wants=ApplicationLauncher.service
RequiresMountsFor=$DEST

[Service]
Type=oneshot
RemainAfterExit=yes
Environment=NDG_LAUNCHER=persist AA_WAIT_APP=240
ExecStart=/bin/sh $DEST/modules/installer/_boot.sh
TimeoutStartSec=0

[Install]
WantedBy=multi-user.target
UNITEOF
  ln -sf "$UNIT" "$WANTS"
}

# The car's Wi-Fi state BEFORE NDG, so Uninstall can put it back (the AA hotspot switches connman's Wi-Fi off while it
# runs; a power-off mid-session can leave that saved). Kept OUTSIDE $DEST so Update cannot lose it; written once.
STOCKWIFI=/rw_data/.ndg-stock-wifi
CONNS=/var/lib/connman/settings
wifi_saved_off(){ sed -n '/^\[WiFi\]/,/^\[/p' "$CONNS" 2>/dev/null | grep -q '^Enable=false'; }
record_stock_wifi(){
  [ -f "$STOCKWIFI" ] && return 0
  if [ -f /tmp/.ndg_ap_wpa.pid ]; then echo on > "$STOCKWIFI"      # NDG's own hotspot has it off right now -> it was on
  elif wifi_saved_off; then echo off > "$STOCKWIFI"; else echo on > "$STOCKWIFI"; fi
}

# after install/update: the NEW tree has no fast boot (another build) -> remove what an earlier fast boot left, so the
# head unit never keeps a unit pointing at a missing script or a launch order nobody manages. Caller holds / rw.
drop_stale_fastboot(){
  [ -f "$DEST/modules/fastboot/_early.sh" ] && return 0
  rm -f "$UNIT_DIR/ndg-early.service" "$UNIT_DIR/multi-user.target.wants/ndg-early.service"
  _c=/rw_data/applaunch-config.json
  [ -f "$_c" ] && [ "$(sha256sum "$_c" 2>/dev/null | cut -c1-64)" = "$(cat "$_c.ndg-owner" 2>/dev/null)" ] && rm -f "$_c"
  rm -f "$_c.ndg-owner"
}

# is NDG installed on the head unit (tree + unit both present)?
inst_present(){ [ -f "$DEST/payload.sh" ] && [ -f "$UNIT" ]; }

# first NDG build dir found on a plugged USB stick (NOT the installed copy). Prints its real path, or nothing.
find_stick_build(){
  for d in "$USB_ROOT" /media/usb/*/* /media/usb/* /run/media/*/* /mnt/usb/*/* /mnt/*; do
    [ -f "$d/ndg-build.conf" ] && [ -f "$d/payload.sh" ] || continue
    _rp=$(cd "$d" 2>/dev/null && pwd) || continue
    [ "$_rp" = "$DEST" ] && continue
    printf '%s\n' "$_rp"; return 0
  done
  return 1
}

# write /tmp/.ndg_install.json for the Installer card.
#   {"inst":0|1,"inst_ver","inst_name","here":"stick|headunit","stick":0|1,"stick_ver","stick_name","stick_build",
#    "newer":0|1,"same":0|1,"fb":"<fast boot state, empty if not in this build>","fbh":0|1 (this boot reached healthy)}
inst_status(){
  _ip=0; inst_present && _ip=1
  _iv=""; _in=""; [ "$_ip" = 1 ] && { _iv=$(bv "$DEST" NDG_VER); _in=$(bv "$DEST" NDG_NAME); }
  _here=stick; _ur=$(cd "$USB_ROOT" 2>/dev/null && pwd); [ "$_ur" = "$DEST" ] && _here=headunit
  [ "${NDG_LAUNCHER:-}" = persist ] && _here=headunit
  _sp=0; _sv=""; _sn=""; _sb=""
  _sd=$(find_stick_build) && [ -n "$_sd" ] && { _sp=1; _sv=$(bv "$_sd" NDG_VER); _sn=$(bv "$_sd" NDG_NAME); _sb=$(bv "$_sd" NDG_BUILD); }
  _newer=0; _same=0
  if [ "$_ip" = 1 ] && [ "$_sp" = 1 ]; then
    [ "$_sv" = "$_iv" ] && _same=1
    [ "$_sv" \> "$_iv" ] && _newer=1
  fi
  _fb=""; _fbh=0
  # >>> mod:fastboot
  # fast boot state for the card: "on: order launcher+jit ..." | "off (FASTBOOT=0)" | "tripped: ..." | "unsupported ..."
  [ "$_ip" = 1 ] && { _fb=$(head -c 120 /run/.ndg_fb/state 2>/dev/null); [ -f /run/.ndg_fb/healthy ] && _fbh=1
    [ -z "$_fb" ] && [ -f "$DEST/.fastboot/tripped" ] && _fb="tripped: $(cat "$DEST/.fastboot/tripped" 2>/dev/null)"; }
  # <<< mod:fastboot
  printf '{"inst":%s,"inst_ver":"%s","inst_name":"%s","here":"%s","stick":%s,"stick_ver":"%s","stick_name":"%s","stick_build":"%s","newer":%s,"same":%s,"fb":"%s","fbh":%s}\n' \
    "$_ip" "$(jss "$_iv")" "$(jss "$_in")" "$_here" "$_sp" "$(jss "$_sv")" "$(jss "$_sn")" "$(jss "$_sb")" "$_newer" "$_same" "$(jss "$_fb")" "$_fbh" \
    > "$IJSON.tmp" 2>/dev/null && mv -f "$IJSON.tmp" "$IJSON" 2>/dev/null
}
