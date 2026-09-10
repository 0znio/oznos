pragma Singleton
//
// SysStats — polls RAM, disk and GPU usage for the clock popup.
// One shell call every 2s, parsed into 0..1 fractions + human captions.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property real ramPct: 0          // 0..1
    property real ramUsedGB: 0
    property real ramTotalGB: 0

    property real diskPct: 0
    property real diskUsedGB: 0
    property real diskTotalGB: 0

    property real gpuPct: 0
    property real gpuMemUsedGB: 0
    property real gpuMemTotalGB: 0

    function refresh() { proc.running = true }

    Process {
        id: proc
        command: ["sh", "-c",
            "grep -E 'MemTotal|MemAvailable' /proc/meminfo; echo '---'; " +
            "df -B1 --output=used,size / | tail -1; echo '---'; " +
            "nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total " +
            "--format=csv,noheader,nounits 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                var GB = 1024 * 1024 * 1024
                var blocks = this.text.split("---")

                // --- RAM (kB) ---
                var total = 0, avail = 0
                var ml = (blocks[0] || "").trim().split("\n")
                for (var i = 0; i < ml.length; i++) {
                    var m = ml[i].match(/(\w+):\s+(\d+)/)
                    if (!m) continue
                    if (m[1] === "MemTotal") total = parseInt(m[2]) * 1024
                    else if (m[1] === "MemAvailable") avail = parseInt(m[2]) * 1024
                }
                if (total > 0) {
                    var used = total - avail
                    root.ramTotalGB = total / GB
                    root.ramUsedGB = used / GB
                    root.ramPct = used / total
                }

                // --- Disk (bytes): "used size" ---
                var df = (blocks[1] || "").trim().split(/\s+/)
                if (df.length >= 2) {
                    var du = parseFloat(df[0]), ds = parseFloat(df[1])
                    if (ds > 0) {
                        root.diskUsedGB = du / GB
                        root.diskTotalGB = ds / GB
                        root.diskPct = du / ds
                    }
                }

                // --- GPU: "util, memUsed, memTotal" (MiB) ---
                var g = (blocks[2] || "").trim().split(",")
                if (g.length >= 3) {
                    root.gpuPct = (parseFloat(g[0]) || 0) / 100
                    root.gpuMemUsedGB = (parseFloat(g[1]) || 0) / 1024
                    root.gpuMemTotalGB = (parseFloat(g[2]) || 0) / 1024
                }
            }
        }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: proc.running = true
    }
}
