#!/bin/sh
# NDG fast boot - run by ndg-early.service right after /rw_data is mounted, BEFORE the car's AppLauncher and DLT start.
# NOT a hub tap (leading underscore). Adapted for the Kia Ceed (Gen5W 260128) from S.B.R.I.G.A.T.I. tier 1
# (github.com/LocalPaperAI/SBRIGATI, GPL-3.0); their tier 2/3 (systemd unit edits, PID 1) are NOT used.
#   1. launch order  /rw_data/applaunch-config.json (stock AppLauncher reads it natively): Home in group 1, then
#                    AppProjection + BluetoothHMI first thing in group 2 (stock: after the camera app's group; SBRIGATI
#                    puts AppProjection last). NOT in group 1: groups 0/1 wait for EVERY app to register, so a slow
#                    AppProjection would hold back everything after it (measured: +9 s in the VM). Every stock app listed.
#   2. launcher      RAM bind of fastboot/AppLauncher.sh over /app/bin/AppLauncher.sh: Qt JIT on (FASTBOOT_JIT)
#                    (SBRIGATI's remain limit 1 + launch pause are NOT used: see that file for the measurements)
#   3. DLT           RAM bind of /rw_data/dlt/dlt.conf with ContextLogLevel 2 (errors only)       (FASTBOOT_DLT)
#   4. home screen   RAM binds: off-screen home pages + map/media widgets load asynchronously,
#                    six widget plugins a petrol Ceed never shows get an empty .pluginspec         (FASTBOOT_HOME)
#   5. AA preload    NDG's AA helper is in AppProjection and the SPP bridge in vbtd-51 FROM THEIR START, instead of being
#                    injected (ptrace) into the running programs later. A RAM copy of a library only that program loads
#                    (AppProjection: libCarPlayAppFramework.so, vbtd-51: libjsoncpp.so.1.8.4), sha256-checked, gets one
#                    extra DT_NEEDED entry (bin/ndg_addneeded) and is bound over the original. LD_PRELOAD cannot do this:
#                    their Smack exec label makes it a secure exec, which ignores LD_PRELOAD.        (FASTBOOT_PRELOAD)
# REVERSIBLE: apart from the launch-order file, every change is a bind mount from /run (RAM): if this unit does not run,
# the next boot is stock. Nothing on /app is ever written. Uninstall removes the unit, the binds and the launch order.
# SAFETY SWITCH: this boot is marked "pending"; fastboot/_health.sh (from ndg.service) clears it once Home and
# AppProjection are up and stable. Two boots in a row that never get there -> fast boot switches itself off (tripped)
# and the car boots stock until it is re-enabled (Installer card) or NDG is updated/reinstalled.
# MUST NEVER BLOCK OR FAIL THE BOOT: every step is guarded, the unit has a short timeout and nothing depends on it.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
DEST=/rw_data/ndg; FB=$DEST/modules/fastboot; ST=$DEST/.fastboot; R=/run/.ndg_fb
CFG=/rw_data/applaunch-config.json
EXP_AL=c8d6d56bc254ad0731e81f40bd83aa9b3be6b49bcbd8efb291157a06c4a84268    # /app/bin/AppLauncher 260128 (reads $CFG)
EXP_ALS=dc9487eb2f18218f20715881ea80011e597a29b778fc37ba754d90a8c4d4e39d   # stock /app/bin/AppLauncher.sh 260128
HS=/app/share/AppHomeScreen
[ -f "$FB/applaunch-config.json" ] || exit 0
mkdir -p "$ST" "$R" 2>/dev/null
[ -f "$ST/early.log" ] && mv -f "$ST/early.log" "$ST/early.prev.log" 2>/dev/null
LOG=$ST/early.log
up(){ cut -d' ' -f1 /proc/uptime 2>/dev/null; }
log(){ echo "$(up) $*" >> "$LOG" 2>/dev/null; }
state(){ echo "$*" > "$R/state" 2>/dev/null; log "state: $*"; }
log "ndg-early start (boot $(cat /proc/sys/kernel/random/boot_id 2>/dev/null))"
sv(){ _v=$(sed -n "s/^$1=\([0-9]*\).*/\1/p" "$DEST/ndg-settings.conf" 2>/dev/null | head -n 1)
  [ -n "$_v" ] || _v=$(sed -n "s/^$1=\([0-9]*\).*/\1/p" "$DEST/ndg-settings.default.conf" 2>/dev/null | head -n 1)
  echo "${_v:-$2}"; }
sha(){ sha256sum "$1" 2>/dev/null | cut -c1-64; }
# NDG's launch order = $CFG whose sha256 is the one NDG recorded next to it ($CFG.ndg-owner); survives Update/reinstall
ours_cfg(){ [ -f "$CFG" ] && [ "$(sha "$CFG")" = "$(cat "$CFG.ndg-owner" 2>/dev/null)" ]; }
cfg_off(){ ours_cfg && rm -f "$CFG" && log "launch order removed (stock order)"; rm -f "$CFG.ndg-owner"; sync; }
is_mnt(){ grep -q " $1 " /proc/mounts 2>/dev/null; }
lbl(){ attr -Sq -g SMACK64 "$1" 2>/dev/null || echo _; }
# bind SRC (a file we made in /run) over DST, with DST's own Smack label so the car's app can read it exactly as before
bindf(){ is_mnt "$2" && { log "  $2 already bound - skipped"; return 0; }
  command -v chsmack >/dev/null 2>&1 && chsmack -a "$(lbl "$2")" "$1" 2>/dev/null
  if mount --bind "$1" "$2" 2>>"$LOG"; then echo "$2" >> "$R/binds"; log "  bound $2"; return 0; fi
  log "  bind FAILED $2"; return 1; }

if [ "$(sv FASTBOOT 0)" != 1 ]; then cfg_off; state "off (FASTBOOT=0)"; exit 0; fi
if [ -f "$ST/tripped" ]; then cfg_off; state "tripped: $(cat "$ST/tripped" 2>/dev/null)"; exit 0; fi
# ---- safety switch
if [ -f "$ST/pending" ]; then
  n=$(cat "$ST/fails" 2>/dev/null | tr -cd 0-9 | head -c 3); n=$(( ${n:-0} + 1 )); echo "$n" > "$ST/fails"
  log "the previous boot never reached healthy ($n in a row)"
  if [ "$n" -ge 2 ]; then
    echo "$(date '+%Y-%m-%d %H:%M' 2>/dev/null) after $n boots that never reached healthy" > "$ST/tripped"
    rm -f "$ST/pending"; cfg_off; state "tripped: $(cat "$ST/tripped")"; exit 0
  fi
else echo 0 > "$ST/fails"; fi
cat /proc/sys/kernel/random/boot_id > "$ST/pending" 2>/dev/null; sync

[ "$(sha /app/bin/AppLauncher)" = "$EXP_AL" ] || { cfg_off; rm -f "$ST/pending"; state "unsupported (AppLauncher differs from 260128)"; exit 0; }
: > "$R/binds"; done_=""

# ---- 1. launch order
if ours_cfg && cmp -s "$CFG" "$FB/applaunch-config.json"; then done_="$done_ order"
elif [ -f "$CFG" ] && ! ours_cfg; then log "a launch order that is not NDG's is already in $CFG - left alone"
elif cp "$FB/applaunch-config.json" "$CFG.ndg" 2>>"$LOG" && chmod 644 "$CFG.ndg" && sha "$CFG.ndg" > "$CFG.ndg-owner" && mv -f "$CFG.ndg" "$CFG"; then
  command -v chsmack >/dev/null 2>&1 && chsmack -a _ "$CFG" 2>/dev/null; done_="$done_ order"; log "launch order written"
else rm -f "$CFG.ndg"; log "launch order: write FAILED"; fi

# ---- 2. launcher (JIT + pause gate)
[ "$(sv FASTBOOT_JIT 1)" = 1 ] || : > "$R/nojit"
if is_mnt /app/bin/AppLauncher.sh; then log "launcher already bound"
elif [ "$(sha /app/bin/AppLauncher.sh)" = "$EXP_ALS" ]; then
  cp "$FB/AppLauncher.sh" "$R/AppLauncher.sh" && chmod 755 "$R/AppLauncher.sh" && bindf "$R/AppLauncher.sh" /app/bin/AppLauncher.sh && done_="$done_ launcher$([ -f "$R/nojit" ] || echo +jit)"
else log "stock AppLauncher.sh differs from 260128 - launcher not replaced"; fi

# ---- 3. DLT: errors only
D=/rw_data/dlt/dlt.conf
if [ "$(sv FASTBOOT_DLT 1)" = 1 ] && [ -f "$D" ] && ! is_mnt "$D"; then
  sed -e 's/^ContextLogLevel[ \t]*=.*/ContextLogLevel = 2/' -e 's/^ForceContextLogLevelAndTraceStatus[ \t]*=.*/ForceContextLogLevelAndTraceStatus = 1/' \
      -e 's/^LoggingMode[ \t]*=.*/LoggingMode = 0/' "$D" > "$R/dlt.conf" 2>/dev/null && grep -q '^ContextLogLevel = 2' "$R/dlt.conf" \
    && bindf "$R/dlt.conf" "$D" && done_="$done_ dlt"
fi

# ---- 4. home screen: async off-screen pages + widgets, empty specs for widgets this car never shows
if [ "$(sv FASTBOOT_HOME 1)" = 1 ]; then
  for t in qml_new2.0 qml_eco3.0 qml_genesis; do
    q=$HS/$t/HomeScreen/QHMI_HomeScreenMain_Advanced.qml; o=$R/home-$t.qml
    if [ -f "$q" ] && ! is_mnt "$q"; then
      # the vendor's own (commented-out) asynchronous line, no 7680 px off-screen margin, no eager jump to page 2 at boot
      sed -e 's#^//\([ \t]*asynchronous: AppHomeModel\.currentHomeAdvancedPageIdx == index .* ? false : true;\)#  \1#' \
          -e 's#displayMarginBeginning: homepage\.width\*(totalPagesNormalMode + 1)#displayMarginBeginning: 0#' \
          -e 's#^\([ \t]*\)homepage\.positionViewAtIndex(2,ListView\.Beginning)#\1// ndg fastboot: no eager page-2 instantiation#' "$q" > "$o" 2>/dev/null
      if ! grep -q '^//[ \t]*asynchronous: AppHomeModel' "$o" && grep -q 'displayMarginBeginning: 0' "$o" && grep -q 'ndg fastboot: no eager' "$o"; then
        bindf "$o" "$q" && done_="$done_ home:$t"
      else log "  $q: patterns not found - left stock"; fi
    fi
    w=$HS/$t/HomeScreen/Screen_HomeScreen_Widget_Advanced.qml; o=$R/widget-$t.qml
    if [ -f "$w" ] && ! is_mnt "$w" && ! grep -q 'asynchronous' "$w"; then
      awk '{ print } /^[ \t]*id: (loadMap|load|evLoader|loaderAvwidget)[ \t]*$/ { if (!seen[$0]++) { match($0, /^[ \t]*/); print substr($0, 1, RLENGTH) "asynchronous: true" } }' \
        "$w" > "$o" 2>/dev/null
      [ "$(grep -c 'asynchronous: true' "$o" 2>/dev/null)" -ge 1 ] && bindf "$o" "$w" && done_="$done_ widgets:$t"
    fi
  done
  : > "$R/empty.pluginspec"; np=0
  for p in CCSSportsWidget DriverTalkWidget PHEVVehicleOSDWidget WorldCupWidget OlympicsWidget NModeAwWidget; do
    f=/app/plugins/$p/$p.pluginspec; [ -f "$f" ] && ! is_mnt "$f" && bindf "$R/empty.pluginspec" "$f" && np=$((np+1))
  done; [ $np -gt 0 ] && done_="$done_ plugins:$np"
fi

# ---- 5. AA preload: helper in AppProjection + SPP bridge in vbtd-51 from their start (no ptrace inject at run time)
EXP_CPF=e3603e6b0744cf07724cc5cc79ea01ea3d9207d7eaf37c544c7ce26536ecd7a2   # /app/lib/libCarPlayAppFramework.so 260128 (only AppProjection)
EXP_JSC=771a8f59e85f9b498f2c2f479ecb8b5b249bb8dfa3b176f7cc80d93567e29f8b   # /usr/lib/libjsoncpp.so.1.8.4 260128 (vbtd-51/-63 only)
if [ "$(sv FASTBOOT_PRELOAD 1)" = 1 ] && [ -f "$DEST/bin/ndg_addneeded" ] && [ -f "$DEST/bin/ndg_aa_native.so" ]; then
  B=/run/.ndg_aa_bin; AAD=/run/ndg_aa; o=""
  while read -r _d mp t opts _r; do [ "$mp" = /run ] && o="$t,$opts"; done < /proc/mounts
  _x=0; case "$o" in tmpfs,*) case ",$o," in *,noexec,*) ;; *) _x=1;; esac;; esac
  case $_x in 0) log "  preload: /run is not an exec-capable tmpfs ($o) - skipped";;
  1)
    mkdir -p "$B" "$AAD" && chmod 755 "$B" && chmod 777 "$AAD"
    command -v chsmack >/dev/null 2>&1 && chsmack -a '*' "$B" "$AAD" 2>/dev/null
    for f in ndg_aa_native.so ndg_vbtd_bridge.so; do
      [ -f "$DEST/bin/$f" ] && cp "$DEST/bin/$f" "$B/$f.ndgnew" && chmod 644 "$B/$f.ndgnew" && mv -f "$B/$f.ndgnew" "$B/$f"
      command -v chsmack >/dev/null 2>&1 && chsmack -a '*' "$B/$f" 2>/dev/null
    done
    cp "$DEST/bin/ndg_addneeded" "$R/ndg_addneeded" && chmod 755 "$R/ndg_addneeded"
    # pre LIB EXP_SHA HELPER TAG
    pre(){ [ -f "$B/$3" ] || { log "  preload $4: $B/$3 missing - skipped"; return 1; }
      is_mnt "$1" && { log "  preload $4: $1 already bound - skipped"; return 1; }
      [ "$(sha "$1")" = "$2" ] || { log "  preload $4: $1 differs from 260128 - left stock"; return 1; }
      _o="$R/pre-${1##*/}"
      "$R/ndg_addneeded" "$1" "$_o" "$B/$3" >>"$LOG" 2>&1 || { rm -f "$_o"; log "  preload $4: patch REFUSED - left stock"; return 1; }
      chmod 755 "$_o"; bindf "$_o" "$1" && : > "$R/pre-$4"; }
    pre /app/lib/libCarPlayAppFramework.so "$EXP_CPF" ndg_aa_native.so aa && done_="$done_ preload:aa"
    [ -f "$B/ndg_vbtd_bridge.so" ] && pre /usr/lib/libjsoncpp.so.1.8.4 "$EXP_JSC" ndg_vbtd_bridge.so bt && done_="$done_ preload:bt"
    ;;
  esac
fi

: > /run/.ndg_early.done
state "on:$done_"
exit 0
