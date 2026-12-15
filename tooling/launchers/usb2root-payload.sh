# NDG launcher for usb2root (github.com/CloudPapi/gen5w-s5w_l-usb2root).
# usb2root runs YOUR script (its poc.sh, encrypted into VarUpgrade with its encrypt_ter.py) as root when the stick is plugged
# in. To start NDG from it, paste the body of ndg_start() below into poc.sh's payload() function, build VarUpgrade with
# usb2root's own tools, and put VarUpgrade on the NDG stick next to payload.sh. It finds the NDG stick (payload.sh +
# ndg-build.conf) and starts NDG detached, exactly as SINON would. NDG itself writes nothing persistent; usb2root's own
# bootstrap (copying poc.sh to /rw_data/om) is usb2root's design, not NDG's.
ndg_start(){
  # >>> mod:installer
  # If NDG is already installed on the head unit, the boot service (ndg.service) owns the session. Do NOT launch a
  # second copy from the stick - it would collide. The installed NDG's stick-watcher picks the stick up for Update/Test.
  [ -f /rw_data/ndg/payload.sh ] && [ -f /etc/systemd/system/ndg.service ] && return 0
  # <<< mod:installer
  for d in /media/usb/*/* /media/usb/* /run/media/*/* /mnt/*; do
    [ -f "$d/payload.sh" ] && [ -f "$d/ndg-build.conf" ] || continue
    cd "$d" && NDG_LAUNCHER=usb2root setsid sh ./payload.sh </dev/null >/dev/null 2>&1 &
    return 0
  done
  return 1
}
ndg_start
