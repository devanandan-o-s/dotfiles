#!/usr/bin/env bash
# =============================================================================
#  Fedora post-install setup (MangoWM + Noctalia + fish)
#  Usage:  chmod +x install.sh && ./install.sh
#  Re-runnable: each step skips work that is already done.
# =============================================================================
set -uo pipefail

# ---- helpers ----------------------------------------------------------------
log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
dnfi() { sudo dnf install -y "$@" || warn "dnf install failed for: $*"; }

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user (not root). sudo is used where needed."
  exit 1
fi

DOTFILES_REPO="https://github.com/devanandan-o-s/dotfiles.git"
DOTFILES_DIR="$HOME/dotfiles"
FEDORA_VER="$(rpm -E %fedora)"

mkdir -p "$HOME/.local/share/icons" "$HOME/.local/share/fonts" "$HOME/.local/bin"

# ---- 1. DNF config ----------------------------------------------------------
log "Configuring dnf"
if ! grep -q '^max_parallel_downloads' /etc/dnf/dnf.conf; then
  echo 'max_parallel_downloads=20' | sudo tee -a /etc/dnf/dnf.conf >/dev/null
fi
# NOTE: your old dnf.conf had "ipconfig=6", which is not a valid dnf option.
# If you wanted to force IPv4/IPv6 use: ip_resolve=4  (or 6)

# ---- 2. Repos ---------------------------------------------------------------
log "Adding RPM Fusion (free + nonfree)"
if ! rpm -q rpmfusion-free-release >/dev/null 2>&1 || ! rpm -q rpmfusion-nonfree-release >/dev/null 2>&1; then
  sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm" \
    || warn "RPM Fusion setup failed"
fi

log "Adding Terra repo (mangowm, noctalia, ...)"
if ! rpm -q terra-release >/dev/null 2>&1; then
  sudo dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' terra-release \
    || warn "Terra repo setup failed"
fi

# ---- 3. Core packages -------------------------------------------------------
log "Installing desktop / compositor stack"
dnfi mangowm noctalia kitty sddm nautilus yazi

log "Installing desktop integration (portals, file manager helpers)"
dnfi xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk \
     gvfs gvfs-mtp file-roller grim slurp brightnessctl
# polkit-gnome was in your first attempt but dropped later; uncomment if needed:
# dnfi polkit-gnome

log "Installing CLI tools"
dnfi fish git curl unzip stow aria2 p7zip p7zip-plugins \
     fastfetch btop eza zoxide fzf bat ripgrep fd-find cmatrix

log "Installing apps & theming tools"
dnfi haruna qt6ct nwg-look telegram-desktop localsend

log "Installing fonts"
dnfi google-noto-sans-malayalam-fonts google-noto-serif-malayalam-fonts \
     google-noto-emoji-color-fonts

# ---- 4. Multimedia codecs ---------------------------------------------------
log "Swapping ffmpeg-free for full ffmpeg (RPM Fusion)"
if rpm -q ffmpeg-free >/dev/null 2>&1; then
  sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing \
    || sudo dnf install -y --allowerasing ffmpeg \
    || warn "ffmpeg swap failed"
elif ! rpm -q ffmpeg >/dev/null 2>&1; then
  sudo dnf install -y --allowerasing ffmpeg || warn "ffmpeg install failed"
fi

log "Installing multimedia codecs / GStreamer plugins"
sudo dnf group install -y multimedia \
  --setopt="install_weak_deps=False" --exclude=PackageKit-gstreamer-plugin \
  || warn "multimedia group failed"
sudo dnf group install -y sound-and-video || warn "sound-and-video group failed"
dnfi gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-libav \
     lame\* --exclude=lame-devel

log "Enabling Cisco OpenH264 (browsers / WebRTC)"
sudo dnf config-manager setopt fedora-cisco-openh264.enabled=1 2>/dev/null \
  || sudo dnf config-manager --set-enabled fedora-cisco-openh264 2>/dev/null \
  || warn "Could not enable fedora-cisco-openh264 repo"
dnfi openh264 gstreamer1-plugin-openh264 mozilla-openh264

log "Installing Intel hardware video acceleration (Iris Xe, iHD/VA-API)"
dnfi intel-media-driver libva-utils
# Verify after reboot with:  vainfo   (should list the iHD driver)

# ---- 5. Audio (PipeWire) ----------------------------------------------------
log "Setting up PipeWire audio"
dnfi pipewire pipewire-alsa pipewire-pulseaudio wireplumber alsa-utils \
     alsa-sof-firmware alsa-ucm
systemctl --user enable --now pipewire.socket pipewire-pulse.socket || true
systemctl --user enable --now wireplumber.service || true
systemctl --user restart pipewire pipewire-pulse wireplumber || true

# ---- 6. Firmware updates ----------------------------------------------------
log "Setting up fwupd"
dnfi fwupd
sudo systemctl enable --now fwupd.service || true
# Run manually when you want:  sudo fwupdmgr refresh && sudo fwupdmgr update

# ---- 7. Brave browser -------------------------------------------------------
log "Installing Brave"
if ! have brave-browser && ! have brave; then
  curl -fsS https://dl.brave.com/install.sh | FLAVOR=origin sh || warn "Brave install failed"
fi

# ---- 8. Node / npm global prefix -------------------------------------------
log "Setting up Node.js with user-level npm prefix"
dnfi nodejs npm
mkdir -p "$HOME/.npm-global"
npm config set prefix "$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$PATH"
npm install -g @ghgrab/ghgrab || warn "ghgrab install failed"

# ---- 9. Fonts: JetBrainsMono Nerd Font ------------------------------------
log "Installing JetBrainsMono Nerd Font"
FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerd"
if ! fc-list | grep -qi "JetBrainsMono Nerd Font"; then
  mkdir -p "$FONT_DIR"
  curl -fL -o /tmp/JetBrainsMono.zip \
    https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip \
    && unzip -o /tmp/JetBrainsMono.zip -d "$FONT_DIR" || warn "Nerd font download failed"
fi
fc-cache -f

# ---- 10. Cursor theme -------------------------------------------------------
log "Installing Bibata cursor"
if [[ ! -d "$HOME/.local/share/icons/Bibata-Modern-Ice" ]]; then
  curl -fL -o /tmp/Bibata-Modern-Ice.tar.xz \
    https://github.com/ful1e5/Bibata_Cursor/releases/latest/download/Bibata-Modern-Ice.tar.xz \
    && tar -xf /tmp/Bibata-Modern-Ice.tar.xz -C "$HOME/.local/share/icons/" \
    || warn "Bibata download failed"
fi
gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Ice' || true
gsettings set org.gnome.desktop.interface cursor-size 24 || true

# ---- 11. SDDM theme ---------------------------------------------------------
log "Installing SDDM Astronaut theme (interactive)"
bash -c "$(curl -fsSL https://raw.githubusercontent.com/keyitdev/sddm-astronaut-theme/master/setup.sh)" \
  || warn "SDDM theme setup failed"

# ---- 12. Boot into graphical target ----------------------------------------
log "Setting graphical target"
sudo systemctl set-default graphical.target

# ---- 13. Dotfiles (GNU stow) ------------------------------------------------
log "Cloning dotfiles"
clone() {  # clone <url> <dest> [extra git args]
  local url="$1" dest="$2"; shift 2
  if [[ -d "$dest/.git" ]]; then
    echo "  already present: $dest"
  else
    git clone "$@" "$url" "$dest" || warn "clone failed: $url"
  fi
}
clone "$DOTFILES_REPO" "$DOTFILES_DIR"

if [[ -d "$DOTFILES_DIR/base" ]]; then
  log "Stowing dotfiles (package: base)"
  # Back up any real (non-symlink) files that would conflict with stow
  BACKUP_DIR="$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)"
  backed_up=0
  while IFS= read -r -d '' f; do
    rel="${f#"$DOTFILES_DIR/base/"}"
    target="$HOME/$rel"
    if [[ -e "$target" && ! -L "$target" ]]; then
      mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
      mv "$target" "$BACKUP_DIR/$rel"
      backed_up=1
    fi
  done < <(find "$DOTFILES_DIR/base" -type f -print0)
  (( backed_up )) && warn "Existing conflicting files moved to $BACKUP_DIR"

  ( cd "$DOTFILES_DIR" && stow -v -t "$HOME" base ) || warn "stow failed"
else
  warn "$DOTFILES_DIR/base not found - skipping stow"
fi

# ---- 14. Fish shell, Tide prompt & config -----------------------------------
FISH_CONFIG_DIR="$HOME/.config/fish"
FISH_CONFIG="$FISH_CONFIG_DIR/config.fish"
FISH_FUNCTIONS_DIR="$FISH_CONFIG_DIR/functions"

# Install Fisher and Tide prompt if not already installed
if [[ ! -f "$FISH_FUNCTIONS_DIR/fisher.fish" ]] || [[ ! -f "$FISH_FUNCTIONS_DIR/tide.fish" ]]; then
  log "Installing Fisher and Tide prompt for fish"
  mkdir -p "$FISH_CONFIG_DIR" "$FISH_FUNCTIONS_DIR"
  fish -c '
    if not functions -q fisher
      curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source
      and fisher install jorgebucaran/fisher
    end
    fisher install IlanCosman/tide@v6
  ' || warn "Fisher/Tide installation failed"
fi

# Only write managed block if config.fish is not a stowed symlink
if [[ ! -L "$FISH_CONFIG" ]]; then
  log "Writing fish configuration to $FISH_CONFIG"
  mkdir -p "$FISH_CONFIG_DIR"

  MARKER_START="# >>> fish.nix managed block >>>"
  MARKER_END="# <<< fish.nix managed block <<<"

  read -r -d '' MANAGED_FISH_BLOCK <<'EOF' || true
# >>> fish.nix managed block >>>
# ==========================================
# Aliases
# ==========================================

# General
alias c="clear"
alias q="exit"
alias h="history"
alias grep="grep --color=auto"

# Navigation
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."

# File listing
alias ls="eza --icons auto"

# Git
alias gs="git status"
alias ga="git add"
alias gc="git commit"
alias gp="git push"
alias gl="git log --oneline --graph --decorate"
alias gd="git diff"

# Editors
alias v="nvim"
alias vim="nvim"

# NixOS (kept for parity; use `sudo dnf` / `neovim` on Fedora)
alias build="nh os switch"
alias testbuild="nh os test"
alias upd="nh os switch -u"
alias clean="sudo nix-collect-garbage -d"

# ==========================================
# Interactive Shell Initialization
# ==========================================

if status is-interactive
    # General
    set -g fish_greeting ""

    # Uncomment to enable Vim-style bindings
    # fish_vi_key_bindings

    # Cursor styles
    set -g fish_cursor_default block
    set -g fish_cursor_insert line
    set -g fish_cursor_replace_one underscore
    set -g fish_cursor_visual block

    # Environment
    set -gx EDITOR nvim
    set -gx VISUAL nvim
    set -gx PAGER less
    set -gx LESS -R
    set -gx QT_QPA_PLATFORMTHEME qt6ct

    fish_add_path -g ~/.local/bin
    fish_add_path -g ~/.npm-global/bin

    if type -q zoxide
        zoxide init --cmd cd fish | source
    end

    # Tide / Python virtual environment
    set -g VIRTUAL_ENV_DISABLE_PROMPT true

    # ==========================================
    # Syntax highlighting
    # ==========================================

    set -g fish_color_normal normal
    set -g fish_color_command cyan
    set -g fish_color_keyword magenta
    set -g fish_color_quote yellow
    set -g fish_color_redirection brblue
    set -g fish_color_end brmagenta
    set -g fish_color_error red
    set -g fish_color_param normal
    set -g fish_color_comment brblack
    set -g fish_color_autosuggestion brblack
    set -g fish_color_operator brcyan
    set -g fish_color_escape brcyan
    set -g fish_color_selection --background=brblack
    set -g fish_pager_color_completion normal
    set -g fish_pager_color_description brblack

    # ==========================================
    # Tide configuration
    # ==========================================

    # Left prompt
    set -g tide_left_prompt_items pwd git newline character
    set -g tide_left_prompt_frame_enabled false
    set -g tide_left_prompt_prefix ""
    set -g tide_left_prompt_suffix " "
    set -g tide_left_prompt_separator_diff_color " "
    set -g tide_left_prompt_separator_same_color " "

    # Right prompt
    set -g tide_right_prompt_items status cmd_duration context jobs nix_shell
    set -g tide_right_prompt_frame_enabled false
    set -g tide_right_prompt_prefix " "
    set -g tide_right_prompt_suffix ""
    set -g tide_right_prompt_separator_diff_color " "
    set -g tide_right_prompt_separator_same_color " "

    # Prompt layout
    set -g tide_prompt_add_newline_before true
    set -g tide_prompt_pad_items false
    set -g tide_prompt_min_cols 34
    set -g tide_prompt_transient_enabled false
    set -g tide_prompt_icon_connection " "
    set -g tide_prompt_color_frame_and_connection 6C6C6C

    # Directory colors
    set -g tide_pwd_color_anchors 00AFFF
    set -g tide_pwd_color_dirs 0087AF
    set -g tide_pwd_color_truncated_dirs 8787AF

    # Git colors
    set -g tide_git_color_branch 5FD700
    set -g tide_git_color_dirty D7AF00
    set -g tide_git_color_conflicted FF0000
    set -g tide_git_color_staged D7AF00
    set -g tide_git_color_untracked 00AFFF
    set -g tide_git_color_upstream 5FD700

    # Prompt character
    set -g tide_character_color 5FD700
    set -g tide_character_color_failure FF0000
    set -g tide_character_icon "❯"
    set -g tide_character_vi_icon_default "❮"
    set -g tide_character_vi_icon_replace "▶"
    set -g tide_character_vi_icon_visual "V"

    # Command duration
    set -g tide_cmd_duration_threshold 3000
    set -g tide_cmd_duration_decimals 0

    # Context
    set -g tide_context_always_display false

    # Status
    set -g tide_status_color 5FAF00
    set -g tide_status_color_failure D70000

    # Vi mode colors
    set -g tide_vi_mode_color_default 949494
    set -g tide_vi_mode_color_insert 87AFAF
    set -g tide_vi_mode_color_replace 87AF87
    set -g tide_vi_mode_color_visual FF8700
end

# ==========================================
# Custom functions
# ==========================================

# Create a directory and enter it
function mkcd
    if test (count $argv) -eq 0
        echo "Usage: mkcd <directory>"
        return 1
    end

    mkdir -p -- $argv[1]
    and cd -- $argv[1]
end

# Extract supported archive formats
function extract
    if test (count $argv) -eq 0
        echo "Usage: extract <archive>"
        return 1
    end

    switch $argv[1]
        case '*.tar.gz' '*.tgz'
            tar -xzf $argv[1]

        case '*.tar.bz2'
            tar -xjf $argv[1]

        case '*.tar.xz'
            tar -xJf $argv[1]

        case '*.tar'
            tar -xf $argv[1]

        case '*.zip'
            unzip $argv[1]

        case '*.7z'
            7z x $argv[1]

        case '*'
            echo "Unsupported archive format"
            return 1
    end
end
# <<< fish.nix managed block <<<
EOF

  touch "$FISH_CONFIG"
  if grep -qF "$MARKER_START" "$FISH_CONFIG" && grep -qF "$MARKER_END" "$FISH_CONFIG"; then
    python3 - "$FISH_CONFIG" "$MARKER_START" "$MARKER_END" <<'PY'
import sys

path, start, end = sys.argv[1:4]
block = sys.stdin.read()
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

s_idx = content.index(start)
e_idx = content.index(end) + len(end)
updated = content[:s_idx] + block + content[e_idx:]
with open(path, "w", encoding="utf-8") as f:
    f.write(updated)
PY
printf '%s\n' "$MANAGED_FISH_BLOCK" | python3 - "$FISH_CONFIG" "$MARKER_START" "$MARKER_END" <<'PY'
import sys

path, start, end = sys.argv[1:4]
block = sys.stdin.read().rstrip("\n")
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

s_idx = content.index(start)
e_idx = content.index(end) + len(end)
updated = content[:s_idx] + block + content[e_idx:]
with open(path, "w", encoding="utf-8") as f:
    f.write(updated)
PY
  else
    {
      [[ -s "$FISH_CONFIG" ]] && printf '\n'
      printf '%s\n' "$MANAGED_FISH_BLOCK"
    } >> "$FISH_CONFIG"
  fi
fi

if [[ "$SHELL" != *fish ]]; then
  log "Changing default shell to fish"
  chsh -s "$(command -v fish)" || warn "chsh failed; run: chsh -s \$(which fish)"
fi

# ---- done -------------------------------------------------------------------
log "All done! Reboot (or log out/in) to apply the SDDM theme, shell and codec changes."
