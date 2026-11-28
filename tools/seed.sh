#!/usr/bin/env bash
set -euo pipefail
product="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:?rootfs output required}"
cache_root="${ARLINUX_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/arlinux}"
cache="${ARLINUX_DOWNLOAD_CACHE:-$cache_root/downloads}"
mkdir -p "$cache" "$out"
python3 - "$product" "$cache" <<'PY'
import hashlib, json, pathlib, subprocess, sys
p, cache = map(pathlib.Path, sys.argv[1:]); lock = json.loads((p / 'rootfs.lock.json').read_text())
expected = lock['sha256']
archive = cache / ('rootfs-' + expected + '.tar.gz')

def matches(path):
    if not path.is_file():
        return False
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest() == expected

if not matches(archive):
    partial = archive.with_suffix('.part')
    try:
        subprocess.run(['curl', '-fL', '--retry', '2', lock['url'], '-o', str(partial)], check=True)
        if not matches(partial):
            raise SystemExit('Rootfs hash changed; review and update rootfs.lock.json before building')
        partial.replace(archive)
    finally:
        partial.unlink(missing_ok=True)
else:
    print('OK cached Arch Linux ARM base archive', flush=True)
PY
archive="$(python3 -c 'import json,sys; x=json.load(open(sys.argv[1])); print(sys.argv[2]+"/rootfs-"+x["sha256"]+".tar.gz")' "$product/rootfs.lock.json" "$cache")"
tar --delay-directory-restore --no-same-owner --exclude=./dev --exclude=./proc --exclude=./sys \
    --exclude=./boot --exclude=./usr/lib/modules -xzf "$archive" -C "$out"
cp "$product/guest/mirrorlist" "$out/etc/pacman.d/mirrorlist"

# Pin the community repository trust root before the phone ever contacts it.
cn=archlinuxcn-keyring-20260505-1-any.pkg.tar.zst
cn_sha=f8ed39c21babdf8fccfc36f603bc6d99c808332238d7e5297714a0f1f624e17a
if [[ ! -f "$cache/$cn" ]]; then
    curl -fL --retry 2 "https://mirrors.tuna.tsinghua.edu.cn/archlinuxcn/aarch64/$cn" -o "$cache/$cn.part"
    mv "$cache/$cn.part" "$cache/$cn"
fi
echo "$cn_sha  $cache/$cn" | sha256sum -c -
tar --zstd -xf "$cache/$cn" -C "$out" \
    usr/share/pacman/keyrings/archlinuxcn.gpg \
    usr/share/pacman/keyrings/archlinuxcn-trusted \
    usr/share/pacman/keyrings/archlinuxcn-revoked

python3 - "$out" <<'PY'
import pathlib, shutil, sys
root = pathlib.Path(sys.argv[1])
shutil.rmtree(root / 'usr/lib/firmware', ignore_errors=True)
for package in (root / 'var/lib/pacman/local').iterdir():
    desc = package / 'desc'
    if not desc.is_file(): continue
    lines = desc.read_text(errors='replace').splitlines()
    try: name = lines[lines.index('%NAME%') + 1]
    except (ValueError, IndexError): continue
    if name == 'linux-aarch64' or name == 'linux-firmware' or name.startswith('linux-firmware-'):
        shutil.rmtree(package)
PY

python3 - "$product" "$out" <<'PYSEED'
import json, pathlib, re, subprocess, sys
product, out = map(pathlib.Path, sys.argv[1:])
source = product / 'third_party/omarchy'
expected = json.loads((product / 'rootfs.lock.json').read_text())['omarchyCommit']
actual = subprocess.check_output(['git', '-C', source, 'rev-parse', 'HEAD'], text=True).strip()
if actual != expected:
    raise SystemExit('Omarchy checkout does not match rootfs.lock.json')
destination = out / 'usr/share/omarchy'
destination.mkdir(parents=True)
archive = subprocess.Popen(['git', '-C', source, 'archive', expected], stdout=subprocess.PIPE)
try:
    # Background selection uses the still images. The upstream intro player
    # treats a theme without an optional video intro as a static background.
    subprocess.run(['tar', '--exclude=themes/*/backgrounds/intros', '-xf', '-', '-C', destination],
                   stdin=archive.stdout, check=True)
finally:
    archive.stdout.close()
if archive.wait(): raise SystemExit('Omarchy source archive failed')
# Reuse upstream desktop menu definitions while retaining Android's app and
# package launchers. Host power, session, and device management stay in Android.
menu_path = destination / 'default/omarchy/omarchy-menu.jsonc'
json_string = r'("(?:\\.|[^"\\])*")'
comments = re.compile(json_string + r'|//[^\n]*|/\*.*?\*/', re.S)
trailing_commas = re.compile(json_string + r'|,(?=\s*[}\]])')

def keep_string(match):
    return match.group(1) or ''

menu_source = comments.sub(keep_string, menu_path.read_text(encoding='utf-8'))
upstream_menu = json.loads(trailing_commas.sub(keep_string, menu_source))
mobile_menu = json.loads((product / 'guest/menu.json').read_text(encoding='utf-8'))
desktop_entries = (
    'appearance.theme', 'appearance.background', 'appearance.font',
    'appearance.top-bar.position', 'appearance.top-bar.background',
    'appearance.top-bar.indicators.clock', 'appearance.windows',
    'appearance.dock', 'appearance.workspace-layout', 'appearance.animations-on',
    'appearance.animations-off', 'trigger.emoji', 'trigger.toggle.notifications-on',
    'trigger.toggle.notifications-off', 'setup.language',
)
for item_id, entry in upstream_menu.items():
    if any(item_id == prefix or item_id.startswith(prefix + '.') or prefix.startswith(item_id + '.')
           for prefix in desktop_entries):
        mobile_menu.setdefault(item_id, entry)
menu_path.write_text(json.dumps(mobile_menu, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
# Keep terminal text readable at the Android desktop's unscaled output.
foot_config = destination / 'config/foot/foot.ini'
foot_config.write_text(foot_config.read_text().replace(
    'font=JetBrainsMono Nerd Font:size=9\n',
    'font=JetBrainsMono Nerd Font:size=11\n',
))
# The upstream command center dispatches directly from its own bin directory
# rather than through PATH, so its agent command needs the mobile implementation
# at that exact location. Other Omarchy commands remain upstream-owned.
agent = destination / 'bin/omarchy-agent'
agent.write_bytes((product / 'guest/bin/omarchy-agent').read_bytes())
agent.chmod(0o755)
# Android browsers do not consume Omarchy's root-owned Chromium policy files.
# Omit that PC-only retint hook instead of leaving a failing sudo/pkexec action
# in every otherwise successful theme change.
theme_set = destination / 'bin/omarchy-theme-set'
theme_script = theme_set.read_text()
browser_hook = '  omarchy-theme-set-browser\n'
if theme_script.count(browser_hook) != 1:
    raise SystemExit('Omarchy theme browser hook changed upstream')
theme_set.write_text(theme_script.replace(browser_hook, ''))
# Hosted WeChat Input replaces Omarchy's Linux input-method service.
for relative in (
    'default/environment.d/10-omarchy-fcitx.conf',
    'default/systemd/user/omarchy-fcitx5.service',
    'bin/omarchy-restart-xcompose',
    'migrations/1785167800.sh',
):
    path = destination / relative
    if path.exists(): path.unlink()
config = destination / 'config/fcitx5'
if config.exists():
    import shutil
    shutil.rmtree(config)
autostart = destination / 'config/autostart/org.fcitx.Fcitx5.desktop'
if autostart.exists(): autostart.unlink()
packages = destination / 'install/omarchy-base.packages'
packages.write_text('\n'.join(
    line for line in packages.read_text().splitlines()
    if not line.startswith('fcitx5')
) + '\n')
units = destination / 'install/user/first-run/enable-user-units.sh'
units.write_text('\n'.join(
    line for line in units.read_text().splitlines()
    if 'omarchy-fcitx5.service' not in line
) + '\n')
PYSEED

# The shipped shell source is immutable at runtime. Apply the Android AT-SPI
# adaptation and install its icon font while the rootfs is assembled.
patch --batch --forward --fuzz=0 -p1 -d "$out/usr/share/omarchy" \
    < "$product/guest/shell-accessibility.patch"
install -Dm644 "$out/usr/share/omarchy/default/fonts/omarchy/omarchy.ttf" \
    "$out/usr/share/fonts/omarchy/omarchy.ttf"
