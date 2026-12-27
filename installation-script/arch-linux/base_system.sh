#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run this script as your normal user (not root); it uses sudo where needed." >&2
  exit 1
fi

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
USER_NAME="$(id -un)"

# ---------------------------------------------------------------------------
# 1. Enable [multilib] and install official Arch packages
# ---------------------------------------------------------------------------
if grep -q '^#\[multilib\]' /etc/pacman.conf; then
  sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' /etc/pacman.conf
fi

CPU_UCODE=()
if grep -q 'AuthenticAMD' /proc/cpuinfo; then
  CPU_UCODE=(amd-ucode)
elif grep -q 'GenuineIntel' /proc/cpuinfo; then
  CPU_UCODE=(intel-ucode)
fi

OFFICIAL_PKGS=(
  "${CPU_UCODE[@]}"
  # System / kernel / hardware
  base-devel linux-zen linux-zen-headers linux-firmware linux-firmware-marvell sof-firmware
  mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon vulkan-tools mesa-utils lact
  networkmanager openssh ufw tailscale pacman-contrib reflector smartmontools nvme-cli
  zram-generator ddcutil power-profiles-daemon timeshift flatpak
  # Wayland / labwc / Noctalia / desktop rice
  labwc noctalia noctalia-greeter greetd xwayland-satellite xdg-desktop-portal-wlr
  alacritty thunar thunar-archive-plugin thunar-volman tumbler ffmpegthumbnailer poppler-glib
  gvfs xarchiver icoutils pavucontrol playerctl qt6ct adw-gtk-theme stow
  pipewire pipewire-alsa pipewire-jack pipewire-pulse wireplumber gst-plugin-pipewire
  wl-clipboard wlr-randr wev
  noto-fonts noto-fonts-emoji ttf-dejavu ttf-jetbrains-mono-nerd ttf-liberation
  # Shell / CLI / dev
  zsh zsh-syntax-highlighting starship neovim tree-sitter-cli stylua
  git lazygit lazydocker docker docker-compose btop nvtop
  bat eza fd fzf ripgrep jq zoxide ncdu pv strace openbsd-netcat bind wget
  7zip zip unzip unrar cmake go gradle nvm pnpm rustup uv transmission-cli man-db
  # Apps & gaming
  firefox discord vlc vlc-plugins-all libreoffice-still libde265
  steam lutris wine gamemode lib32-gamemode mangohud lib32-mangohud gamescope
)

sudo pacman -Syu --needed "${OFFICIAL_PKGS[@]}"

# ---------------------------------------------------------------------------
# 2. Bootstrap yay (if missing) and install AUR packages
# ---------------------------------------------------------------------------
if ! command -v yay >/dev/null 2>&1; then
  tmp_yay="$(mktemp -d)"
  git clone --depth=1 https://aur.archlinux.org/yay-bin.git "$tmp_yay/yay-bin"
  (cd "$tmp_yay/yay-bin" && makepkg -si --noconfirm)
  rm -rf "$tmp_yay"
fi

AUR_PKGS=(
  antigravity-cli
  artix-games-launcher
  bibata-cursor-theme-bin
  bruno-bin
  bun-bin
  claude-code
  cloudflare-warp-bin
  dbeaver-ce-bin
  google-chrome
  herdr-core-bin
  jdk25-temurin
  jre17-temurin
  opencode-bin
  protonup-qt
  rtk-bin
  ryujinx-bin
  sklauncher-bin
  ttf-nerd-fonts-meta
)

yay -S --needed --noconfirm "${AUR_PKGS[@]}"

# ---------------------------------------------------------------------------
# 3. Colloid-Nord-Dark icons (single variant only, avoids bloated AUR bundle)
# ---------------------------------------------------------------------------
if [[ ! -d "$HOME/.local/share/icons/Colloid-Nord-Dark" ]]; then
  tmp_icons="$(mktemp -d)"
  git clone --depth=1 https://github.com/vinceliuice/Colloid-icon-theme.git "$tmp_icons/Colloid-icon-theme"
  (cd "$tmp_icons/Colloid-icon-theme" && ./install.sh -s nord -t default)
  rm -rf "$tmp_icons"
fi

# ---------------------------------------------------------------------------
# 4. System tuning (ZRAM, gaming sysctl, i2c-dev for ddcutil, user groups)
# ---------------------------------------------------------------------------
# shortcut: /data fstab mount UUID is disk-specific; configure /etc/fstab per disk
sudo tee /etc/systemd/zram-generator.conf > /dev/null <<'EOF'
[zram0]
zram-size = 8192
compression-algorithm = zstd
EOF

if [[ -f /etc/default/grub ]] && ! grep -q 'zswap.enabled=0' /etc/default/grub; then
  sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 zswap.enabled=0"/' /etc/default/grub
  sudo grub-mkconfig -o /boot/grub/grub.cfg
fi

sudo tee /etc/sysctl.d/99-gaming.conf > /dev/null <<'EOF'
vm.swappiness=10
vm.vfs_cache_pressure=50
vm.dirty_ratio=10
vm.dirty_background_ratio=5
EOF
sudo sysctl --system > /dev/null

echo "i2c-dev" | sudo tee /etc/modules-load.d/i2c-dev.conf > /dev/null

sudo usermod -aG wheel,audio,input,storage,video,docker,gamemode "$USER_NAME"
if [[ "$(getent passwd "$USER_NAME" | cut -d: -f7)" != "/bin/zsh" ]]; then
  sudo chsh -s /bin/zsh "$USER_NAME"
fi

# ---------------------------------------------------------------------------
# 5. Noctalia Greeter (greetd) and systemd services
# ---------------------------------------------------------------------------
sudo noctalia-greeter-apply-appearance --setup-system

sudo tee /etc/greetd/config.toml > /dev/null <<'EOF'
[terminal]
vt = 1

[default_session]
command = "/usr/bin/noctalia-greeter-session"
user = "greeter"
EOF

sudo mkdir -p /var/lib/noctalia-greeter
sudo tee /var/lib/noctalia-greeter/greeter.toml > /dev/null <<EOF
[session]
default = "labwc"

[user]
default = "${USER_NAME}"

[appearance]
scheme = "Synced"
theme_mode = "dark"
font_family = "JetBrainsMonoNL NF"
EOF
sudo chown greeter:greeter /var/lib/noctalia-greeter/greeter.toml

sudo systemctl enable \
  NetworkManager.service \
  greetd.service \
  lactd.service \
  docker.service \
  power-profiles-daemon.service \
  systemd-resolved.service \
  systemd-timesyncd.service \
  tailscaled.service \
  ufw.service \
  warp-svc.service \
  fstrim.timer \
  paccache.timer \
  man-db.timer

# ---------------------------------------------------------------------------
# 6. Stow dotfiles, GTK/gsettings, Firefox CSS, and Steam compatdata fix
# ---------------------------------------------------------------------------
STOW_PKGS=(
  alacritty btop gtk labwc lazydocker lazygit mimeapps
  noctalia nvim qt6ct starship thunar xdg-desktop-portal zsh
)
stow -d "$DOTFILES_DIR" -t "$HOME" -R "${STOW_PKGS[@]}"

for gtk_ver in gtk-3.0 gtk-4.0; do
  mkdir -p "$HOME/.config/$gtk_ver"
  gtk_css="$HOME/.config/$gtk_ver/gtk.css"
  touch "$gtk_css"
  grep -qxF '@import url("noctalia.css");' "$gtk_css" || echo '@import url("noctalia.css");' >> "$gtk_css"
  grep -qxF '@import url("macos-kanagawa.css");' "$gtk_css" || echo '@import url("macos-kanagawa.css");' >> "$gtk_css"
done

apply_gsettings() {
  gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'
  gsettings set org.gnome.desktop.interface icon-theme 'Colloid-Nord-Dark'
  gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic'
  gsettings set org.gnome.desktop.interface font-name 'JetBrainsMono Nerd Font 10'
  gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
  gsettings set org.gnome.desktop.wm.preferences button-layout 'close,minimize,maximize:'
}
if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
  apply_gsettings
else
  dbus-run-session -- bash -c "$(declare -f apply_gsettings); apply_gsettings"
fi

# Firefox userChrome.css (still requires toolkit.legacyUserProfileCustomizations.stylesheets = true)
for ff_prof in "$HOME/.config/mozilla/firefox"/*.default-release; do
  if [[ -d "$ff_prof" ]]; then
    mkdir -p "$ff_prof/chrome"
    ln -sf "$DOTFILES_DIR/firefox/userChrome.css" "$ff_prof/chrome/userChrome.css"
  fi
done

# Steam compatdata fix: keep Proton prefixes on /data/SteamLibrary
DATA_COMPAT="/data/SteamLibrary/steamapps/compatdata"
STEAM_COMPAT="$HOME/.local/share/Steam/steamapps/compatdata"
if [[ -d "$DATA_COMPAT" ]]; then
  mkdir -p "$(dirname "$STEAM_COMPAT")"
  if [[ -L "$STEAM_COMPAT" ]]; then
    ln -sfn "$DATA_COMPAT" "$STEAM_COMPAT"
  elif [[ -d "$STEAM_COMPAT" ]]; then
    if [[ -z "$(ls -A "$STEAM_COMPAT")" ]]; then
      rmdir "$STEAM_COMPAT"
    else
      mv "$STEAM_COMPAT" "${STEAM_COMPAT}.bak"
    fi
    ln -s "$DATA_COMPAT" "$STEAM_COMPAT"
  else
    ln -s "$DATA_COMPAT" "$STEAM_COMPAT"
  fi
fi

echo "Done! Reboot into Noctalia Greeter -> labwc, then run 'noctalia msg greeter-sync'."
