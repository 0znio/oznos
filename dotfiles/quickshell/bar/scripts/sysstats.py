#!/usr/bin/env python3
"""
sysstats.py — one JSON line of machine stats for the Quickshell system monitor.

Called every couple of seconds by SysStats.qml. It reports RAW counters for CPU
time (jiffies) rather than a percentage: a process spawned fresh each tick has
no previous sample to diff against, so the caller keeps the history and does the
subtraction. Everything else is an instantaneous reading and is sent as-is.

GPUs are enumerated from DRM, not from any one vendor tool, because a laptop
like the one this was written on has two of them — an AMD iGPU driving the
internal panel and an NVIDIA dGPU that idles at 0% — and asking only nvidia-smi
reports the card that is doing nothing. Each card is matched back to its PCI
address so NVIDIA's own telemetry lands on the right entry in the list.
"""
import glob
import json
import os
import re
import subprocess

def read(path, default=None):
    try:
        with open(path) as fh:
            return fh.read().strip()
    except OSError:
        return default

def read_int(path, default=None):
    v = read(path)
    try:
        return int(v)
    except (TypeError, ValueError):
        return default

# ── CPU ──────────────────────────────────────────────────────────────────────
def cpu_times():
    """Aggregate jiffies from /proc/stat: (busy, total). Idle = idle + iowait."""
    line = read("/proc/stat", "").split("\n")[0]
    f = [int(x) for x in line.split()[1:]]
    if len(f) < 5:
        return None
    total = sum(f)
    idle = f[3] + f[4]
    return {"busy": total - idle, "total": total}

def hwmon_by_name():
    out = {}
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        out.setdefault(read(os.path.join(h, "name")), []).append(h)
    return out

def hwmon_temp(hwmon_dir, labels=None):
    """Temperature in °C from a hwmon dir, optionally matching a label."""
    for inp in sorted(glob.glob(os.path.join(hwmon_dir, "temp*_input"))):
        if labels:
            lab = read(inp.replace("_input", "_label"))
            if lab not in labels:
                continue
        v = read_int(inp)
        if v is not None:
            return round(v / 1000.0, 1)
    return None

def cpu_model():
    """Trimmed marketing name, e.g. 'Ryzen 7 8845HS'. Falls back to blank."""
    for line in read("/proc/cpuinfo", "").split("\n"):
        if line.startswith("model name"):
            n = line.split(":", 1)[1].strip()
            n = re.sub(r"\((R|TM|r|tm)\)|\bCPU\b|\bProcessor\b|\bwith .*$", "", n)
            n = re.sub(r"\b(AMD|Intel|Genuine)\b", "", n)
            n = re.sub(r"\s+(with|w/)\s.*$", "", n)
            n = re.sub(r"@.*$", "", n)
            return re.sub(r"\s{2,}", " ", n).strip(" -")
    return ""

def cpu_temp(hw):
    # Preference order: the vendor's own die sensor, then the generic ACPI zone.
    for name, labels in (("k10temp", ("Tctl", "Tdie")),
                         ("zenpower", ("Tdie", "Tctl")),
                         ("coretemp", ("Package id 0",)),
                         ("coretemp", None),
                         ("acpitz", None)):
        for d in hw.get(name, []):
            t = hwmon_temp(d, labels)
            if t is not None:
                return t
    return None

# ── GPUs ─────────────────────────────────────────────────────────────────────
VENDOR = {"0x10de": "nvidia", "0x1002": "amd", "0x1022": "amd", "0x8086": "intel"}
PRETTY = {"nvidia": "NVIDIA", "amd": "AMD", "intel": "Intel"}

def short_slot(s):
    """Normalise any PCI address spelling to 'bb:dd.f'.

    DRM links read back as 0000:01:00.0 while nvidia-smi prints the same device
    as 00000000:01:00.0, so the two never compare equal without this.
    """
    parts = (s or "").lower().strip().split(":")
    return ":".join(parts[-2:]) if len(parts) >= 2 else s

def pci_name(slot):
    """Marketing-ish name from lspci; the kernel only exposes the codename.

    lspci renders NVIDIA parts as "GB207M [GeForce RTX 5050 Max-Q / Mobile]" —
    the useful half is inside the brackets. AMD parts come back as
    "HawkPoint1 [1002:1900]", where the brackets are just the PCI ID, so a
    bracket that looks like an ID is discarded instead.
    """
    try:
        out = subprocess.run(["lspci", "-mm", "-s", slot], capture_output=True,
                             text=True, timeout=2).stdout
        vals = [a or b for a, b in re.findall(r'"([^"]*)"|(\S+)', out)]
        if len(vals) < 4:
            return None
        dev = vals[3]
        m = re.search(r"\[([^\]]+)\]", dev)
        if m and not re.fullmatch(r"[0-9a-f]{4}:[0-9a-f]{4}", m.group(1)):
            return m.group(1).strip()
        return re.sub(r"\s*\[[^\]]*\]", "", dev).strip() or None
    except (OSError, subprocess.SubprocessError):
        return None

def nvidia_telemetry():
    """PCI slot → NVIDIA's own counters. Empty dict when no driver is loaded."""
    try:
        out = subprocess.run(
            ["nvidia-smi",
             "--query-gpu=pci.bus_id,name,utilization.gpu,memory.used,"
             "memory.total,temperature.gpu",
             "--format=csv,noheader,nounits"],
            capture_output=True, text=True, timeout=4).stdout
    except (OSError, subprocess.SubprocessError):
        return {}

    def num(s):
        try:
            return float(s)
        except ValueError:
            return None

    res = {}
    for line in out.strip().split("\n"):
        f = [x.strip() for x in line.split(",")]
        if len(f) < 6:
            continue
        # "00000000:01:00.0" → "01:00.0", matching the DRM device link.
        mu, mt = num(f[3]), num(f[4])
        res[short_slot(f[0])] = {
            "name": f[1],
            "util": num(f[2]),
            "memUsed": mu * 1024 * 1024 if mu is not None else None,
            "memTotal": mt * 1024 * 1024 if mt is not None else None,
            "temp": num(f[5]),
        }
    return res

def gpus(hw):
    nv = nvidia_telemetry()
    out = []
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        if "-" in os.path.basename(card):      # connector entry (card1-eDP-1)
            continue
        dev = os.path.join(card, "device")
        if not os.path.exists(dev):
            continue
        slot = os.path.basename(os.path.realpath(dev))
        vendor = VENDOR.get(read(os.path.join(dev, "vendor")), "other")
        driver = os.path.basename(os.path.realpath(os.path.join(dev, "driver"))) \
            if os.path.exists(os.path.join(dev, "driver")) else ""

        # lspci names AMD integrated parts by codename ("HawkPoint1"), which
        # tells a user nothing; there is no marketing string anywhere in sysfs,
        # so fall back to the family name rather than print the codename.
        nm = pci_name(slot) or PRETTY.get(vendor, "GPU")
        if vendor == "amd" and not re.search(r"radeon|\bRX\b", nm, re.I):
            nm = "Radeon Graphics"

        vram_total = 0
        g = {"slot": slot, "vendor": vendor, "driver": driver, "name": nm,
             "util": None, "temp": None, "memUsed": None, "memTotal": None,
             "memKind": "VRAM"}

        # amdgpu is the one driver that exports busy% and VRAM through sysfs.
        g["util"] = read_int(os.path.join(dev, "gpu_busy_percent"))
        g["memUsed"] = read_int(os.path.join(dev, "mem_info_vram_used"))
        g["memTotal"] = read_int(os.path.join(dev, "mem_info_vram_total"))

        # An APU's "VRAM" is a carve-out of a few hundred MB that sits close to
        # full whenever the desktop is running; reporting it alone makes an idle
        # integrated chip look out of memory. The driver spills into GTT
        # (borrowed system RAM), so the honest pool for a shared-memory GPU is
        # both together.
        vram_total = g["memTotal"] or 0      # before any GTT merge below
        gtt_u = read_int(os.path.join(dev, "mem_info_gtt_used"))
        gtt_t = read_int(os.path.join(dev, "mem_info_gtt_total"))
        if gtt_t and (g["memTotal"] or 0) < 2 * 1024 ** 3:
            g["memUsed"] = (g["memUsed"] or 0) + gtt_u
            g["memTotal"] = (g["memTotal"] or 0) + gtt_t
            g["memKind"] = "shared"
        for h in glob.glob(os.path.join(dev, "hwmon", "hwmon*")):
            t = hwmon_temp(h, ("edge", "junction")) or hwmon_temp(h)
            if t is not None:
                g["temp"] = t
                break

        # NVIDIA exposes none of the above; overlay nvidia-smi onto the card.
        nvt = nv.get(short_slot(slot))
        if nvt:
            for k, v in nvt.items():
                if v is not None:
                    g[k] = v

        # iGPU vs dGPU is worth surfacing: on a hybrid laptop the integrated
        # chip does all the desktop compositing while the discrete one idles,
        # and a bare vendor name gives no hint which is which. NVIDIA display
        # parts are always discrete; elsewhere a tiny (or absent) VRAM carve-out
        # means the memory is really borrowed system RAM.
        # Classified from the dedicated VRAM only: the GTT merge above inflates
        # memTotal into the tens of GB for exactly the chips that are integrated.
        g["kind"] = "dgpu" if (vendor == "nvidia"
                               or vram_total >= 2 * 1024 ** 3) else "igpu"
        out.append(g)

    # Labels are what the UI actually prints, so they have to stay distinct when
    # a machine holds two cards from the same vendor.
    seen = {}
    for g in out:
        seen[g["vendor"]] = seen.get(g["vendor"], 0) + 1
    n = {}
    for g in out:
        base = PRETTY.get(g["vendor"], "GPU")
        if seen[g["vendor"]] > 1:
            n[g["vendor"]] = n.get(g["vendor"], 0) + 1
            base = "%s %d" % (base, n[g["vendor"]])
        g["label"] = base
    return out

# ── output ───────────────────────────────────────────────────────────────────
def main():
    hw = hwmon_by_name()

    mem = {}
    for line in read("/proc/meminfo", "").split("\n"):
        m = re.match(r"(\w+):\s+(\d+)", line)
        if m:
            mem[m.group(1)] = int(m.group(2)) * 1024

    try:
        st = os.statvfs("/")
        disk_total = st.f_blocks * st.f_frsize
        disk_used = disk_total - st.f_bfree * st.f_frsize
    except OSError:
        disk_total = disk_used = 0

    total = mem.get("MemTotal", 0)
    try:
        uptime = float(read("/proc/uptime", "0").split()[0])
    except (ValueError, IndexError):
        uptime = 0.0

    print(json.dumps({
        "cpu": dict(cpu_times() or {"busy": 0, "total": 0},
                    temp=cpu_temp(hw),
                    model=cpu_model(),
                    cores=os.cpu_count() or 0),
        "uptime": uptime,
        "ram": {"used": total - mem.get("MemAvailable", 0), "total": total},
        "swap": {"used": mem.get("SwapTotal", 0) - mem.get("SwapFree", 0),
                 "total": mem.get("SwapTotal", 0)},
        "disk": {"used": disk_used, "total": disk_total},
        "gpus": gpus(hw),
    }, separators=(",", ":")))

if __name__ == "__main__":
    main()
