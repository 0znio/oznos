pragma Singleton
//
// Backlight service — reads/sets screen brightness via brightnessctl.
// Device is amdgpu_bl2 on this machine (waybar's intel_backlight was stale).
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string device: "amdgpu_bl2"
    property int percent: 0          // 0..100

    function setPercent(p) {
        p = Math.max(1, Math.min(100, Math.round(p)))
        root.percent = p             // optimistic update for a snappy slider
        setProc.command = ["brightnessctl", "-d", root.device, "-q", "set", p + "%"]
        setProc.running = true
    }
    function step(delta) { setPercent(root.percent + delta) }

    // brightnessctl -m  →  "amdgpu_bl2,backlight,49344,80%,61680"
    Process {
        id: getProc
        command: ["brightnessctl", "-d", root.device, "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                var f = this.text.trim().split(",")
                if (f.length >= 4) root.percent = parseInt(f[3]) || root.percent
            }
        }
    }
    Process { id: setProc }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: getProc.running = true
    }
}
