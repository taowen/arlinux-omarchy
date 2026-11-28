#!/bin/sh
# Build-only package preparation in a disposable instance. Never a consumer entry point.
set -eu
root=/
# pacman's GnuPG agent inherits the setup process's stdout/stderr pipes.
# Close it before returning so Android can observe the completed first boot.
trap 'gpgconf --homedir "$root/etc/pacman.d/gnupg" --kill all >/dev/null 2>&1 || true' EXIT
if [ ! -s "$root/etc/machine-id" ]; then
    chmod u+w "$root/etc/machine-id"
    tr -d '-' < /proc/sys/kernel/random/uuid > "$root/etc/machine-id"
    chmod 444 "$root/etc/machine-id"
fi
# libalpm canonicalizes these paths inside libc, so supply real app paths.
mkdir -p "$root/etc/pacman.d/gnupg" "$root/var/lib/pacman" "$root/var/cache/pacman/pkg" "$root/var/log"
cat > "$root/etc/pacman.d/arlinux.conf" <<EOF
RootDir = $root
DBPath = $root/var/lib/pacman
CacheDir = $root/var/cache/pacman/pkg
LogFile = $root/var/log/pacman.log
GPGDir = $root/etc/pacman.d/gnupg
HookDir = $root/etc/pacman.d/hooks
DisableSandboxFilesystem
EOF
if ! grep -q '^Include = /etc/pacman.d/arlinux.conf$' "$root/etc/pacman.conf"; then
    sed -i '/^\[options\]/a Include = /etc/pacman.d/arlinux.conf' "$root/etc/pacman.conf"
fi
# Android's keyboard supplies emoji search. Keep the normal CJK faces and
# terminal styles available offline without shipping every font weight.
cat > "$root/etc/pacman.d/arlinux-desktop-resources.conf" <<'RESOURCES'
NoExtract = usr/share/ibus/dicts/*
NoExtract = usr/share/fonts/noto-cjk/Noto*CJK-*.ttc !usr/share/fonts/noto-cjk/Noto*CJK-Regular.ttc !usr/share/fonts/noto-cjk/Noto*CJK-Bold.ttc
NoExtract = usr/share/fonts/TTF/JetBrainsMono*.ttf !usr/share/fonts/TTF/JetBrainsMono*-Regular.ttf !usr/share/fonts/TTF/JetBrainsMono*-Bold.ttf !usr/share/fonts/TTF/JetBrainsMono*-Italic.ttf !usr/share/fonts/TTF/JetBrainsMono*-BoldItalic.ttf
RESOURCES
if ! grep -q '^Include = /etc/pacman.d/arlinux-desktop-resources.conf$' "$root/etc/pacman.conf"; then
    sed -i '/^\[options\]/a Include = /etc/pacman.d/arlinux-desktop-resources.conf' "$root/etc/pacman.conf"
fi
# Android already assigns this APK its UID; it cannot switch to the ALPM user.
# The tested Android kernel does not implement Landlock.
sed -i '/^DownloadUser[[:space:]]*=/d' "$root/etc/pacman.conf"
mkdir -p "$root/etc/ld.so.conf.d"
ldconfig
# Android supplies identity and service management. Keep package scriptlets
# and desktop-cache hooks, but omit Linux boot/service-account operations.
mkdir -p "$root/etc/pacman.d/hooks"
for hook in 20-systemd-sysusers.hook 21-systemd-tmpfiles.hook \
            10-openssh-mark-sshd-for-restart.hook \
            60-mkinitcpio-remove.hook 90-mkinitcpio-install.hook; do
    ln -sfn /dev/null "$root/etc/pacman.d/hooks/$hook"
done
[ -f "$root/etc/pacman.d/gnupg/arlinux-populated" ] || {
    echo 'Bundle is missing its prebuilt pacman trust database' >&2; exit 1;
}
# Omarchy-only packages come from archlinuxcn. Keep it after the official
# repositories so it cannot replace the base Arch Linux ARM runtime.
if ! grep -q '^\[archlinuxcn\]$' "$root/etc/pacman.conf"; then
    printf '\n' >> "$root/etc/pacman.conf"
    cat "$root/usr/lib/arlinux/guest/archlinuxcn.conf" >> "$root/etc/pacman.conf"
fi
set -- foot curl ca-certificates ttf-dejavu noto-fonts-cjk noto-fonts-emoji fontconfig xorg-xrdb dbus \
    at-spi2-core ibus python-dbus python-atspi python-gobject python-pip mpg123 \
    wl-clipboard wtype xclip xdotool patch wayland libx11 libxcb libxxf86vm \
    gtk3 nss libxss libxtst libsecret alsa-plugins libpulse \
    cups libdrm pango cairo \
    quickshell qt6-declarative qt6-svg qt6-wayland qt6-multimedia qt6-5compat qt6-imageformats \
    inotify-tools hyprutils hyprwire re2 readline jq socat imagemagick libnotify \
    ttf-jetbrains-mono-nerd noto-fonts bash-completion xdg-utils xdg-terminal-exec \
    neovim thunar papirus-icon-theme \
    git ripgrep fd fzf bat eza zoxide tmux btop fastfetch lazygit gum \
    evince imv mpv
packages_ready=$root/var/lib/arlinux/omarchy-packages-ready
if [ ! -f "$packages_ready" ]; then
    echo 'ARLINUX:Updating Arch Linux ARM and installing desktop components...'
    # Keep rolling library transitions in one transaction, including upgrades
    # to applications that still depend on the seed's older shared libraries.
    pacman -Syyu --needed --noconfirm "$@"
    mkdir -p "$(dirname "$packages_ready")"
    : > "$packages_ready"
    # Let the package runner re-enter with the newly installed glibc.
    exit 75
fi
# Resolve the bundled Mesa's dependencies against the upgraded package set.
/bin/sh /usr/lib/arlinux/install-mesa-arch.sh

if ! python3 -c 'import dogtail, edge_tts' >/dev/null 2>&1; then
    echo 'ARLINUX:Installing desktop automation and online speech support...'
    python3 -m pip install --break-system-packages --no-cache-dir \
        'dogtail==1.0.5' 'edge-tts==7.2.8'
fi
guest=$root/usr/lib/arlinux/guest
# Guest Tools' OpenCode launcher appends this distribution note to its own
# managed instructions and provides the shared arlinux Python package.
mkdir -p "$root/etc/arlinux" "$HOME/.config/opencode/skills"
cp "$guest/opencode-omarchy-AGENTS.md" "$root/etc/arlinux/opencode-AGENTS.md"
skill=$HOME/.config/opencode/skills/omarchy
if [ ! -e "$skill" ] && [ ! -L "$skill" ]; then
    ln -s "$guest/opencode-omarchy-skill" "$skill"
fi

# The instance's first boot supplies its Android PulseAudio socket.
mkdir -p "$root/etc/alsa/conf.d"
cat > "$root/etc/alsa/conf.d/99-arlinux-pulse.conf" <<'ALSA'
pcm.!default { type pulse }
ctl.!default { type pulse }
ALSA

# The compositor runs in Android. Extract only the CLI from the signed Arch
# package, without installing the Linux compositor or its DRM backend. This
# also avoids coupling the client to ARM repository Aquamarine rebuild timing.
if [ ! -x "$root/usr/bin/hyprctl" ]; then
    echo 'ARLINUX:Installing the Hyprland control client...'
    archive=$(pacman -Spdd --print-format '%f' hyprland)
    pacman -Sddw --noconfirm hyprland
    bsdtar -xOf "$root/var/cache/pacman/pkg/$archive" usr/bin/hyprctl > "$root/usr/bin/hyprctl.new"
    chmod 755 "$root/usr/bin/hyprctl.new"
    mv "$root/usr/bin/hyprctl.new" "$root/usr/bin/hyprctl"
    printf '%s\n' "$archive" > "$root/usr/lib/arlinux/hyprctl-package"
fi

python3 -c 'import dogtail, edge_tts, pyatspi'
test -x /usr/bin/hyprctl
mkdir -p /usr/share/arlinux
pacman -Q | awk '{print $1 "\t" $2}' > /usr/share/arlinux/packages.tsv
printf '%s\n' 'omarchy' > /usr/share/arlinux/offline-distribution
printf '1\n' > /usr/share/arlinux/offline-desktop
