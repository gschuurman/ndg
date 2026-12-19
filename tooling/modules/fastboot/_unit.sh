# NDG fast boot - unit helpers. Sourced by the installer (install/update/uninstall) AFTER installer/_inst.sh.
# ONE extra systemd unit, ndg-early.service: runs fastboot/_early.sh after /rw_data is mounted and BEFORE the car's
# AppLauncher and DLT start. Ordering only (Before=), no Requires: if it fails or is slow (8 s cap) the car boots stock.
FB_UNIT="$UNIT_DIR/ndg-early.service"
FB_WANTS="$UNIT_DIR/multi-user.target.wants/ndg-early.service"
FB_CFG=/rw_data/applaunch-config.json
fb_write_unit(){   # caller holds / rw (root_rw)
  mkdir -p "$(dirname "$FB_WANTS")" 2>/dev/null
  cat > "$FB_UNIT" <<UNITEOF
[Unit]
Description=NDG fast boot (launch order + RAM binds before the car's apps start)
DefaultDependencies=no
RequiresMountsFor=$DEST
After=smack.mount
Before=ApplicationLauncher.service dlt.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh $DEST/modules/fastboot/_early.sh
TimeoutStartSec=8

[Install]
WantedBy=multi-user.target
UNITEOF
  ln -sf "$FB_UNIT" "$FB_WANTS"
}
# (removal lives in installer/uninstall.sh itself, so Uninstall never depends on this file being present)
fb_present(){ [ -f "$FB_UNIT" ]; }
