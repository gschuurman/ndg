#!/bin/sh
# NDG fast boot - safety-switch "healthy" check. NOT a hub tap. Started in the background by installer/_boot.sh
# (ndg.service) at every persisted boot. When the home screen has been up on the same process for 20 s and
# AppProjection runs, this boot counts as healthy: the "pending" mark that fastboot/_early.sh set is cleared.
# If that never happens (twice in a row), _early.sh switches fast boot off at the next boot.
ST=/rw_data/ndg/.fastboot; R=/run/.ndg_fb
[ -f "$ST/pending" ] || exit 0
up(){ cut -d. -f1 /proc/uptime 2>/dev/null; }
hp=""; since=0
while [ "$(up)" -lt 300 ]; do
  p=$(pidof AppHomeScreen 2>/dev/null | awk '{print $1}')
  if [ -n "$p" ] && [ "$p" = "$hp" ]; then
    if [ $(( $(up) - since )) -ge 20 ] && [ -n "$(pidof AppProjection 2>/dev/null)" ]; then
      rm -f "$ST/pending"; echo 0 > "$ST/fails"; sync
      echo "$(cut -d' ' -f1 /proc/uptime) healthy (AppHomeScreen pid $p stable, AppProjection up)" >> "$ST/early.log"
      : > "$R/healthy" 2>/dev/null; exit 0
    fi
  else hp=$p; since=$(up); fi
  sleep 2
done
echo "$(cut -d' ' -f1 /proc/uptime) NOT healthy within 300 s (AppHomeScreen=$(pidof AppHomeScreen) AppProjection=$(pidof AppProjection))" >> "$ST/early.log"
exit 0
