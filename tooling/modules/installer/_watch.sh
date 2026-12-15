#!/bin/sh
# NDG installer stick-watcher. NOT a hub tap (leading underscore). Started once per session by payload.sh; keeps
# /tmp/.ndg_install.json fresh so the Installer card shows: is NDG installed on the head unit, which version, and
# whether a plugged-in USB stick carries a newer build (-> offer Update / Test). READ-ONLY; single instance.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
. "$(dirname "$0")/_inst.sh"

P=/tmp/.ndg_installwatch.pid
_o=$(cat "$P" 2>/dev/null)
if [ -n "$_o" ] && [ "$_o" != $$ ] && [ -d "/proc/$_o" ] && tr '\0' ' ' <"/proc/$_o/cmdline" 2>/dev/null | grep -q installer/_watch.sh; then
  exit 0
fi
echo $$ > "$P"

# one immediate pass, then a light poll so a stick plugged later is noticed without a replug
inst_status
i=0
while :; do
  sleep 5
  inst_status
  # stop quietly if payload cleared the pid file or another watcher took over
  _c=$(cat "$P" 2>/dev/null); [ "$_c" = $$ ] || exit 0
  i=$((i + 1))
done
