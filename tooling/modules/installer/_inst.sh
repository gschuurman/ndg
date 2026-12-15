# NDG installer — shared helpers. Sourced AFTER _common.sh by install/update/uninstall/teststick/_watch.
# REVERSIBLE BY DESIGN: the only persistent things this module ever writes are the directory /rw_data/ndg (our own)
# and ONE systemd unit (/etc/systemd/system/ndg.service) + its multi-user.target.wants symlink. Nothing on /app, /etc
# (other than the unit) or any vendor file is touched. Uninstall deletes exactly those and the car is stock again.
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
#    "newer":0|1,"same":0|1}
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
  printf '{"inst":%s,"inst_ver":"%s","inst_name":"%s","here":"%s","stick":%s,"stick_ver":"%s","stick_name":"%s","stick_build":"%s","newer":%s,"same":%s}\n' \
    "$_ip" "$(jss "$_iv")" "$(jss "$_in")" "$_here" "$_sp" "$(jss "$_sv")" "$(jss "$_sn")" "$(jss "$_sb")" "$_newer" "$_same" \
    > "$IJSON.tmp" 2>/dev/null && mv -f "$IJSON.tmp" "$IJSON" 2>/dev/null
}
