pragma Singleton
//
// PowerMode — reads & sets the system power profile for the battery popup.
//
// Normalised mode is "saving" | "balanced" | "boost".  Each read/set tries
// power-profiles-daemon first (powerprofilesctl: power-saver/balanced/
// performance) and falls back to the ACPI sysfs file platform_profile
// (quiet/balanced/performance).  This auto-adapts the instant ppd is installed,
// with no reload needed.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string mode: ""        // "saving" | "balanced" | "boost" | ""
    property string lastError: ""

    function _toMode(raw) {
        raw = (raw || "").trim()
        if (raw === "quiet" || raw === "power-saver" || raw === "low-power") return "saving"
        if (raw === "performance") return "boost"
        if (raw === "balanced") return "balanced"
        return ""
    }

    function refresh() { readProc.running = true }

    Process {
        id: readProc
        running: true
        command: ["sh", "-c",
            "powerprofilesctl get 2>/dev/null || cat /sys/firmware/acpi/platform_profile 2>/dev/null"]
        stdout: StdioCollector { onStreamFinished: root.mode = root._toMode(this.text) }
    }

    function set(m) {
        var ppd = m === "saving" ? "power-saver" : m === "boost" ? "performance" : "balanced"
        var acpi = m === "saving" ? "quiet" : m === "boost" ? "performance" : "balanced"
        root.lastError = ""
        root.mode = m                  // optimistic; refresh confirms
        setProc.command = ["sh", "-c",
            "if command -v powerprofilesctl >/dev/null 2>&1; then " +
            "powerprofilesctl set '" + ppd + "' 2>&1; else " +
            "echo '" + acpi + "' > /sys/firmware/acpi/platform_profile 2>&1; fi"]
        setProc.running = true
    }

    Process {
        id: setProc
        stdout: StdioCollector {
            onStreamFinished: { if (this.text.trim().length) root.lastError = this.text.trim() }
        }
        onExited: root.refresh()
    }

    Timer { interval: 5000; running: true; repeat: true; onTriggered: root.refresh() }
}
