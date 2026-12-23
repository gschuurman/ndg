#!/bin/sh
# NDG fast boot - safety-switch "healthy" check. NOT a hub tap. Started in the background by installer/_boot.sh
# (ndg.service) at every persisted boot. This boot counts as healthy (the "pending" mark that fastboot/_early.sh set is
# cleared) when ALL of these hold:
#   - the home screen has been up on the same process for 20 s;
#   - AppProjection has been running on the SAME process for 60 s (a crash/restart = a new pid = start again; the
#     2026-12-23 car failure was AppProjection dying ~20 s after boot while it still "ran" when the old check looked);
#   - with the AA preload on: that AppProjection has NDG's helper mapped and the helper validated its landmarks.
# If that never happens within 420 s (twice in a row), _early.sh switches fast boot off at the next boot.
ST=/rw_data/ndg/.fastboot; R=/run/.ndg_fb
[ -f "$ST/pending" ] || exit 0
up(){ cut -d. -f1 /proc/uptime 2>/dev/null; }
hp=""; since=0; ap=""; asince=0; why=""
while [ "$(up)" -lt 420 ]; do
  p=$(pidof AppHomeScreen 2>/dev/null | awk '{print $1}'); a=$(pidof AppProjection 2>/dev/null | awk '{print $1}')
  [ -n "$p" ] && [ "$p" = "$hp" ] || { hp=$p; since=$(up); }
  [ -n "$a" ] && [ "$a" = "$ap" ] || { [ -n "$ap" ] && [ "$a" != "$ap" ] && echo "$(cut -d' ' -f1 /proc/uptime) AppProjection pid changed ${ap} -> ${a:-none}" >> "$ST/early.log"; ap=$a; asince=$(up); }
  why=""
  [ -n "$p" ] && [ $(( $(up) - since )) -ge 20 ] || why="home screen not stable"
  [ -n "$a" ] && [ $(( $(up) - asince )) -ge 60 ] || why="${why:+$why, }AppProjection not up 60 s on one pid"
  if [ -f "$R/pre-aa" ] && [ -n "$a" ]; then
    grep -q ndg_aa_native.so /proc/$a/maps 2>/dev/null || why="${why:+$why, }preload: helper not in AppProjection"
    grep -q "landmarks VALIDATED" /run/ndg_aa/native.log 2>/dev/null || why="${why:+$why, }preload: helper landmarks not validated"
  fi
  if [ -z "$why" ]; then
    rm -f "$ST/pending"; echo 0 > "$ST/fails"; sync
    echo "$(cut -d' ' -f1 /proc/uptime) healthy (AppHomeScreen pid $p stable, AppProjection pid $a up 60 s$([ -f "$R/pre-aa" ] && echo ', AA helper preloaded + validated'))" >> "$ST/early.log"
    : > "$R/healthy" 2>/dev/null; exit 0
  fi
  sleep 2
done
echo "$(cut -d' ' -f1 /proc/uptime) NOT healthy within 420 s ($why; AppHomeScreen=$(pidof AppHomeScreen) AppProjection=$(pidof AppProjection))" >> "$ST/early.log"
exit 0
