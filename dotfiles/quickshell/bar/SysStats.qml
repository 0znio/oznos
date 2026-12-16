pragma Singleton
//
// SysStats — CPU, memory, disk and per-GPU telemetry for the clock popup.
//
// The heavy lifting is in scripts/sysstats.py, which emits one JSON line per
// tick. Two things are worth knowing about the shape of that data:
//
//   * CPU arrives as raw /proc/stat jiffies, not a percentage. A process that
//     is spawned fresh every tick cannot diff against its own previous sample,
//     so the subtraction happens here, where the last reading survives.
//
//   * `gpus` is a list, not a single card. Hybrid laptops carry two, and the
//     one that matters is usually NOT the discrete one — it idles at 0% while
//     the integrated chip does the compositing. Both are reported; the UI
//     shows them side by side rather than guessing.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property real cpuPct: 0          // 0..1
    property real cpuTemp: -1        // °C, -1 when no sensor was found
    property string cpuModel: ""     // "Ryzen 7 260", "Core i7-12700H", …
    property int cpuCores: 0         // logical CPUs
    property real uptime: 0          // seconds since boot

    property real ramPct: 0
    property real ramUsedGB: 0
    property real ramTotalGB: 0

    property real diskPct: 0
    property real diskUsedGB: 0
    property real diskTotalGB: 0

    // [{ label, name, kind, pct, temp, memUsedGB, memTotalGB, hasUtil, hasMem }]
    // pct is 0..1; hasUtil is false for drivers that expose no busy counter
    // (i915/xe have none), which the UI renders as a dash rather than a
    // confident 0%.
    property var gpus: []

    // Previous CPU sample. -1 means "no baseline yet", so the first tick after
    // startup reports 0 instead of the meaningless since-boot average.
    property real _cpuBusy: -1
    property real _cpuTotal: -1

    readonly property string _script:
        Quickshell.env("HOME") + "/.config/quickshell/bar/scripts/sysstats.py"

    function refresh() { proc.running = true }

    Process {
        id: proc
        command: ["python3", root._script]
        stdout: StdioCollector {
            onStreamFinished: {
                var GB = 1024 * 1024 * 1024
                var d
                try { d = JSON.parse(this.text) } catch (e) { return }
                if (!d) return

                // --- CPU: percentage of jiffies spent busy since the last tick ---
                if (d.cpu) {
                    var dt = d.cpu.total - root._cpuTotal
                    var db = d.cpu.busy - root._cpuBusy
                    // dt <= 0 guards the first sample and a counter reset
                    // (suspend/resume can hand back a smaller total).
                    root.cpuPct = (root._cpuTotal >= 0 && dt > 0)
                        ? Math.max(0, Math.min(1, db / dt)) : 0
                    root._cpuBusy = d.cpu.busy
                    root._cpuTotal = d.cpu.total
                    root.cpuTemp = (d.cpu.temp === null || d.cpu.temp === undefined)
                        ? -1 : d.cpu.temp
                    root.cpuModel = d.cpu.model || ""
                    root.cpuCores = d.cpu.cores || 0
                }
                root.uptime = d.uptime || 0

                if (d.ram && d.ram.total > 0) {
                    root.ramTotalGB = d.ram.total / GB
                    root.ramUsedGB = d.ram.used / GB
                    root.ramPct = d.ram.used / d.ram.total
                }

                if (d.disk && d.disk.total > 0) {
                    root.diskTotalGB = d.disk.total / GB
                    root.diskUsedGB = d.disk.used / GB
                    root.diskPct = d.disk.used / d.disk.total
                }

                var list = []
                var src = d.gpus || []
                for (var i = 0; i < src.length; i++) {
                    var g = src[i]
                    var hasUtil = (g.util !== null && g.util !== undefined)
                    var hasMem = (g.memTotal !== null && g.memTotal !== undefined
                                  && g.memTotal > 0)
                    list.push({
                        label: g.label || "GPU",
                        name: g.name || "",
                        kind: g.kind || "",
                        pct: hasUtil ? Math.max(0, Math.min(1, g.util / 100)) : 0,
                        temp: (g.temp === null || g.temp === undefined) ? -1 : g.temp,
                        memKind: g.memKind || "VRAM",
                        memUsedGB: hasMem ? (g.memUsed || 0) / GB : 0,
                        memTotalGB: hasMem ? g.memTotal / GB : 0,
                        hasUtil: hasUtil,
                        hasMem: hasMem
                    })
                }
                root.gpus = list
            }
        }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: proc.running = true
    }
}
