-- █▄░█ █░█ █ █▀▄ █ ▄▀█
-- █░▀█ ▀▄▀ █ █▄▀ █ █▀█
-- See https://wiki.hypr.land/Nvidia/
--
-- This machine is a HYBRID laptop: the internal panel (eDP-1) hangs off the AMD
-- iGPU, and the NVIDIA dGPU is only useful for render offload. Most of the
-- classic "NVIDIA on Wayland" env vars assume NVIDIA is the *only* GPU, and on a
-- hybrid box they range from pointless to actively wrong. Each removal below was
-- verified on this system rather than copied from a guide.
--
-- Driver at time of writing: 610.57.04 (open module), Hyprland 0.56.2.

-- REMOVED: WLR_DRM_NO_ATOMIC = 1
--   Dead config. That is a wlroots variable, and Hyprland has used aquamarine
--   since 0.42. Verified: the string does not appear in the Hyprland binary or
--   in libaquamarine at all (the aquamarine equivalent is AQ_NO_ATOMIC, which
--   you do NOT want — atomic modesetting is the good path on amdgpu).

-- REMOVED: LIBVA_DRIVER_NAME = "nvidia"
--   Harmful here. It is a *global* override, so every app got the NVIDIA VA-API
--   driver — including the many that render on the iGPU. Verified with
--   `ffmpeg -init_hw_device vaapi` + LIBVA_MESSAGING_LEVEL: with the var unset,
--   libva already picks correctly per render node —
--       renderD129 (amdgpu) -> radeonsi_drv_video.so
--       renderD128 (nvidia) -> nvidia_drv_video.so
--   so the override only ever forced the *wrong* driver on the iGPU path.
--   (libva-nvidia-driver is also documented as targeting Firefox specifically,
--   and wants NVD_BACKEND=direct, which was never set here either.)

-- REMOVED: __GLX_VENDOR_LIBRARY_NAME = "nvidia"
--   This is half of the PRIME render-offload pair; the other half
--   (__NV_PRIME_RENDER_OFFLOAD=1) was never set, so this just forced every GLX
--   app onto the dGPU — costing battery, and only affecting GLX/XWayland anyway.
--   Offload belongs per-app, not session-wide:
--       pacman -S nvidia-prime   # then:  prime-run <app>
--   which sets both variables for that one process.

-- REMOVED: __GL_VRR_ALLOWED = 1
--   Inert on this machine: VRR is off in the compositor (misc:vrr = 0) and the
--   panel is driven by amdgpu, so an NVIDIA-specific VRR hint has nothing to
--   act on.

-- Nothing needs to be exported here on this hardware. The file is kept because
-- hyprland.lua requires it and install.sh comments that require out on
-- non-NVIDIA machines; add machine-specific NVIDIA vars here if they earn it.
