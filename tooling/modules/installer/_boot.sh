#!/bin/sh
# NDG persisted-boot wrapper — run by ndg.service at boot. NOT a hub tap (leading underscore keeps it out of the menu).
# Launches the NDG installed at /rw_data/ndg once the car is up. Logs stay bounded so /rw_data cannot grow without limit.
# Reversible: this only runs because ndg.service exists; Uninstall removes the unit and this never runs again.
HERE=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)   # -> /rw_data/ndg
[ -f "$HERE/payload.sh" ] || exit 0

# keep only the 5 most recent boot-log folders so the persisted install's logs can never fill /rw_data
if [ -d "$HERE/logs" ]; then
  ls -1dt "$HERE"/logs/*/ 2>/dev/null | tail -n +6 | while IFS= read -r d; do [ -n "$d" ] && rm -rf "$d"; done
fi

export NDG_LAUNCHER=persist
export AA_WAIT_APP="${AA_WAIT_APP:-240}"   # the head unit is still booting; payload/wireless.sh wait for AppProjection
# >>> mod:fastboot
# fast boot safety switch: mark this boot healthy once Home + AppProjection are up and stable (else fast boot turns off)
[ -f "$HERE/modules/fastboot/_health.sh" ] && ( sh "$HERE/modules/fastboot/_health.sh" ) </dev/null >/dev/null 2>&1 &
# <<< mod:fastboot
# >>> mod:android-auto
# Wireless Android Auto FIRST, before payload.sh's start-up work (startup notice, hub, car detection: seconds on the car).
# Only when the previous boot recorded that this head unit has Wi-Fi and what its hotspot is called (payload.sh writes
# .ndg_aa_boot) and AA_WIRELESS_AUTO=1. payload.sh's own start a few seconds later finds it running (one instance).
sv(){ _v=$(sed -n "s/^$1=\([0-9]*\).*/\1/p" "$HERE/ndg-settings.conf" 2>/dev/null | head -n 1)
  [ -n "$_v" ] || _v=$(sed -n "s/^$1=\([0-9]*\).*/\1/p" "$HERE/ndg-settings.default.conf" 2>/dev/null | head -n 1); echo "$_v"; }
AB="$HERE/.ndg_aa_boot"
if [ "$(sv AA_WIRELESS_AUTO)" = 1 ] && grep -q '^WIFI_HW=1$' "$AB" 2>/dev/null; then
  _ssid=$(sed -n 's/^SSID=\([A-Za-z0-9]*\)$/\1/p' "$AB" 2>/dev/null | head -n 1)
  _psk=$(tr -cd 'A-Za-z0-9' < "$HERE/.ndg_aa_psk" 2>/dev/null | head -c 32)
  if [ -n "$_ssid" ] && [ ${#_psk} -ge 12 ]; then
    # the settings copy wireless.sh reads (payload.sh rewrites the same file a moment later, same content)
    grep -E '^[A-Z][A-Z0-9_]{1,40}=[0-9]+' "$HERE/ndg-settings.conf" 2>/dev/null | sed 's/[^A-Z_0-9=].*//' > /tmp/.ndg_settings.conf
    grep -E '^[A-Z][A-Z0-9_]{1,40}=[0-9]+' "$HERE/ndg-settings.default.conf" 2>/dev/null | sed 's/[^A-Z_0-9=].*//' | while IFS='=' read -r _k _x; do
      grep -q "^$_k=" /tmp/.ndg_settings.conf 2>/dev/null || echo "$_k=$_x" >> /tmp/.ndg_settings.conf; done
    _d=$(sv AA_DPI); case "$_d" in ''|*[!0-9]*) _d=240;; esac
    if [ "$_d" -ge 100 ] && [ "$_d" -le 400 ] && [ "$_d" != 240 ]; then echo "$_d" > /tmp/.ndg_aa_dpi; else rm -f /tmp/.ndg_aa_dpi; fi
    printf '%s' "$_ssid" > /tmp/.ndg_aa_ssid
    ( cd "$HERE" && PJ_SSID="$_ssid" PJ_PSK="$_psk" PJ_WAIT=86400 AA_WAIT_APP=180 USB_ROOT="$HERE" \
        sh "$HERE/modules/android-auto/wireless-start.sh" ) </dev/null >/dev/null 2>&1 &
  fi
fi
# <<< mod:android-auto
# >>> mod:fastboot
# Self-heal: an Update tapped in an OLDER NDG runs that older update.sh, which does not write ndg-early.service. This
# build has fast boot -> add the unit once if it is missing (active from the next boot). Uninstall removes it by name.
if [ -f "$HERE/modules/fastboot/_unit.sh" ] && [ ! -f /etc/systemd/system/ndg-early.service ]; then
  ( . "$HERE/modules/installer/_inst.sh" && . "$HERE/modules/fastboot/_unit.sh" && root_rw && fb_write_unit; root_restore; sync
    mkdir -p "$HERE/.fastboot"; echo "$(cut -d' ' -f1 /proc/uptime) boot: ndg-early.service was missing (Update from an older NDG) -> $( [ -f "$FB_UNIT" ] && echo written || echo 'write FAILED')" >> "$HERE/.fastboot/heal.log"
  ) </dev/null >/dev/null 2>&1 &
fi
# <<< mod:fastboot
cd "$HERE" && exec sh "$HERE/payload.sh"
