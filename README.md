# Arlinux Omarchy

Arlinux Omarchy packages a pinned upstream Omarchy desktop on Arch Linux ARM
for [arlinux-rootfs](https://github.com/taowen/arlinux-rootfs). It demonstrates
a full Hyprland-oriented desktop using the host-provided anhyprland compositor.

This repository contains only the Linux distribution recipe and its Omarchy
adaptation. It does not contain or require the Android host source.

Builds and releases follow the [canonical build and release guide](https://github.com/taowen/arlinux-rootfs/blob/main/docs/BUILD.md). This repository provides a distribution recipe and does not maintain a separate build entry point.

## Repository layout

- `rootfs.lock.json` pins the Arch Linux ARM archive and Omarchy commit.
- `third_party/omarchy` tracks the upstream source as a submodule.
- `tools/seed.sh` assembles and adapts the immutable desktop source.
- `tools/post-seed.sh` initializes trusted package signing keys.
- `guest/build-desktop.sh` installs desktop dependencies in a disposable Linux chroot on the build runner.
- `guest/first-boot.sh` configures each imported instance without network access.
- `guest/session.sh` starts the shell and OpenCode on anhyprland.

The adaptation removes services owned by Android and keeps upstream source
changes as an explicit patch. Shared glibc, graphics, bundle, and host UI code
does not belong in this repository.

## Mobile Omarchy desktop

The bundle includes Omarchy's Quickshell desktop and the themes from the pinned version. The offline bundle includes Foot as the default terminal, Neovim, Thunar,
Git and common shell tools, plus Evince, imv, and mpv. First launch does not update packages or contact mirrors. The desktop menu is
limited to actions that can run in the Android-hosted Arch Linux ARM session;
it includes OpenCode, files, development tools, themes, community plugins,
and package management. Node.js, Ruby, and PHP/Composer can be installed on
demand from the menu rather than inflating every new instance.

The Appearance menu uses Omarchy's workspace layouts, dock, theme picker, and
bar and window controls. Floating workspaces use Hyprland's native window
controls. The upstream titlebar plugin is optional and the Android bundle does
not install it. Setup > Language changes the shell and menu language. Android
continues to supply the system locale and input method.
Work > Scratchpad Console opens the same console as Super + Grave.

OpenCode Desktop is the optional integrated agent. Apps and the host AI voice
entry download and install it on first use. `omarchy agent` focuses its existing
window, while `omarchy agent prompt "TASK"` sends a task to its current session.
The packaged Omarchy skill is adapted for OpenCode's global skill directory so
the agent can discover desktop commands without assuming a PC's `sudo`,
systemd, or hardware controls. Android's right-edge voice interaction also
submits to the same OpenCode window. Other upstream agent CLIs are not installed
or selected by default.
Package transactions use the host's existing virtual-root launcher through a
same-app-UID local socket; the desktop itself remains unprivileged and no
Android root permission is required. In a terminal, use `omarchy-pacman
install PACKAGE` or `omarchy-pacman update`; direct `pacman -S` from the
unprivileged desktop cannot write the root filesystem.

Android owns the device's power, network, Bluetooth, input method, and audio
service. Their PC-specific Omarchy controls are not exposed as broken menu
entries. Likewise, the upstream Windows VM and x86 PC-gaming installers are
not available in this ARM application. Other Arch Linux ARM packages can be
installed with the package menu or `omarchy-pacman` in a terminal.
Upstream's automatic `systemd-coredump` handoff and multi-agent subscription
panel are not available in this Android session.

## License

The distribution recipe is GPL-3.0-or-later. The pinned Omarchy source and all
downloaded packages retain their upstream licenses.
