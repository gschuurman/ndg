#!/bin/sh
# MENU-HIDE: 1   (the Installer card's "Re-enable fast boot" button)
# MENU-TITLE: Re-enable fast boot
# MENU-DESC: Fast boot switched itself off after two boots that never reached the home screen. This clears that, so the next boot uses fast boot again.
NDG_NO_SBUS=1 . "$(dirname "$0")/../_common.sh"
ST=/rw_data/ndg/.fastboot
sec "FASTBOOT re-enable"
rm -f "$ST/tripped" "$ST/pending"; echo 0 > "$ST/fails" 2>/dev/null; sync
printf '%s %s\n' "$(ts)" "fast boot re-enabled - it applies from the next boot" > /tmp/.ndg_install_status
echo "re-enabled" >>"$L"
finish 0
