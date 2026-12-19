#!/bin/bash
# NDG fast boot: the car's app launcher script, bind-mounted (from RAM) over /app/bin/AppLauncher.sh by
# modules/fastboot/_early.sh at boot. The real file on /app is never written; without the bind the stock one runs.
# Adapted from S.B.R.I.G.A.T.I. tier 1 (github.com/LocalPaperAI/SBRIGATI, GPL-3.0) for the Ceed:
#  - Qt's QML JIT stays on (stock forces the interpreter) unless /run/.ndg_fb/nojit exists (FASTBOOT_JIT=0)
#  - the launch order itself comes from /rw_data/applaunch-config.json (AppLauncher reads it natively)
# NOT taken from SBRIGATI, measured on the Ceed rootfs (gen5w-vm-bench):
#  - remain limit 1: launch groups 3-7 never started (radio, media, Setup...) -> the stock limit 3 stays
#  - pausing AppLauncher while the boot splash runs: always hit its 6.6 s cap and pushed the Bluetooth/media apps
#    from ~7 s to ~17 s (and wireless Android Auto needs Bluetooth) -> not used
export QV4_MM_MAX_CHUNK_SIZE=16384
export LD_LIBRARY_PATH=/app/lib:/navi/navi/Lib
export LD_PRELOAD=/usr/lib/libEGL.so.1
export XDG_RUNTIME_DIR=/var/run/user/root
export QT_QPA_PLATFORM=wayland
if [ -f /run/.ndg_fb/nojit ]; then export QV4_NO_SSA=1; export QV4_FORCE_INTERPRETER=1; fi

cd /app/bin

/app/bin/AppLauncher 3&
echo "$! limit=3 jit=$([ -f /run/.ndg_fb/nojit ] && echo off || echo on)" > /run/.ndg_fb/launcher 2>/dev/null
exit 0
