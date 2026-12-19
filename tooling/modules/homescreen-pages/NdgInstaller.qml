// NDG Settings card (module installer): install / update / test / uninstall NDG on the head unit itself, so it boots
// WITHOUT the USB stick. State: /tmp/.ndg_install.json {"inst","inst_ver","inst_name","here","stick","stick_ver",
// "stick_name","newer","same"} (written by modules/installer/_watch.sh). Last action: /tmp/.ndg_install_status.
// Taps: installer.install / installer.update / installer.teststick / installer.uninstall. Fully reversible: Uninstall
// removes /rw_data/ndg and the ndg.service unit; nothing on /app is ever changed.
import QtQuick 2.3

NdgCard {
    id: cc
    property var pg: null
    property var hub: null
    property var s: ({})
    property string act: ""
    property bool inst: cc.s.inst === 1
    property bool stick: cc.s.stick === 1
    property bool newer: cc.s.newer === 1
    property bool same: cc.s.same === 1
    Timer { interval: 2000; running: cc.visible && cc.pg !== null; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!cc.pg) return
            cc.pg.readTo("/tmp/.ndg_install.json", function(t) { try { var j = JSON.parse(t); if (j) cc.s = j } catch (e) {} })
            cc.pg.readTo("/tmp/.ndg_install_status", function(t) { cc.act = t })
        } }
    width: pg ? pg.cw : 1000; height: 230; title: "NDG on the head unit"; accent: cc.newer
    note: cc.inst ? "boots without the stick" : ""
    help: "Install copies this NDG build onto the head unit (/rw_data/ndg) and adds a boot service, so wireless Android Auto and the rest start at every boot with no USB stick in. The VarUpgrade stick is then only needed to recover. Update replaces the installed copy with a newer build from a plugged-in stick. Test runs a stick build once without installing. Uninstall removes everything (the car is stock again; nothing on /app is ever changed)."

    // --- status text ---
    Text { x: 0; y: 0; width: parent.width - 230; elide: Text.ElideRight; font.family: "HKMC_FONT_B"; font.pixelSize: 24
           color: cc.inst ? "#5BD17A" : "#C9CDD2"
           text: cc.inst ? ("● Installed: " + (cc.s.inst_name || "NDG") + " v" + (cc.s.inst_ver || "?"))
                         : "Not installed on the head unit" }
    Text { x: 0; y: 36; width: parent.width - 230; elide: Text.ElideRight; font.family: "HKMC_FONT_R"; font.pixelSize: 18
           color: cc.newer ? "#D9A441" : "#8A8F96"
           text: {
               if (cc.inst && cc.stick && cc.newer) return "Stick has v" + cc.s.stick_ver + " — newer than installed"
               if (cc.inst && cc.stick && cc.same)  return "Stick matches the installed version"
               if (cc.inst && cc.stick)             return "Stick build: " + (cc.s.stick_name || "?") + " v" + (cc.s.stick_ver || "?")
               if (cc.inst)                         return "Running " + (cc.s.here === "headunit" ? "from the head unit (no stick)" : "from the stick")
               if (cc.stick)                        return "Running from stick: " + (cc.s.stick_name || "NDG") + " v" + (cc.s.stick_ver || "?")
               return "Plug a stick or install to the head unit"
           } }
    Row { x: 0; y: 70; spacing: 6; width: parent.width - 230
        Text { id: actT; width: Math.min(implicitWidth, parent.width - 30); elide: Text.ElideRight; color: "#6B7077"; font.family: "HKMC_FONT_R"; font.pixelSize: 15
               text: cc.act !== "" ? cc.act : "" }
        NdgProv { anchors.verticalCenter: actT.verticalCenter; glyph: "i"; visible: cc.act !== ""
                  info: cc.act !== "" ? ("Last action:\n" + cc.act) : "" } }

    // >>> mod:fastboot
    // fast boot (modules/fastboot): state from /run/.ndg_fb/state via the installer JSON ("fb", "fbh")
    property string fb: cc.s.fb || ""
    property bool fbTripped: cc.fb.indexOf("tripped") === 0
    Text { x: 0; y: 104; width: parent.width - 230; elide: Text.ElideRight; font.family: "HKMC_FONT_R"; font.pixelSize: 18
           visible: cc.inst && cc.fb !== ""
           color: cc.fbTripped ? "#D9A441" : (cc.fb.indexOf("on") === 0 ? "#5BD17A" : "#8A8F96")
           text: cc.fbTripped ? "Fast boot switched itself off (" + cc.fb.substring(9) + ")"
               : cc.fb.indexOf("on") === 0 ? ("Fast boot on" + (cc.s.fbh === 1 ? " · this boot healthy" : "") + " ·" + cc.fb.substring(3))
               : ("Fast boot " + cc.fb) }
    // <<< mod:fastboot
    // --- actions ---
    Column { x: parent.width - 212; y: -6; spacing: 10
        NdgActionPill { width: 210; visible: !cc.inst;                       text: "Install to head unit"; f: "installer.install";   pgRef: cc.pg }
        NdgActionPill { width: 210; visible: cc.inst && cc.stick && !cc.same; text: "Update to v" + (cc.s.stick_ver || "?"); f: "installer.update"; pgRef: cc.pg }
        NdgActionPill { width: 210; visible: cc.inst && cc.stick;            text: "Test stick (no install)"; f: "installer.teststick"; pgRef: cc.pg }
        NdgActionPill { width: 210; visible: cc.inst && cc.stick;            text: "Copy logs to stick"; f: "installer.pulllog"; pgRef: cc.pg }
        // >>> mod:fastboot
        NdgActionPill { width: 210; visible: cc.inst && cc.fbTripped;        text: "Re-enable fast boot"; f: "fastboot.reenable"; pgRef: cc.pg }
        // <<< mod:fastboot
        NdgActionPill { width: 210; visible: cc.inst;                        text: "Uninstall"; f: "installer.uninstall"; pgRef: cc.pg } }
}
