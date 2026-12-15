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
cd "$HERE" && exec sh "$HERE/payload.sh"
