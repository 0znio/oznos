pragma Singleton
//
// Hotspot service — nmcli Wi-Fi Access-Point wrapper.
//
// Turns this machine's Wi-Fi radio into a shared access point so other devices
// can connect to it. The SSID and password are user-editable (persisted in the
// Settings store) and applied to a single dedicated connection profile named
// `conName`, so re-toggling reuses the same profile.
//
// NOTE: on the vast majority of cards a single radio can't be a client (STA) and
// an access point (AP) at the same time, so turning the hotspot on usually drops
// the current Wi-Fi connection. That's a hardware limitation, not a bug — the
// Control Center surfaces it as a hint.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // the one profile this service manages
    readonly property string conName: "OznOS Hotspot"

    // ---- state ----
    property bool active: false        // hotspot currently broadcasting
    property bool busy: false          // a start/stop is in flight
    property string lastError: ""
    property string apDevice: ""       // Wi-Fi interface hosting the AP
    property int clients: -1           // connected devices (-1 = unknown/off)

    // ---- config (editable, persisted via Settings) ----
    // Blank SSID falls back to a sensible default so the field is never empty.
    readonly property string ssid: (Settings.hotspotSsid || "").trim().length
                                   ? Settings.hotspotSsid.trim() : "OznOS-Hotspot"
    readonly property string password: Settings.hotspotPassword || ""
    // "bg" = 2.4 GHz (widest compatibility), "a" = 5 GHz (faster, shorter range;
    // not every adapter or regulatory region allows a 5 GHz AP).
    readonly property string band: (Settings.hotspotBand === "a") ? "a" : "bg"

    // WPA needs an 8–63 char passphrase; enforce it before we hand it to nmcli.
    function validate() {
        if (root.ssid.length === 0) return "Enter a network name"
        if (root.password.length < 8) return "Password needs at least 8 characters"
        return ""
    }

    function refresh() { statusProc.running = true }
    function toggle() { root.active ? root.disable() : root.enable() }

    // Switch band (2.4 ↔ 5 GHz). Persist it, and if the AP is already up, restart
    // it on the new band so the change takes effect immediately.
    function setBand(b) {
        Settings.hotspotBand = (b === "a") ? "a" : "bg"
        Settings.save()
        if (root.active) root.enable()
    }

    function enable() {
        var err = root.validate()
        if (err.length) { root.lastError = err; return }
        root.lastError = ""; root.busy = true
        // `nmcli device wifi hotspot` creates (or updates) the named profile with
        // this SSID/password and activates it in one shot. Passed as argv, so
        // spaces / symbols in the name or password are safe (no shell parsing).
        var cmd = ["nmcli", "device", "wifi", "hotspot",
                   "con-name", root.conName,
                   "ssid", root.ssid,
                   "band", root.band]
        // 5 GHz: pin a non-DFS, IR-capable channel (36). NetworkManager's auto
        // pick often lands on a no-IR/radar channel where the AP can't beacon.
        if (root.band === "a") cmd.push("channel", "36")
        cmd.push("password", root.password)
        upProc.command = cmd

        // 5 GHz also needs the radio free: a single radio can't be a 5 GHz *client*
        // and a 5 GHz *AP* at once (a 2.4 GHz AP can run alongside a client, which
        // is why 2.4 works untouched). So for 5 GHz run a preflight first — drop the
        // Wi-Fi client + best-effort region self-heal — then bring the AP up. 2.4 GHz
        // goes straight to radio-on.
        if (root.band === "a") prep5gProc.running = true
        else radioOnProc.running = true
    }

    // 5 GHz preflight: best-effort region set (no-op without the installer's sudoers
    // helper) + drop the Wi-Fi client so the radio is free for a 5 GHz AP.
    Process {
        id: prep5gProc
        command: ["sh", "-c",
            "sudo -n /usr/local/bin/oznos-wifi-region >/dev/null 2>&1; " +
            "dev=$(nmcli -t -f DEVICE,TYPE device status | awk -F: '$2==\"wifi\"{print $1; exit}'); " +
            "[ -n \"$dev\" ] && nmcli device disconnect \"$dev\" >/dev/null 2>&1; true"]
        onExited: radioOnProc.running = true   // proceed regardless of the result
    }

    function disable() {
        root.busy = true; root.lastError = ""
        downProc.command = ["nmcli", "connection", "down", "id", root.conName]
        downProc.running = true
    }

    // radio on → then the hotspot command (chained so ordering is guaranteed)
    Process {
        id: radioOnProc
        command: ["nmcli", "radio", "wifi", "on"]
        onExited: upProc.running = true
    }
    Process {
        id: upProc
        stderr: StdioCollector { id: upErr }
        onExited: function (code) {
            root.busy = false
            if (code === 0) { root.lastError = "" }
            else {
                var msg = (upErr.text || "").trim()
                // The near-universal cause of a shared-mode failure is a missing
                // dnsmasq (NetworkManager needs it to hand out IPs to clients).
                if (msg.indexOf("IP configuration could not be reserved") >= 0)
                    root.lastError = "Install dnsmasq to share a hotspot"
                else if (root.band === "a")
                    // busy-radio + bad-channel (the common causes) are handled by
                    // the preflight; whatever's left is usually adapter/region.
                    root.lastError = "5 GHz failed — try 2.4 GHz"
                else
                    root.lastError = msg.length ? msg.replace(/^Error:\s*/, "")
                                                : "Couldn't start the hotspot"
            }
            root.refresh()
        }
    }
    Process {
        id: downProc
        onExited: function (code) {
            root.busy = false
            root.lastError = code !== 0 ? "Couldn't stop the hotspot" : ""
            root.refresh()
        }
    }

    // ---- status (is our profile active, and on which device?) ----
    Process {
        id: statusProc
        command: ["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show", "--active"]
        stdout: StdioCollector {
            onStreamFinished: {
                var on = false, dev = ""
                var lines = this.text.trim().split("\n")
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue
                    // NAME:TYPE:DEVICE — our conName has no ':' so a plain split is fine
                    var f = lines[i].split(":")
                    var name = f[0]
                    var type = f[1] || ""
                    var device = f[f.length - 1] || ""
                    if (name === root.conName && type.indexOf("wireless") >= 0) {
                        on = true; dev = device; break
                    }
                }
                root.active = on
                root.apDevice = dev
                if (on && dev.length) clientsProc.running = true
                else root.clients = -1
            }
        }
    }

    // ---- connected-client count (best effort via `iw`; 0 if unavailable) ----
    Process {
        id: clientsProc
        command: ["sh", "-c",
            "iw dev '" + root.apDevice + "' station dump 2>/dev/null | grep -c '^Station' || echo 0"]
        stdout: StdioCollector {
            onStreamFinished: { root.clients = parseInt(this.text.trim()) || 0 }
        }
    }

    Timer {
        interval: 6000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
